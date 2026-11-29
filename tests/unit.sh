#!/bin/sh
# Unit tests for parser, fallback decoders, jitter, report/verdict aggregation, and vpn:// decoding.
set -eu

ROOT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
TMP_TEST="/tmp/pw-unit-$$"
mkdir -p "$TMP_TEST/ram" "$TMP_TEST/flash"
trap 'rm -rf "$TMP_TEST"' EXIT

export DOZOR_LIB_DIR="$ROOT_DIR/dozor/files/usr/lib/dozor"
export DOZOR_SETTINGS_FILE="$TMP_TEST/settings.conf"

cat << __CONF__ > "$TMP_TEST/settings.conf"
INTERVAL_SEC=720
JITTER_PCT=30
PAYLOAD_MIN_KB=40
PAYLOAD_MAX_KB=95
MIN_BYTES=32768
STORAGE_MODE="hybrid"
RAM_DIR="$TMP_TEST/ram"
FLASH_DIR="$TMP_TEST/flash"
TARGETS_FILE="$TMP_TEST/targets.conf"
__CONF__

. "$DOZOR_LIB_DIR/common.sh"
. "$DOZOR_LIB_DIR/parser.sh"
. "$DOZOR_LIB_DIR/engines.sh"
. "$DOZOR_LIB_DIR/probes.sh"
. "$DOZOR_LIB_DIR/report.sh"
load_settings

assert_eq() {
	if [ "$1" != "$2" ]; then
		echo "ASSERT FAILED ($3): expected '$2', got '$1'" >&2
		exit 1
	fi
}

echo "=== Test 1: Raw link parsing & smart auto-grouping ==="
cat << '__TARGETS__' > "$TMP_TEST/targets.conf"
vless://00000000-0000-0000-0000-000000000000@198.51.100.10:443?security=reality&sni=example.com&pbk=PUBKEY123&fp=chrome&type=tcp#DE-1%20Reality
vless://00000000-0000-0000-0000-000000000000@198.51.100.10:8443?security=tls&sni=de1.example.com&type=xhttp&path=%2Fxhttp#DE-1%20XHTTP
hysteria2://pass123@198.51.100.10:443?sni=de1.example.com&obfs=salamander&obfs-password=obfspw#DE-1%20HY2
trojan://trpass@203.0.113.20:443?sni=nl1.example.com#NL-1%20Trojan
ss://YWVzLTI1Ni1nY206c2VjcmV0@203.0.113.20:8388
iface://awg0#Amnezia-Home
__TARGETS__

normalize_targets "$TMP_TEST/norm.out"
assert_eq "$(wc -l < "$TMP_TEST/norm.out" | tr -d ' ')" "6" "normalized line count"
_first_grp=$(awk -F'|' 'NR==1 {print $1}' "$TMP_TEST/norm.out")
_second_grp=$(awk -F'|' 'NR==2 {print $1}' "$TMP_TEST/norm.out")
_fifth_grp=$(awk -F'|' 'NR==5 {print $1}' "$TMP_TEST/norm.out")
_fifth_type=$(awk -F'|' 'NR==5 {print $3}' "$TMP_TEST/norm.out")
assert_eq "$_first_grp" "DE-1" "clean server name stripped Reality tag"
assert_eq "$_second_grp" "DE-1" "same host grouped under DE-1"
assert_eq "$_fifth_grp" "NL-1" "link without #remark grouped by host"
assert_eq "$_fifth_type" "ss" "link without #remark kept type ss"
assert_eq "$(awk -F'|' 'NR==6 {print $3}' "$TMP_TEST/norm.out")" "awg" "iface://awg0 detected as awg"

echo "=== Test 2: Fallback sing-box & xray JSON decoders ==="
_sb_rel=$(decode_link_singbox_fallback "vless://00000000-0000-0000-0000-000000000000@198.51.100.10:443?security=reality&sni=example.com&pbk=PUBKEY123&fp=chrome&type=tcp#DE-1")
assert_eq "$(printf '%s' "$_sb_rel" | jq -r '.tls.reality.public_key')" "PUBKEY123" "sing-box fallback reality pbk"

_sb_hy2=$(decode_link_singbox_fallback "hysteria2://pass123@198.51.100.10:443?sni=de1.example.com&obfs=salamander&obfs-password=obfspw#DE-1")
assert_eq "$(printf '%s' "$_sb_hy2" | jq -r '.obfs.type')" "salamander" "sing-box fallback hy2 obfs"

_sb_ss=$(decode_link_singbox_fallback "ss://YWVzLTI1Ni1nY206c2VjcmV0@203.0.113.20:8388#NL-1")
assert_eq "$(printf '%s' "$_sb_ss" | jq -r '.method')" "aes-256-gcm" "sing-box fallback ss method"

_xr_xhttp=$(decode_link_xray_outbound "vless://00000000-0000-0000-0000-000000000000@198.51.100.10:8443?security=tls&sni=de1.example.com&type=xhttp&path=%2Fxhttp#DE-1" "2097152")
assert_eq "$(printf '%s' "$_xr_xhttp" | jq -r '.streamSettings.network')" "xhttp" "xray xhttp network"
assert_eq "$(printf '%s' "$_xr_xhttp" | jq -r '.streamSettings.sockopt.mark')" "2097152" "xray podkop fwmark"

echo "=== Test 3: AmneziaWG INI detection & wgconf fallback ==="
_wg_ini='[Interface]
PrivateKey = PRIVKEY=
Address = 10.0.0.2/32
MTU = 1280

[Peer]
PublicKey = PUBKEY=
Endpoint = 198.51.100.10:51820'
_wg_b64=$(printf '%s' "$_wg_ini" | base64 | tr -d '\n')
_wg_json=$(decode_link_singbox_fallback "wgconf://${_wg_b64}#WG-Test")
assert_eq "$(printf '%s' "$_wg_json" | jq -r '.type')" "wireguard" "wgconf fallback wireguard"

echo "=== Test 4: Jitter bounds & RAM-only storage ==="
for _i in 1 2 3 4 5; do
	_j=$(compute_jittered_interval)
	if [ "$_j" -lt 504 ] || [ "$_j" -gt 936 ]; then
		echo "Jitter out of bounds: $_j"
		exit 1
	fi
done
STORAGE_MODE="ram_only"
flush_to_flash
if [ -f "$FLASH_DIR/results.jsonl" ] || [ -f "$FLASH_DIR/results.jsonl.gz" ]; then
	echo "FAIL: ram_only wrote to flash!"
	exit 1
fi
STORAGE_MODE="hybrid"

echo "=== Test 5: Summary, TSPU 16KB verdict & heatbar ==="
_now=$(date +%s)
: > "$TMP_TEST/ram/results.jsonl"
for _i in 1 2 3 4 5 6; do
	jq -cn --arg ts "2026-11-29T10:0${_i}:00Z" --argjson ep "$((_now - _i * 60))" \
		'{ts:$ts,ts_epoch:$ep,name:"DE-1",host:"198.51.100.10",ping_ok:true,ping_loss_pct:0,ping_ms:32.5,ssh_ok:null,https_ok:true,reality_ok:false,reality_ms:15000,reality_bytes:16384,reality_err:"16KB block",xhttp_ok:true,xhttp_ms:185,xhttp_bytes:65000,xhttp_err:null,vless_ok:null,hy2_ok:true,hy2_ms:110,hy2_bytes:65000,trojan_ok:null,ss_ok:null,awg_ok:null,wg_ok:null}' \
		>> "$TMP_TEST/ram/results.jsonl"
	jq -cn --arg ts "2026-11-29T10:0${_i}:00Z" --argjson ep "$((_now - _i * 60))" \
		'{ts:$ts,ts_epoch:$ep,name:"Host-Only",host:"203.0.113.20",ping_ok:true,ping_loss_pct:0,ping_ms:21.0,ssh_ok:null,https_ok:true,reality_ok:null,xhttp_ok:null,vless_ok:null,hy2_ok:null,trojan_ok:null,ss_ok:null,awg_ok:null,wg_ok:null}' \
		>> "$TMP_TEST/ram/results.jsonl"
done
_sum=$(print_json_summary 5)
assert_eq "$(printf '%s' "$_sum" | jq -r '.summary[0].verdict')" "Режется Reality" "smart reality vs xhttp verdict"
assert_eq "$(printf '%s' "$_sum" | jq -r '.summary[0].stalls_16k')" "6" "16KB stall counter"
assert_eq "$(printf '%s' "$_sum" | jq -r '.summary[0].heatbar | length')" "6" "heatbar length"
assert_eq "$(printf '%s' "$_sum" | jq -r '.summary[1].verdict')" "Стабилен" "host-only verdict"
assert_eq "$(printf '%s' "$_sum" | jq -r '.summary[1].heatbar[0].s')" "2" "host-only heatbar slot"

echo "=== Test 6: Gzip flash persistence & 30-day full-window bucketing ==="
RETENTION_DAYS=30
: > "$TMP_TEST/ram/results.jsonl"
_i=0
while [ "$_i" -lt 120 ]; do
	_ep=$((_now - (119 - _i) * 18000))
	_rok="true"
	[ "$_i" -eq 24 ] && _rok="false"
	jq -cn --arg ts "2026-11-15T12:00:00Z" --argjson ep "$_ep" --argjson rok "$_rok" \
		'{ts:$ts,ts_epoch:$ep,name:"LongRun-DE",host:"198.51.100.10",ping_ok:true,ping_loss_pct:0,ping_ms:45.0,ssh_ok:null,https_ok:true,reality_ok:$rok,reality_ms:210,reality_bytes:65000,reality_err:null,xhttp_ok:true,xhttp_ms:230,xhttp_bytes:65000,xhttp_err:null,vless_ok:null,hy2_ok:null,trojan_ok:null,ss_ok:null,awg_ok:null,wg_ok:null}' \
		>> "$TMP_TEST/ram/results.jsonl"
	_i=$((_i + 1))
done
flush_to_flash
[ -s "$FLASH_DIR/results.jsonl.gz" ] || { echo "FAIL: gzip archive not created"; exit 1; }
rm -f "$TMP_TEST/ram/results.jsonl"
init_storage
assert_eq "$(wc -l < "$TMP_TEST/ram/results.jsonl" | tr -d ' ')" "120" "gzip restore line count"

_sum30=$(print_json_summary 30)
_hb_len=$(printf '%s' "$_sum30" | jq -r '.summary[0].heatbar | length')
_ts_len=$(printf '%s' "$_sum30" | jq -r '.timeseries | length')
_has_fail=$(printf '%s' "$_sum30" | jq -r '[.timeseries[] | select(.reality_ok == false)] | length')
if [ "$_hb_len" -gt 36 ] || [ "$_hb_len" -lt 20 ]; then
	echo "FAIL: unexpected heatbar bucket count $_hb_len"
	exit 1
fi
if [ "$_ts_len" -gt 96 ] || [ "$_ts_len" -lt 20 ]; then
	echo "FAIL: unexpected timeseries bucket count $_ts_len"
	exit 1
fi
if [ "$_has_fail" -lt 1 ]; then
	echo "FAIL: bucketed timeseries lost outage signal"
	exit 1
fi

echo "=== Test 7: Remnawave HWID, Xray/Sing-box JSON sub extraction & dummy filtering ==="
_hwid1=$(get_router_hwid)
_hwid2=$(get_router_hwid)
assert_eq "$_hwid1" "$_hwid2" "deterministic router HWID"
if ! printf '%s' "$_hwid1" | grep -qE '^[a-zA-Z0-9=-]{10,64}$'; then
	echo "FAIL: invalid HWID format '$_hwid1'"
	exit 1
fi

cat << '__XRAY_JSON__' > "$TMP_TEST/sub_xray.json"
[
  {
    "remarks": "DE-Node Reality",
    "outbounds": [
      {
        "protocol": "vless",
        "settings": { "vnext": [{ "address": "198.51.100.10", "port": 443, "users": [{ "id": "00000000-0000-0000-0000-000000000000", "flow": "xtls-rprx-vision" }] }] },
        "streamSettings": { "network": "tcp", "security": "reality", "realitySettings": { "serverName": "example.com", "publicKey": "PUBKEY1", "shortId": "abcd", "fingerprint": "chrome" } }
      },
      { "protocol": "freedom", "tag": "direct" }
    ]
  },
  {
    "remarks": "DE-Node XHTTP",
    "outbounds": [
      {
        "protocol": "vless",
        "settings": { "vnext": [{ "address": "198.51.100.10", "port": 8443, "users": [{ "id": "00000000-0000-0000-0000-000000000000" }] }] },
        "streamSettings": { "network": "xhttp", "security": "tls", "tlsSettings": { "serverName": "de.example.com" }, "xhttpSettings": { "path": "/xhttp", "host": "de.example.com" } }
      }
    ]
  },
  {
    "remarks": "App not supported",
    "outbounds": [
      {
        "protocol": "vless",
        "settings": { "vnext": [{ "address": "0.0.0.0", "port": 1, "users": [{ "id": "00000000-0000-0000-0000-000000000000" }] }] },
        "streamSettings": { "network": "tcp", "security": "none" }
      }
    ]
  }
]
__XRAY_JSON__
_split_xr=$(_sub_decode_and_split "$TMP_TEST/sub_xray.json" "$TMP_TEST/sub_xr.dec" "$TMP_TEST/sub_xr.tmp")
assert_eq "$(printf '%s' "$_split_xr" | jq '.items | length')" "2" "xray json real node count (0.0.0.0 filtered)"
assert_eq "$(printf '%s' "$_split_xr" | jq -r '.items[0].type')" "reality" "xray json reality extracted"
assert_eq "$(printf '%s' "$_split_xr" | jq -r '.items[1].type')" "xhttp" "xray json xhttp extracted"
assert_eq "$(printf '%s' "$_split_xr" | jq -r '.notes[0]')" "App not supported" "dummy remark captured in notes"

cat << '__SB_JSON__' > "$TMP_TEST/sub_sb.json"
{
  "outbounds": [
    { "type": "direct", "tag": "direct" },
    { "type": "vless", "tag": "NL-1 Reality", "server": "203.0.113.20", "server_port": 443, "uuid": "00000000-0000-0000-0000-000000000000", "tls": { "enabled": true, "server_name": "example.com", "utls": { "fingerprint": "chrome" }, "reality": { "enabled": true, "public_key": "PUBKEY2", "short_id": "1234" } } },
    { "type": "hysteria2", "tag": "NL-1 HY2", "server": "203.0.113.20", "server_port": 8443, "password": "secret", "tls": { "enabled": true, "server_name": "nl.example.com" } }
  ]
}
__SB_JSON__
_split_sb=$(_sub_decode_and_split "$TMP_TEST/sub_sb.json" "$TMP_TEST/sub_sb.dec" "$TMP_TEST/sub_sb.tmp")
assert_eq "$(printf '%s' "$_split_sb" | jq '.items | length')" "2" "sing-box json real node count"
assert_eq "$(printf '%s' "$_split_sb" | jq -r '.items[0].type')" "reality" "sing-box json vless reality"
assert_eq "$(printf '%s' "$_split_sb" | jq -r '.items[1].type')" "hy2" "sing-box json hy2"

echo "UNIT TESTS OK"
