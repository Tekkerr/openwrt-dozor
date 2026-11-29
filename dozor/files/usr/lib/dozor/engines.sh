#!/bin/sh
# Proxy engine autodetection, Podkop fwmark detection, and AmneziaWG/WireGuard interface discovery.

resolve_bypass_mark() {
	case "$PODKOP_BYPASS_MODE" in
		off)
			printf '0\n'
			return 0
			;;
		custom)
			printf '%s\n' "${PODKOP_BYPASS_MARK:-0}"
			return 0
			;;
		auto|*)
			if command -v nft >/dev/null 2>&1 && nft list table inet PodkopTable >/dev/null 2>&1; then
				_hex=$(nft list chain inet PodkopTable mangle_output 2>/dev/null | \
					awk '/meta mark 0x[0-9a-fA-F]+ .*return/ { for (i=1;i<=NF;i++) if ($i ~ /^0x[0-9a-fA-F]+$/) { print $i; exit } }')
				if [ -n "$_hex" ] && _dec=$(printf '%d\n' "$_hex" 2>/dev/null); then
					printf '%s\n' "$_dec"
					return 0
				fi
				printf '%s\n' "${PODKOP_BYPASS_MARK:-2097152}"
			else
				printf '0\n'
			fi
			;;
	esac
}

list_vpn_interfaces() {
	if ! command -v ip >/dev/null 2>&1; then
		return 0
	fi
	ip -o link show 2>/dev/null | awk -F': ' '{print $2}' | awk -F'@' '{print $1}' | \
		grep -E '^(awg|wg)[0-9a-zA-Z_-]*$' || true
}

detect_engine() {
	ENGINE_TIER="none"
	ENGINE_LABEL="Ping + HTTPS"
	ENGINE_HAS_SINGBOX=0
	ENGINE_SINGBOX_DECODE=0
	ENGINE_SINGBOX_XHTTP=0
	ENGINE_SINGBOX_FETCH=0
	ENGINE_SINGBOX_AWG=0
	ENGINE_HAS_XRAY=0
	ENGINE_HAS_AWG_TOOLS=0
	ENGINE_HAS_WG_TOOLS=0
	ENGINE_HAS_AWG_KMOD=0
	ENGINE_PODKOP_DETECTED=0
	ENGINE_ACTIVE_MARK=$(resolve_bypass_mark)

	if command -v nft >/dev/null 2>&1 && nft list table inet PodkopTable >/dev/null 2>&1; then
		ENGINE_PODKOP_DETECTED=1
	fi

	if command -v sing-box >/dev/null 2>&1; then
		ENGINE_HAS_SINGBOX=1
		_sb_ver=$(sing-box version 2>/dev/null || true)
		printf '%s' "$_sb_ver" | grep -q 'tools\.decode-link' && ENGINE_SINGBOX_DECODE=1
		if sing-box tools decode-link --help >/dev/null 2>&1; then
			ENGINE_SINGBOX_DECODE=1
		fi
		printf '%s' "$_sb_ver" | grep -q 'transport\.xhttp' && ENGINE_SINGBOX_XHTTP=1
		if sing-box tools fetch --help >/dev/null 2>&1; then
			ENGINE_SINGBOX_FETCH=1
		fi
		printf '%s' "$_sb_ver" | grep -qiE 'amnezia|awg' && ENGINE_SINGBOX_AWG=1
	fi

	if command -v xray >/dev/null 2>&1; then
		ENGINE_HAS_XRAY=1
	fi

	if command -v awg >/dev/null 2>&1; then
		ENGINE_HAS_AWG_TOOLS=1
	fi
	if command -v wg >/dev/null 2>&1; then
		ENGINE_HAS_WG_TOOLS=1
	fi
	if [ -d /sys/module/amneziawg ] || (command -v modinfo >/dev/null 2>&1 && modinfo amneziawg >/dev/null 2>&1); then
		ENGINE_HAS_AWG_KMOD=1
	fi

	case "$ENGINE_MODE" in
		sing-box)
			if [ "$ENGINE_HAS_SINGBOX" -eq 1 ]; then
				if [ "$ENGINE_SINGBOX_DECODE" -eq 1 ]; then
					ENGINE_TIER="sing-box-modern"
					ENGINE_LABEL="sing-box (modern)"
				else
					ENGINE_TIER="sing-box-legacy"
					ENGINE_LABEL="sing-box (fallback parser)"
				fi
			fi
			;;
		xray)
			if [ "$ENGINE_HAS_XRAY" -eq 1 ]; then
				ENGINE_TIER="xray"
				ENGINE_LABEL="xray"
			fi
			;;
		none)
			ENGINE_TIER="none"
			ENGINE_LABEL="Ping + HTTPS"
			;;
		auto|*)
			if [ "$ENGINE_HAS_SINGBOX" -eq 1 ] && [ "$ENGINE_SINGBOX_DECODE" -eq 1 ]; then
				ENGINE_TIER="sing-box-modern"
				_sver=$(sing-box version 2>/dev/null | head -n 1 | awk '{print $3}')
				ENGINE_LABEL="sing-box ${_sver:-1.13+}"
			elif [ "$ENGINE_HAS_SINGBOX" -eq 1 ]; then
				ENGINE_TIER="sing-box-legacy"
				_sver=$(sing-box version 2>/dev/null | head -n 1 | awk '{print $3}')
				ENGINE_LABEL="sing-box ${_sver:-legacy} (fallback)"
			elif [ "$ENGINE_HAS_XRAY" -eq 1 ]; then
				ENGINE_TIER="xray"
				ENGINE_LABEL="xray"
			else
				ENGINE_TIER="none"
				ENGINE_LABEL="Ping + HTTPS"
			fi
			;;
	esac
}

detect_engine_json() {
	detect_engine
	_ifaces=$(list_vpn_interfaces | jq -Rcs 'split("\n") | map(select(length > 0))')
	[ -n "$_ifaces" ] || _ifaces="[]"
	jq -cn \
		--arg tier "$ENGINE_TIER" \
		--arg label "$ENGINE_LABEL" \
		--argjson sb "$ENGINE_HAS_SINGBOX" \
		--argjson sb_decode "$ENGINE_SINGBOX_DECODE" \
		--argjson sb_xhttp "$ENGINE_SINGBOX_XHTTP" \
		--argjson sb_fetch "$ENGINE_SINGBOX_FETCH" \
		--argjson sb_awg "$ENGINE_SINGBOX_AWG" \
		--argjson xray "$ENGINE_HAS_XRAY" \
		--argjson awg_tools "$ENGINE_HAS_AWG_TOOLS" \
		--argjson wg_tools "$ENGINE_HAS_WG_TOOLS" \
		--argjson awg_kmod "$ENGINE_HAS_AWG_KMOD" \
		--argjson podkop "$ENGINE_PODKOP_DETECTED" \
		--argjson mark "$ENGINE_ACTIVE_MARK" \
		--argjson ifaces "$_ifaces" \
		'{
			tier:$tier,
			label:$label,
			singbox:($sb == 1),
			singbox_decode:($sb_decode == 1),
			singbox_xhttp:($sb_xhttp == 1),
			singbox_fetch:($sb_fetch == 1),
			singbox_awg:($sb_awg == 1),
			xray:($xray == 1),
			awg_tools:($awg_tools == 1),
			wg_tools:($wg_tools == 1),
			awg_kmod:($awg_kmod == 1),
			podkop_detected:($podkop == 1),
			bypass_mark:$mark,
			vpn_interfaces:$ifaces
		}'
}
