# `.ru` / `.su` / `.рф` bypass (dnsmasq → nftables)

Names under the Russian TLDs go direct on WAN even when their IPs are outside the RU CIDR list (`amnezia_ru4`, loaded by `amnezia-ru-load`).

## How it works

1. **TLD list.** `dns_ru_tlds` in `openwrt/lib/amnezia-dns-lib.sh` is the single built-in list: `ru`, `su`, `xn--p1ai` (`.рф`). The same list feeds the RU DNS bypass (`dns_ru_bypass_domains`) and the nftset stanza below.
2. **dnsmasq.** `openwrt/configure-dnsmasq-amnezia.sh` writes the dhcp `ipset` stanza `dhcp.amnezia_ru_tld` (one `domain` per TLD, `name=amnezia_ru_tld4`, `table=fw4`, `table_family=inet`). It needs `dnsmasq-full`; without it the script logs a note and exits, and only the CIDR bypass remains.
3. **nft set.** `amnezia_ru_tld4` is defined in `30-amnezia-classify.nft` and `30-amnezia-classify-direct.nft` as `type ipv4_addr; flags timeout; timeout 12h`. dnsmasq adds the A records of matching names; an entry expires after 12h and is re-added on the next upstream DNS answer (re-adding does not refresh the timer).
4. **Classifier.** In `tunnel-default` mode `ip daddr @amnezia_ru_tld4 return` leaves the packet unmarked (WAN), after `amnezia_direct4` and before `amnezia_ru4`. In `direct-default` mode the set is not consulted: unmatched traffic goes direct anyway.

## Why

- **CDN / anycast**: an edge IP may be outside the RU CIDRs while the name still ends in a Russian TLD; the dnsmasq path steers the resolved IP to WAN.
- **Expiry**: CDN IPs get reassigned to foreign customers, so entries age out instead of living until reboot.

## Caveats

- **First hit**: until a name is resolved through the router's dnsmasq the set has no IP, so the first connection may still follow the tunnel. Clients must use the router as DNS.
- **Cold cache**: the first query for a name must finish before nft has the address.
- **IPv4 only**: the set holds IPv4 addresses; pure-AAAA flows are not matched.

## Upgrading a running router

`amnezia_ru_tld4` used to be an interval set. nft cannot redefine a loaded set, so `fw4 reload` fails with "File exists" until the old one is dropped. `amnezia-failover-ctl set-routing-mode` runs `routing_swap_tld_set` (`openwrt/lib/amnezia-routing.sh`), which swaps it once together with the full ruleset in one transaction.

## See also

- [amnezia_sites_ru_geoip.md](amnezia_sites_ru_geoip.md) — ipdeny `ru.zone` source.
- [proposals/ru-tld-su-rf.md](proposals/ru-tld-su-rf.md) — the implemented proposal and live-router findings.
