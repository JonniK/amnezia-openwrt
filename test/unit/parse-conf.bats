#!/usr/bin/env bats
load '../lib/harness.bash'
setup() { . "$HARNESS_DIR/../openwrt/lib/amnezia-common.sh"; }

@test "parse_awg_conf extracts interface+peer fields" {
  parse_awg_conf "$HARNESS_DIR/../test/fixtures/awg-sample.conf"
  [ "$AWG_PrivateKey" = "AAA_priv" ]
  [ "$AWG_Address" = "10.8.0.2/24" ]
  [ "$AWG_Jc" = "4" ]
  [ "$AWG_PublicKey" = "BBB_pub" ]
  [ "$AWG_Endpoint_host" = "vpn.example.com" ]
  [ "$AWG_Endpoint_port" = "51820" ]
  [ "$AWG_PersistentKeepalive" = "25" ]
}
@test "parse_awg_conf strips CR from CRLF files (no trailing CR in port)" {
  parse_awg_conf "$HARNESS_DIR/../test/fixtures/awg-crlf.conf"
  # AWG_Endpoint_port must equal exactly "51820" with no trailing \r
  [ "$AWG_Endpoint_port" = "51820" ]
}
@test "parse_awg_conf fails cleanly on missing file" {
  run parse_awg_conf /no/such/file
  [ "$status" -ne 0 ]
}
@test "parse_awg_conf allowlist: unknown/malicious keys are ignored, no command execution" {
  # A conf with keys like '$(touch /tmp/...)' must not execute commands.
  rm -f /tmp/amnezia-injected /tmp/amnezia-injected2
  parse_awg_conf "$HARNESS_DIR/../test/fixtures/awg-malicious-key.conf" || true
  # Injection files must NOT have been created.
  [ ! -f /tmp/amnezia-injected ]
  [ ! -f /tmp/amnezia-injected2 ]
  # Legitimate keys must still be parsed correctly.
  [ "$AWG_PrivateKey" = "AAA_priv" ]
  [ "$AWG_PublicKey" = "BBB_pub" ]
}
@test "parse_awg_conf does not leak PSK from first conf into second PSK-less conf" {
  # Parse a conf that HAS a PresharedKey first.
  parse_awg_conf "$HARNESS_DIR/../test/fixtures/awg-sample.conf"
  [ "$AWG_PresharedKey" = "CCC_psk" ]
  # Now parse a conf that has NO PresharedKey -- AWG_PresharedKey must be empty.
  parse_awg_conf "$HARNESS_DIR/../test/fixtures/awg-nopsk.conf"
  [ -z "${AWG_PresharedKey:-}" ]
}

# --- AmneziaWG 3.1 interface keys ---
_awg31_conf() {
  cat > "$BATS_TEST_TMPDIR/v31.conf" <<CONF
[Interface]
PrivateKey = AAA_priv
Address = 10.8.0.2/24
Jc = 4
HeaderProtectionKey = $1
ContentPaddingAddition = $2
RekeyAfterTime = $3
RekeyTimeout = 5-9
RejectAfterTime = off
KeepaliveTimeout = 10
MaxHandshakeAttempts = 20
RandomTrailers = $4
DisableCookies = $5
[Peer]
PublicKey = BBB_pub
Endpoint = vpn.example.com:51820
CONF
}
_KEY43=$(printf 'A%.0s' $(seq 43))=

@test "gen_tunnel_uci emits all AWG 3.1 options from a 3.1 conf" {
  . "$HARNESS_DIR/../openwrt/lib/amnezia-tunnel-lib.sh"
  _awg31_conf "$_KEY43" 16-32 120 On no
  run gen_tunnel_uci awg1 "$BATS_TEST_TMPDIR/v31.conf"
  [ "$status" -eq 0 ]
  [[ "$output" == *"set network.awg1.awg_header_protection_key=$_KEY43"* ]]
  [[ "$output" == *"set network.awg1.awg_content_padding_addition=16-32"* ]]
  [[ "$output" == *"set network.awg1.awg_rekey_after_time=120"* ]]
  [[ "$output" == *"set network.awg1.awg_rekey_timeout=5-9"* ]]
  [[ "$output" == *"set network.awg1.awg_reject_after_time=off"* ]]
  [[ "$output" == *"set network.awg1.awg_keepalive_timeout=10"* ]]
  [[ "$output" == *"set network.awg1.awg_max_handshake_attempts=20"* ]]
  [[ "$output" == *"set network.awg1.awg_random_trailers=1"* ]]
  [[ "$output" == *"set network.awg1.awg_disable_cookies=0"* ]]
}

@test "parse_awg_conf skips invalid AWG 3.1 values (no injection)" {
  _awg31_conf 'short=' 'x;reboot' '$(touch /tmp/amnezia-injected3)' maybe '1 2'
  rm -f /tmp/amnezia-injected3
  parse_awg_conf "$BATS_TEST_TMPDIR/v31.conf"
  [ ! -f /tmp/amnezia-injected3 ]
  [ -z "$AWG_HeaderProtectionKey" ]
  [ -z "$AWG_ContentPaddingAddition" ]
  [ -z "$AWG_RekeyAfterTime" ]
  [ -z "$AWG_RandomTrailers" ]
  [ -z "$AWG_DisableCookies" ]
  [ "$AWG_RekeyTimeout" = "5-9" ]
}

@test "2.0 conf yields no 3.1 options and nothing leaks from a prior 3.1 conf" {
  . "$HARNESS_DIR/../openwrt/lib/amnezia-tunnel-lib.sh"
  _awg31_conf "$_KEY43" 16 120 yes yes
  parse_awg_conf "$BATS_TEST_TMPDIR/v31.conf"
  [ -n "$AWG_HeaderProtectionKey" ]
  run gen_tunnel_uci awg2 "$HARNESS_DIR/../test/fixtures/awg-sample.conf"
  [ "$status" -eq 0 ]
  [[ "$output" != *"awg_header_protection_key"* ]]
  [[ "$output" != *"awg_content_padding"* ]]
  [[ "$output" != *"awg_rekey"* ]]
  [[ "$output" != *"awg_random_trailers"* ]]
  [[ "$output" != *"awg_disable_cookies"* ]]
  [[ "$output" != *"awg_max_handshake"* ]]
}
