#!/usr/bin/env bats
load '../lib/harness.bash'
F="$HARNESS_DIR/../openwrt/nftables.d/30-amnezia-classify.nft"
@test "declares all three sets; CIDR-backed ones are interval sets" {
  grep -q "set amnezia_ru4" "$F"
  grep -q "set amnezia_ru_tld4" "$F"
  grep -q "set amnezia_sticky4" "$F"
  grep -q "flags interval" "$F"
}
@test "classifier chain hooks prerouting at mangle priority" {
  grep -Eq "type filter hook prerouting priority (mangle|-150)" "$F"
}
@test "marks pool and sticky and returns RU direct" {
  grep -q "meta mark set 0x0b0000" "$F"
  grep -q "meta mark set 0x0a0000" "$F"
  grep -Eq "@amnezia_ru(4|_tld4).*(return|accept)" "$F"
}
@test "amnezia_ru_tld4 expires (timeout 12h) and is not an interval set, in both templates" {
  for f in "$F" "${F%.nft}-direct.nft"; do
    grep -q "^set amnezia_ru_tld4 *{ type ipv4_addr; flags timeout; timeout 12h; }$" "$f"
  done
}
_swap() { # $1 = flags line of the loaded set
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/bin/sh\ncase "$1" in list) echo "flags %s" ;; -f) cat > "%s/tx" ;; esac\n' "$1" "$BATS_TEST_TMPDIR" > "$BATS_TEST_TMPDIR/bin/nft"
  printf '#!/bin/sh\necho NEW-RULESET\n' > "$BATS_TEST_TMPDIR/bin/fw4"
  chmod +x "$BATS_TEST_TMPDIR/bin/nft" "$BATS_TEST_TMPDIR/bin/fw4"
  PATH="$BATS_TEST_TMPDIR/bin:$PATH" sh -c ". '$HARNESS_DIR/../openwrt/lib/amnezia-routing.sh'; routing_swap_tld_set"
}
@test "routing_swap_tld_set drops a loaded interval set in one transaction with the new ruleset" {
  _swap interval
  [ "$(cat "$BATS_TEST_TMPDIR/tx")" = "$(printf 'table inet fw4\nflush table inet fw4\ndelete set inet fw4 amnezia_ru_tld4\nNEW-RULESET')" ]
}
@test "routing_swap_tld_set leaves an already migrated set alone" {
  _swap timeout
  [ ! -e "$BATS_TEST_TMPDIR/tx" ]
}
