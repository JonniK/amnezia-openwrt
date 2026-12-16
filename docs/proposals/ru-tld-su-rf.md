# Proposal: RU-TLD direct routing for `.su` and `.рф`, with expiring set entries

Status: implemented (2026-12-16). Source: the MiFi stick router (`JonniK/mifi`, `docs/split-tunnel.md`), where the same idea runs in
production and was just reworked.

Implemented as proposed, with the shared list `dns_ru_tlds` and a plain timeout set. Live-router findings (nft 1.1.1, kernel 6.6.144):

- `flags interval; auto-merge` combined with `timeout` loads, but adjacent IPs merge into one range with a single shared expiry, so the set uses `type ipv4_addr; flags timeout; timeout 12h;` instead.
- Re-adding an existing element does not refresh its timer: it expires after 12h and returns on the next upstream DNS answer.
- nft cannot redefine a loaded set, so `fw4 check`/`fw4 reload` fail with "File exists" on a running router that still has the interval
  version. `routing_swap_tld_set` (run by `set-routing-mode`) replaces it once, in one transaction with the full ruleset.

## Current router behaviour (origin/main 947a6a2)

- `tunnel-default` classifier: `ip daddr @amnezia_ru_tld4 return` (direct, before `amnezia_ru4`).
- `openwrt/configure-dnsmasq-amnezia.sh` fills `amnezia_ru_tld4` through the dhcp `ipset` stanza `dhcp.amnezia_ru_tld` with
  **only** `domain='.ru'`.
- `openwrt/lib/amnezia-dns-lib.sh` already treats `ru`, `su`, `xn--p1ai` as Russian TLDs, but only for the resolver choice (RU names
  via Yandex DNS), not for routing.
- `amnezia_ru_tld4` is `flags interval; auto-merge;` with no timeout: entries live until the next fw4 reload or reboot.

## Gap

1. Names under `.su` and `.рф` (`xn--p1ai`) are not added to `amnezia_ru_tld4`. When such a site is hosted outside `ru.zone`
   (Cloudflare, a foreign hoster or a CDN), it goes through the tunnel. Some Russian services restrict or block foreign IPs.
2. CDN IPs collected for `.ru` names never expire. On a long uptime the set keeps IPs that the CDN has since reassigned to foreign
   customers, and those foreign sites then leave directly via WAN.

## Proposal

1. **Same TLD list for routing as for DNS.** Add `domain='.su'` and `domain='.xn--p1ai'` to `dhcp.amnezia_ru_tld` in
   `openwrt/configure-dnsmasq-amnezia.sh` (and the `packages/` mirror via `dev/sync-to-packages.sh`). Better: generate the stanza
   from the same built-in list `amnezia-dns-lib.sh` prints (`ru su xn--p1ai`), so the routing and DNS lists cannot drift apart.
2. **Expiring entries (optional, verify first).** Give `amnezia_ru_tld4` a `timeout 12h` (the stick uses `type ipv4_addr; timeout 12h`).
   dnsmasq re-adds an IP on every upstream answer, and DNS TTLs are minutes, so live names stay present.
   - Before adopting, check on the AX3000T kernel/nft that `flags interval` combines with `timeout`.
   - Otherwise drop `interval`/`auto-merge`: dnsmasq adds single /32 addresses only, so the set does not need intervals.
   - Validate with `fw4 check`.
3. **No change** to `direct-default` mode, the force allowlist, `amnezia_direct4` precedence or `ru.zone` loading.

## Not needed on the router

The stick also moved its nftset lines to a single dnsmasq instance, because several dnsmasq processes writing the same set raced in
libnftables (`cache initialization failed: Protocol error`) and crashed the hotspot's DNS. The router runs one dnsmasq, which already
holds all nftset directives, so this does not apply.

## Verification plan (live router, reversible)

1. Back up `/etc/config/dhcp` and the classifier; apply; `dnsmasq --test`; `fw4 check`; then `( sleep 1 && fw4 reload ) &`.
2. From a LAN client resolve a `.su` and a `.рф` name hosted outside `ru.zone`. Check that the IP appears in
   `nft list set inet fw4 amnezia_ru_tld4` and that traffic to it is unmarked (WAN egress).
3. Check that a foreign site still goes through the tunnel, and that `.ru` behaviour is unchanged.
4. Rollback: restore the dhcp backup and the classifier, then reload dnsmasq and fw4.

## Tests

- bats: the dhcp stanza contains `.ru`, `.su` and `.xn--p1ai`, with the `uci` stub emitting quoted values and one-line lists as real
  `uci show` does.
- If the set definition changes, extend the classifier template test.
