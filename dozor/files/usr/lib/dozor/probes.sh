#!/bin/sh
# Probes (Ping, HTTPS, SSH:22, proxy transports, AmneziaWG/WireGuard), speedtest, subscription fetch, and daemon loop.

_AWG_TMP_IFACE=""
_AWG_TMP_TABLE=51899

cleanup_tmp_awg() {
	if [ -n "$_AWG_TMP_IFACE" ]; then
		ip rule del table "$_AWG_TMP_TABLE" 2>/dev/null || true
		ip route flush table "$_AWG_TMP_TABLE" 2>/dev/null || true
		ip link del "$_AWG_TMP_IFACE" 2>/dev/null || true
		_AWG_TMP_IFACE=""
	fi
}

probe_ping() {
	_host="$1"
	if [ "$PING_ENABLED" -eq 0 ]; then
		jq -cn '{ping_ok:null,ping_loss_pct:null,ping_ms:null}'
		return 0
	fi
	_pout="$RAM_DIR/ping.$$.out"
	ping -c "$PING_COUNT" -W 2 "$_host" >"$_pout" 2>&1 || true
	_loss=$(awk -F',' '/packet loss/ { for (i=1;i<=NF;i++) if ($i ~ /packet loss/) { gsub(/[^0-9]/,"",$i); print $i; exit } }' "$_pout")
	_avg=$(awk -F'/' '/round-trip|rtt/ { split($5, a, " "); print a[1]; exit }' "$_pout")
	rm -f "$_pout"
	[ -n "$_loss" ] || _loss=100
	if [ "$_loss" -lt 100 ] && [ -n "$_avg" ]; then
		jq -cn --argjson loss "$_loss" --argjson avg "$_avg" \
			'{ping_ok:true,ping_loss_pct:$loss,ping_ms:(($avg * 10 | round) / 10)}'
	else
		jq -cn --argjson loss "$_loss" \
			'{ping_ok:false,ping_loss_pct:$loss,ping_ms:null}'
	fi
}

probe_ssh() {
	_host="$1"
	if [ "$SSH_ENABLED" -eq 0 ]; then
		jq -cn '{ssh_ok:null,ssh_ms:null}'
		return 0
	fi
	if ! command -v nc >/dev/null 2>&1; then
		jq -cn '{ssh_ok:null,ssh_ms:null}'
		return 0
	fi
	_sout="$RAM_DIR/ssh.$$.out"
	rm -f "$_sout"
	_t0=$(now_ms)
	(sleep 1) | nc "$_host" 22 >"$_sout" 2>/dev/null &
	_pid=$!
	_elapsed=0
	_got=0
	while [ "$_elapsed" -lt "$SSH_TIMEOUT_SEC" ]; do
		if grep -q '^SSH-' "$_sout" 2>/dev/null; then
			_got=1
			break
		fi
		kill -0 "$_pid" 2>/dev/null || break
		sleep 1
		_elapsed=$((_elapsed + 1))
	done
	kill "$_pid" 2>/dev/null || true
	wait "$_pid" 2>/dev/null || true
	if [ "$_got" -eq 0 ] && grep -q '^SSH-' "$_sout" 2>/dev/null; then
		_got=1
	fi
	_t1=$(now_ms)
	_ms=$((_t1 - _t0))
	rm -f "$_sout"
	if [ "$_got" -eq 1 ]; then
		jq -cn --argjson ms "$_ms" '{ssh_ok:true,ssh_ms:$ms}'
	else
		jq -cn '{ssh_ok:false,ssh_ms:null}'
	fi
}

probe_https() {
	_url="$1"
	if [ "$HTTPS_ENABLED" -eq 0 ] || [ -z "$_url" ] || [ "$_url" = "-" ]; then
		jq -cn '{https_ok:null,https_code:null,https_ms:null,https_bytes:null}'
		return 0
	fi
	_res=$(curl -sS -o /dev/null -w '%{http_code} %{size_download} %{time_total}' --max-time "$HTTPS_TIMEOUT_SEC" "$_url" 2>/dev/null || true)
	_code=$(printf '%s' "$_res" | awk '{print $1}')
	_bytes=$(printf '%s' "$_res" | awk '{print $2}')
	_sec=$(printf '%s' "$_res" | awk '{print $3}')
	_code="${_code:-0}"
	_bytes="${_bytes:-0}"
	_sec="${_sec:-0}"
	if [ "$_code" -ge 200 ] 2>/dev/null && [ "$_code" -lt 500 ] 2>/dev/null; then
		_ms=$(awk -v s="$_sec" 'BEGIN { printf "%.1f", s * 1000 }')
		jq -cn --argjson code "$_code" --argjson ms "$_ms" --argjson bytes "$_bytes" \
			'{https_ok:true,https_code:$code,https_ms:$ms,https_bytes:$bytes}'
	else
		jq -cn '{https_ok:false,https_code:null,https_ms:null,https_bytes:null}'
	fi
}

run_with_timeout() {
	_timeout="$1"
	shift
	_rwt_t0=$(now_ms)
	"$@" &
	_pid=$!
	(
		_sp=""
		trap 'kill "$_sp" 2>/dev/null || true; exit 0' TERM INT
		_i=0
		while [ "$_i" -lt "$_timeout" ]; do
			kill -0 "$_pid" 2>/dev/null || exit 0
			sleep 1 &
			_sp=$!
			wait "$_sp" 2>/dev/null || true
			_i=$((_i + 1))
		done
		kill "$_pid" 2>/dev/null || true
		sleep 1
		kill -9 "$_pid" 2>/dev/null || true
	) &
	_wd=$!
	if wait "$_pid" 2>/dev/null; then
		_rc=0
	else
		_rc=$?
	fi
	_LAST_RUN_MS=$(($(now_ms) - _rwt_t0))
	kill "$_wd" 2>/dev/null || true
	wait "$_wd" 2>/dev/null || true
	return "$_rc"
}

find_free_loopback_port() {
	_p=$(rand_between 18400 18899)
	printf '%s\n' "$_p"
}

eval_download_result() {
	_rc="$1"
	_ms="$2"
	_bytes="$3"
	_min_req="$4"
	_errf="$5"
	if [ "$_rc" -eq 0 ] && [ "$_bytes" -ge "$_min_req" ]; then
		jq -cn --argjson ms "$_ms" --argjson bytes "$_bytes" '{ok:true,ms:$ms,bytes:$bytes,err:null}'
	else
		if [ "$_bytes" -gt 0 ] && [ "$_bytes" -le 24576 ]; then
			_err="16KB block / stall (${_bytes}B, rc=${_rc})"
		else
			_err=$(awk 'NF {print; exit}' "$_errf" 2>/dev/null || true)
			[ -n "$_err" ] || _err="rc=${_rc}, bytes=${_bytes}"
		fi
		jq -cn --argjson ms "$_ms" --argjson bytes "$_bytes" --arg err "$_err" '{ok:false,ms:$ms,bytes:$bytes,err:$err}'
	fi
}

probe_via_singbox() {
	_link="$1"
	_url="$2"
	_min_req="$3"
	_timeout="$4"
	_mark="$5"
	_cfg="$RAM_DIR/sb.$$.json"
	_bin="$RAM_DIR/sb.$$.bin"
	_errf="$RAM_DIR/sb.$$.err"
	rm -f "$_cfg" "$_bin" "$_errf"

	_ob=""
	if [ "$ENGINE_SINGBOX_DECODE" -eq 1 ]; then
		if ! _ob=$(sing-box tools decode-link "$_link" --compact 2>"$_errf"); then
			_err=$(head -n 1 "$_errf" 2>/dev/null || echo "decode error")
			rm -f "$_cfg" "$_bin" "$_errf"
			jq -cn --arg err "$_err" '{ok:false,ms:null,bytes:0,err:$err}'
			return 0
		fi
	else
		if ! _ob=$(decode_link_singbox_fallback "$_link" 2>"$_errf"); then
			_drc=$?
			rm -f "$_cfg" "$_bin" "$_errf"
			if [ "$_drc" -eq 2 ]; then
				jq -cn '{ok:null,ms:null,bytes:null,err:"unsupported_by_engine"}'
			else
				jq -cn '{ok:false,ms:null,bytes:0,err:"fallback decode error"}'
			fi
			return 0
		fi
	fi

	if ! printf '%s' "$_ob" | jq -c --argjson mark "$_mark" \
		'{log:{level:"error"},outbounds:[(. + {tag:"probe"} + (if $mark > 0 then {routing_mark:$mark} else {} end))]}' >"$_cfg" 2>"$_errf"; then
		_err=$(head -n 1 "$_errf" 2>/dev/null || echo "config error")
		rm -f "$_cfg" "$_bin" "$_errf"
		jq -cn --arg err "$_err" '{ok:false,ms:null,bytes:0,err:$err}'
		return 0
	fi

	_t0=$(now_ms)
	if [ "$ENGINE_SINGBOX_FETCH" -eq 1 ]; then
		_LAST_RUN_MS=0
		if run_with_timeout "$_timeout" sing-box tools fetch --disable-color -c "$_cfg" -o probe "$_url" >"$_bin" 2>"$_errf"; then
			_rc=0
		else
			_rc=$?
		fi
		_ms="$_LAST_RUN_MS"
	else
		_port=$(find_free_loopback_port)
		jq -c --argjson port "$_port" \
			'. + {inbounds:[{type:"socks",tag:"in",listen:"127.0.0.1",listen_port:$port}]}' "$_cfg" >"${_cfg}.sock"
		mv "${_cfg}.sock" "$_cfg"
		sing-box run --disable-color -c "$_cfg" >/dev/null 2>"$_errf" &
		_sb_pid=$!
		sleep 1
		if curl -sS --socks5-hostname "127.0.0.1:${_port}" --max-time "$_timeout" -o "$_bin" "$_url" 2>>"$_errf"; then
			_rc=0
		else
			_rc=$?
		fi
		kill "$_sb_pid" 2>/dev/null || true
		wait "$_sb_pid" 2>/dev/null || true
		_t1=$(now_ms)
		_ms=$((_t1 - _t0))
	fi
	_bytes=0
	[ -f "$_bin" ] && _bytes=$(wc -c < "$_bin" | tr -d ' ')
	_out=$(eval_download_result "$_rc" "$_ms" "$_bytes" "$_min_req" "$_errf")
	rm -f "$_cfg" "$_bin" "$_errf"
	printf '%s\n' "$_out"
}

probe_via_xray() {
	_link="$1"
	_url="$2"
	_min_req="$3"
	_timeout="$4"
	_mark="$5"
	_cfg="$RAM_DIR/xr.$$.json"
	_bin="$RAM_DIR/xr.$$.bin"
	_errf="$RAM_DIR/xr.$$.err"
	rm -f "$_cfg" "$_bin" "$_errf"

	if ! _ob=$(decode_link_xray_outbound "$_link" "$_mark" 2>"$_errf"); then
		_drc=$?
		rm -f "$_cfg" "$_bin" "$_errf"
		if [ "$_drc" -eq 2 ]; then
			jq -cn '{ok:null,ms:null,bytes:null,err:"unsupported_by_xray"}'
		else
			jq -cn '{ok:false,ms:null,bytes:0,err:"xray decode error"}'
		fi
		return 0
	fi

	_port=$(find_free_loopback_port)
	jq -cn --argjson ob "$_ob" --argjson port "$_port" \
		'{log:{loglevel:"error"},inbounds:[{listen:"127.0.0.1",port:$port,protocol:"socks",settings:{udp:true}}],outbounds:[$ob]}' >"$_cfg"

	_t0=$(now_ms)
	xray run -c "$_cfg" >/dev/null 2>"$_errf" &
	_xpid=$!
	sleep 1
	if curl -sS --socks5-hostname "127.0.0.1:${_port}" --max-time "$_timeout" -o "$_bin" "$_url" 2>>"$_errf"; then
		_rc=0
	else
		_rc=$?
	fi
	kill "$_xpid" 2>/dev/null || true
	wait "$_xpid" 2>/dev/null || true
	_t1=$(now_ms)
	_ms=$((_t1 - _t0))
	_bytes=0
	[ -f "$_bin" ] && _bytes=$(wc -c < "$_bin" | tr -d ' ')
	_out=$(eval_download_result "$_rc" "$_ms" "$_bytes" "$_min_req" "$_errf")
	rm -f "$_cfg" "$_bin" "$_errf"
	printf '%s\n' "$_out"
}

probe_via_iface() {
	_dev="$1"
	_url="$2"
	_min_req="$3"
	_timeout="$4"
	_bin="$RAM_DIR/if.$$.bin"
	_errf="$RAM_DIR/if.$$.err"
	rm -f "$_bin" "$_errf"

	if ! ip link show "$_dev" >/dev/null 2>&1; then
		jq -cn --arg d "$_dev" '{ok:false,ms:null,bytes:0,err:("interface " + $d + " down/missing")}'
		return 0
	fi
	_t0=$(now_ms)
	if curl -sS --interface "$_dev" --max-time "$_timeout" -o "$_bin" "$_url" 2>"$_errf"; then
		_rc=0
	else
		_rc=$?
	fi
	_t1=$(now_ms)
	_ms=$((_t1 - _t0))
	_bytes=0
	[ -f "$_bin" ] && _bytes=$(wc -c < "$_bin" | tr -d ' ')
	_out=$(eval_download_result "$_rc" "$_ms" "$_bytes" "$_min_req" "$_errf")
	rm -f "$_bin" "$_errf"
	printf '%s\n' "$_out"
}

probe_via_awg_conf() {
	_link="$1"
	_url="$2"
	_min_req="$3"
	_timeout="$4"
	_mark="$5"
	_core="${_link%%#*}"
	_b64="${_core#*://}"
	_ini=$(b64decode "$_b64" 2>/dev/null || true)
	if [ -z "$_ini" ]; then
		jq -cn '{ok:false,ms:null,bytes:0,err:"invalid awg config"}'
		return 0
	fi

	if ! is_awg_conf_text "$_ini" && [ "$ENGINE_HAS_SINGBOX" -eq 1 ]; then
		probe_via_singbox "$_link" "$_url" "$_min_req" "$_timeout" "$_mark"
		return 0
	fi

	if [ "$ENGINE_HAS_AWG_TOOLS" -eq 0 ] || [ "$ENGINE_HAS_AWG_KMOD" -eq 0 ] || ! command -v ip >/dev/null 2>&1; then
		jq -cn '{ok:null,ms:null,bytes:null,err:"no_awg_engine"}'
		return 0
	fi

	_priv=$(parse_awg_ini_value "$_ini" "PrivateKey")
	_addr=$(parse_awg_ini_value "$_ini" "Address" | awk -F',' '{gsub(/^[[:space:]]+|[[:space:]]+$/,"",$1); print $1}')
	_mtu=$(parse_awg_ini_value "$_ini" "MTU")
	_pub=$(parse_awg_ini_value "$_ini" "PublicKey")
	_psk=$(parse_awg_ini_value "$_ini" "PresharedKey")
	_ep=$(parse_awg_ini_value "$_ini" "Endpoint")
	_jc=$(parse_awg_ini_value "$_ini" "Jc")
	_jmin=$(parse_awg_ini_value "$_ini" "Jmin")
	_jmax=$(parse_awg_ini_value "$_ini" "Jmax")
	_s1=$(parse_awg_ini_value "$_ini" "S1")
	_s2=$(parse_awg_ini_value "$_ini" "S2")
	_h1=$(parse_awg_ini_value "$_ini" "H1")
	_h2=$(parse_awg_ini_value "$_ini" "H2")
	_h3=$(parse_awg_ini_value "$_ini" "H3")
	_h4=$(parse_awg_ini_value "$_ini" "H4")

	_dev="pw_awg$$"
	_awgcfg="$RAM_DIR/awg.$$.conf"
	_bin="$RAM_DIR/awg.$$.bin"
	_errf="$RAM_DIR/awg.$$.err"
	rm -f "$_awgcfg" "$_bin" "$_errf"

	{
		printf '[Interface]\nPrivateKey = %s\n' "$_priv"
		[ "$_mark" -gt 0 ] 2>/dev/null && printf 'FwMark = %s\n' "$_mark"
		[ -n "$_jc" ] && printf 'Jc = %s\n' "$_jc"
		[ -n "$_jmin" ] && printf 'Jmin = %s\n' "$_jmin"
		[ -n "$_jmax" ] && printf 'Jmax = %s\n' "$_jmax"
		[ -n "$_s1" ] && printf 'S1 = %s\n' "$_s1"
		[ -n "$_s2" ] && printf 'S2 = %s\n' "$_s2"
		[ -n "$_h1" ] && printf 'H1 = %s\n' "$_h1"
		[ -n "$_h2" ] && printf 'H2 = %s\n' "$_h2"
		[ -n "$_h3" ] && printf 'H3 = %s\n' "$_h3"
		[ -n "$_h4" ] && printf 'H4 = %s\n' "$_h4"
		printf '\n[Peer]\nPublicKey = %s\n' "$_pub"
		[ -n "$_psk" ] && printf 'PresharedKey = %s\n' "$_psk"
		printf 'Endpoint = %s\nAllowedIPs = 0.0.0.0/0\n' "$_ep"
	} > "$_awgcfg"

	_AWG_TMP_IFACE="$_dev"
	if ! ip link add dev "$_dev" type amneziawg 2>"$_errf"; then
		cleanup_tmp_awg
		rm -f "$_awgcfg" "$_bin" "$_errf"
		jq -cn '{ok:null,ms:null,bytes:null,err:"no_awg_engine"}'
		return 0
	fi
	if ! awg setconf "$_dev" "$_awgcfg" 2>"$_errf" || \
		! ip addr add "$_addr" dev "$_dev" 2>>"$_errf" || \
		! ip link set mtu "${_mtu:-1280}" up dev "$_dev" 2>>"$_errf"; then
		_err=$(head -n 1 "$_errf" 2>/dev/null || echo "awg setup failed")
		cleanup_tmp_awg
		rm -f "$_awgcfg" "$_bin" "$_errf"
		jq -cn --arg err "$_err" '{ok:false,ms:null,bytes:0,err:$err}'
		return 0
	fi

	ip route replace default dev "$_dev" table "$_AWG_TMP_TABLE" 2>/dev/null || true
	ip rule add oif "$_dev" table "$_AWG_TMP_TABLE" priority 100 2>/dev/null || true

	_t0=$(now_ms)
	if curl -sS --interface "$_dev" --max-time "$_timeout" -o "$_bin" "$_url" 2>"$_errf"; then
		_rc=0
	else
		_rc=$?
	fi
	_t1=$(now_ms)
	_ms=$((_t1 - _t0))
	_bytes=0
	[ -f "$_bin" ] && _bytes=$(wc -c < "$_bin" | tr -d ' ')
	_out=$(eval_download_result "$_rc" "$_ms" "$_bytes" "$_min_req" "$_errf")
	cleanup_tmp_awg
	rm -f "$_awgcfg" "$_bin" "$_errf"
	printf '%s\n' "$_out"
}

probe_transport() {
	_type="$1"
	_link="$2"
	_payload_bytes="$3"
	_min_req="$4"
	if [ "${_FORCE_TRANSPORT:-0}" -eq 0 ] && [ "${TRANSPORT_CHECK_ENABLED:-1}" -eq 0 ]; then
		jq -cn '{ok:null,ms:null,bytes:null,err:null}'
		return 0
	fi
	if [ -z "$_link" ]; then
		jq -cn '{ok:null,ms:null,bytes:null,err:null}'
		return 0
	fi

	_url=$(build_payload_url "$_payload_bytes")
	_scheme=$(printf '%s' "${_link%%://*}" | tr 'A-Z' 'a-z')

	if [ "$_scheme" = "iface" ]; then
		_dev="${_link#iface://}"
		_dev="${_dev%%#*}"
		probe_via_iface "$_dev" "$_url" "$_min_req" "$TRANSPORT_TIMEOUT_SEC"
		return 0
	fi
	if [ "$_scheme" = "awgconf" ] || [ "$_scheme" = "wgconf" ]; then
		probe_via_awg_conf "$_link" "$_url" "$_min_req" "$TRANSPORT_TIMEOUT_SEC" "$ENGINE_ACTIVE_MARK"
		return 0
	fi

	case "$ENGINE_TIER" in
		sing-box-modern)
			if [ "$_type" = "xhttp" ] && [ "$ENGINE_SINGBOX_XHTTP" -eq 0 ]; then
				if [ "$ENGINE_HAS_XRAY" -eq 1 ]; then
					probe_via_xray "$_link" "$_url" "$_min_req" "$TRANSPORT_TIMEOUT_SEC" "$ENGINE_ACTIVE_MARK"
				else
					jq -cn '{ok:null,ms:null,bytes:null,err:"unsupported_by_engine"}'
				fi
			else
				probe_via_singbox "$_link" "$_url" "$_min_req" "$TRANSPORT_TIMEOUT_SEC" "$ENGINE_ACTIVE_MARK"
			fi
			;;
		sing-box-legacy)
			if [ "$_type" = "xhttp" ]; then
				if [ "$ENGINE_HAS_XRAY" -eq 1 ]; then
					probe_via_xray "$_link" "$_url" "$_min_req" "$TRANSPORT_TIMEOUT_SEC" "$ENGINE_ACTIVE_MARK"
				else
					jq -cn '{ok:null,ms:null,bytes:null,err:"unsupported_by_engine"}'
				fi
			else
				probe_via_singbox "$_link" "$_url" "$_min_req" "$TRANSPORT_TIMEOUT_SEC" "$ENGINE_ACTIVE_MARK"
			fi
			;;
		xray)
			probe_via_xray "$_link" "$_url" "$_min_req" "$TRANSPORT_TIMEOUT_SEC" "$ENGINE_ACTIVE_MARK"
			;;
		*)
			jq -cn '{ok:null,ms:null,bytes:null,err:"no_proxy_engine"}'
			;;
	esac
}

validate_config() {
	init_storage
	detect_engine
	if [ ! -f "$TARGETS_FILE" ]; then
		log_err "File not found: $TARGETS_FILE"
		return 1
	fi
	_norm="$RAM_DIR/targets.check.norm.$$"
	normalize_targets "$_norm"
	_ok=0
	_fail=0
	while IFS='|' read -r _name _host _type _val; do
		if [ -z "$_name" ] || [ -z "$_host" ] || [ -z "$_type" ]; then
			printf 'FAIL | Invalid line (too few fields): %s|%s|%s\n' "$_name" "$_host" "$_type"
			_fail=$((_fail + 1))
			continue
		fi
		case "$_type" in
			host)
				printf 'OK   | %-16s | %-18s | host (%s)\n' "$_name" "$_host" "${_val:-none}"
				_ok=$((_ok + 1))
				;;
			reality|xhttp|vless|hy2|trojan|ss|awg|wg)
				if [ -z "$_val" ]; then
					printf 'FAIL | %-16s | %-18s | %s (empty link)\n' "$_name" "$_host" "$_type"
					_fail=$((_fail + 1))
				elif [ "$_type" = "awg" ] || [ "$_type" = "wg" ]; then
					printf 'OK   | %-16s | %-18s | %s\n' "$_name" "$_host" "$_type"
					_ok=$((_ok + 1))
				elif [ "$ENGINE_SINGBOX_DECODE" -eq 1 ]; then
					if sing-box tools decode-link "$_val" --compact >/dev/null 2>"$RAM_DIR/decode.$$.err"; then
						printf 'OK   | %-16s | %-18s | %s\n' "$_name" "$_host" "$_type"
						_ok=$((_ok + 1))
					else
						_derr=$(head -n 1 "$RAM_DIR/decode.$$.err" 2>/dev/null || echo "decode error")
						printf 'FAIL | %-16s | %-18s | %s: %s\n' "$_name" "$_host" "$_type" "$_derr"
						_fail=$((_fail + 1))
					fi
				else
					if _p=$(parse_single_link "$_val"); then
						_perr=$(printf '%s' "$_p" | awk -F'|' '{print $6}')
						if [ -z "$_perr" ]; then
							printf 'OK   | %-16s | %-18s | %s (syntax)\n' "$_name" "$_host" "$_type"
							_ok=$((_ok + 1))
						else
							printf 'FAIL | %-16s | %-18s | %s: %s\n' "$_name" "$_host" "$_type" "$_perr"
							_fail=$((_fail + 1))
						fi
					else
						printf 'FAIL | %-16s | %-18s | %s: invalid URI\n' "$_name" "$_host" "$_type"
						_fail=$((_fail + 1))
					fi
				fi
				;;
			*)
				printf 'FAIL | %-16s | %-18s | unknown type "%s"\n' "$_name" "$_host" "$_type"
				_fail=$((_fail + 1))
				;;
		esac
	done < "$_norm"
	rm -f "$_norm" "$RAM_DIR/decode.$$.err"
	printf '\nTotal: %d OK, %d errors (engine: %s, podkop mark: %s).\n' "$_ok" "$_fail" "$ENGINE_LABEL" "$ENGINE_ACTIVE_MARK"
	[ "$_fail" -eq 0 ]
}

fmt_cell() {
	_ok="$1"
	_ms="$2"
	_bytes="$3"
	case "$_ok" in
		null|'') printf '—' ;;
		true)    printf 'OK %sms' "$_ms" ;;
		*)
			if [ -n "$_bytes" ] && [ "$_bytes" != "null" ] && [ "$_bytes" -gt 0 ] 2>/dev/null && [ "$_bytes" -le 24576 ]; then
				printf 'STALL(%sB)' "$_bytes"
			else
				printf 'FAIL'
			fi
			;;
	esac
}

transport_pause() {
	_d=$(rand_between "$INTER_TRANSPORT_DELAY_MIN" "$INTER_TRANSPORT_DELAY_MAX")
	[ "$_d" -gt 0 ] 2>/dev/null && sleep "$_d"
}

run_once() {
	_quiet="${1:-0}"
	init_storage
	detect_engine
	if ! acquire_lock; then
		[ "$_quiet" -eq 0 ] && printf 'Another probe cycle is already running, skipping.\n'
		return 0
	fi

	_norm="$RAM_DIR/targets.norm.$$"
	_servers_list="$RAM_DIR/servers.list.$$"
	normalize_targets "$_norm" || { release_lock; return 1; }
	: > "$_servers_list"
	while IFS='|' read -r _name _host _type _val; do
		[ -n "$_name" ] || continue
		grep -qxF "${_name}|${_host}" "$_servers_list" 2>/dev/null || printf '%s|%s\n' "$_name" "$_host" >> "$_servers_list"
	done < "$_norm"

	_total=$(wc -l < "$_servers_list" | tr -d ' ')
	_ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
	_epoch=$(date +%s)
	_local_ts=$(date '+%Y-%m-%d %H:%M:%S')

	if [ "$_quiet" -eq 0 ]; then
		printf '\n[%s] Probe (%s-%s KB, engine=%s, fwmark=%s):\n' \
			"$_local_ts" "$PAYLOAD_MIN_KB" "$PAYLOAD_MAX_KB" "$ENGINE_LABEL" "$ENGINE_ACTIVE_MARK"
		printf '%-14s %-14s %-12s %-12s %-12s %-12s\n' "Server" "Ping" "Reality" "XHTTP" "HY2" "Other"
		printf '%s\n' '--------------------------------------------------------------------------------'
	fi

	_idx=0
	while IFS='|' read -r _srv _ip; do
		[ "$_DAEMON_STOP" -eq 1 ] && break
		_idx=$((_idx + 1))
		set_run_state "$_srv" "probing" "$_idx" "$_total"

		_https_url="-"
		_rel_link=""
		_xhttp_link=""
		_vless_link=""
		_hy2_link=""
		_trojan_link=""
		_ss_link=""
		_awg_link=""
		_wg_link=""

		while IFS='|' read -r _tn _th _tt _tv; do
			[ "$_tn" = "$_srv" ] || continue
			case "$_tt" in
				host)    _https_url="$_tv" ;;
				reality) _rel_link="$_tv" ;;
				xhttp)   _xhttp_link="$_tv" ;;
				vless)   _vless_link="$_tv" ;;
				hy2)     _hy2_link="$_tv" ;;
				trojan)  _trojan_link="$_tv" ;;
				ss)      _ss_link="$_tv" ;;
				awg)     _awg_link="$_tv" ;;
				wg)      _wg_link="$_tv" ;;
			esac
		done < "$_norm"

		_pjson=$(probe_ping "$_ip")
		_sjson=$(probe_ssh "$_ip")
		_hjson=$(probe_https "$_https_url")

		_kb=$(rand_between "$PAYLOAD_MIN_KB" "$PAYLOAD_MAX_KB")
		_pbytes=$((_kb * 1024))
		_rjson=$(probe_transport "reality" "$_rel_link" "$_pbytes" "$MIN_BYTES")
		[ -n "$_rel_link" ] && [ -n "$_xhttp_link$_vless_link$_hy2_link$_trojan_link$_ss_link$_awg_link$_wg_link" ] && transport_pause

		_kb=$(rand_between "$PAYLOAD_MIN_KB" "$PAYLOAD_MAX_KB")
		_pbytes=$((_kb * 1024))
		_xjson=$(probe_transport "xhttp" "$_xhttp_link" "$_pbytes" "$MIN_BYTES")
		[ -n "$_xhttp_link" ] && [ -n "$_vless_link$_hy2_link$_trojan_link$_ss_link$_awg_link$_wg_link" ] && transport_pause

		_kb=$(rand_between "$PAYLOAD_MIN_KB" "$PAYLOAD_MAX_KB")
		_pbytes=$((_kb * 1024))
		_vjson=$(probe_transport "vless" "$_vless_link" "$_pbytes" "$MIN_BYTES")
		[ -n "$_vless_link" ] && [ -n "$_hy2_link$_trojan_link$_ss_link$_awg_link$_wg_link" ] && transport_pause

		_kb=$(rand_between "$PAYLOAD_MIN_KB" "$PAYLOAD_MAX_KB")
		_pbytes=$((_kb * 1024))
		_yjson=$(probe_transport "hy2" "$_hy2_link" "$_pbytes" "$MIN_BYTES")
		[ -n "$_hy2_link" ] && [ -n "$_trojan_link$_ss_link$_awg_link$_wg_link" ] && transport_pause

		_kb=$(rand_between "$PAYLOAD_MIN_KB" "$PAYLOAD_MAX_KB")
		_pbytes=$((_kb * 1024))
		_tjson=$(probe_transport "trojan" "$_trojan_link" "$_pbytes" "$MIN_BYTES")
		[ -n "$_trojan_link" ] && [ -n "$_ss_link$_awg_link$_wg_link" ] && transport_pause

		_kb=$(rand_between "$PAYLOAD_MIN_KB" "$PAYLOAD_MAX_KB")
		_pbytes=$((_kb * 1024))
		_ssjson=$(probe_transport "ss" "$_ss_link" "$_pbytes" "$MIN_BYTES")
		[ -n "$_ss_link" ] && [ -n "$_awg_link$_wg_link" ] && transport_pause

		_kb=$(rand_between "$PAYLOAD_MIN_KB" "$PAYLOAD_MAX_KB")
		_pbytes=$((_kb * 1024))
		_ajson=$(probe_transport "awg" "$_awg_link" "$_pbytes" "$MIN_BYTES")
		[ -n "$_awg_link" ] && [ -n "$_wg_link" ] && transport_pause

		_kb=$(rand_between "$PAYLOAD_MIN_KB" "$PAYLOAD_MAX_KB")
		_pbytes=$((_kb * 1024))
		_wjson=$(probe_transport "wg" "$_wg_link" "$_pbytes" "$MIN_BYTES")

		[ "$_DAEMON_STOP" -eq 1 ] && break

		_rec=$(jq -cn \
			--arg ts "$_ts" \
			--argjson epoch "$_epoch" \
			--arg name "$_srv" \
			--arg host "$_ip" \
			--argjson p "$_pjson" \
			--argjson s "$_sjson" \
			--argjson h "$_hjson" \
			--argjson r "$_rjson" \
			--argjson x "$_xjson" \
			--argjson v "$_vjson" \
			--argjson y "$_yjson" \
			--argjson t "$_tjson" \
			--argjson ss "$_ssjson" \
			--argjson a "$_ajson" \
			--argjson w "$_wjson" \
			'{
				ts:$ts, ts_epoch:$epoch, name:$name, host:$host,
				ping_ok:$p.ping_ok, ping_loss_pct:$p.ping_loss_pct, ping_ms:$p.ping_ms,
				ssh_ok:$s.ssh_ok, ssh_ms:$s.ssh_ms,
				https_ok:$h.https_ok, https_code:$h.https_code, https_ms:$h.https_ms, https_bytes:$h.https_bytes,
				reality_ok:$r.ok, reality_ms:$r.ms, reality_bytes:$r.bytes, reality_err:$r.err,
				xhttp_ok:$x.ok, xhttp_ms:$x.ms, xhttp_bytes:$x.bytes, xhttp_err:$x.err,
				vless_ok:$v.ok, vless_ms:$v.ms, vless_bytes:$v.bytes, vless_err:$v.err,
				hy2_ok:$y.ok, hy2_ms:$y.ms, hy2_bytes:$y.bytes, hy2_err:$y.err,
				trojan_ok:$t.ok, trojan_ms:$t.ms, trojan_bytes:$t.bytes, trojan_err:$t.err,
				ss_ok:$ss.ok, ss_ms:$ss.ms, ss_bytes:$ss.bytes, ss_err:$ss.err,
				awg_ok:$a.ok, awg_ms:$a.ms, awg_bytes:$a.bytes, awg_err:$a.err,
				wg_ok:$w.ok, wg_ms:$w.ms, wg_bytes:$w.bytes, wg_err:$w.err
			}')
		printf '%s\n' "$_rec" >> "$RAM_DIR/results.jsonl"

		if [ "$_quiet" -eq 0 ]; then
			_pok=$(printf '%s' "$_rec" | jq -r '.ping_ok')
			_pms=$(printf '%s' "$_rec" | jq -r '.ping_ms')
			_rok=$(printf '%s' "$_rec" | jq -r '.reality_ok')
			_rms=$(printf '%s' "$_rec" | jq -r '.reality_ms')
			_rb=$(printf '%s' "$_rec" | jq -r '.reality_bytes')
			_xok=$(printf '%s' "$_rec" | jq -r '.xhttp_ok')
			_xms=$(printf '%s' "$_rec" | jq -r '.xhttp_ms')
			_xb=$(printf '%s' "$_rec" | jq -r '.xhttp_bytes')
			_yok=$(printf '%s' "$_rec" | jq -r '.hy2_ok')
			_yms=$(printf '%s' "$_rec" | jq -r '.hy2_ms')
			_yb=$(printf '%s' "$_rec" | jq -r '.hy2_bytes')
			if [ "$_pok" = "true" ]; then
				_pcell="OK ${_pms}ms"
			elif [ "$_pok" = "null" ]; then
				_pcell="—"
			else
				_pcell="FAIL"
			fi
			_rcell=$(fmt_cell "$_rok" "$_rms" "$_rb")
			_xcell=$(fmt_cell "$_xok" "$_xms" "$_xb")
			_ycell=$(fmt_cell "$_yok" "$_yms" "$_yb")
			_ocell="—"
			for _k in trojan ss awg wg vless; do
				_kok=$(printf '%s' "$_rec" | jq -r ".${_k}_ok")
				if [ "$_kok" != "null" ]; then
					_kms=$(printf '%s' "$_rec" | jq -r ".${_k}_ms")
					_kb=$(printf '%s' "$_rec" | jq -r ".${_k}_bytes")
					_ocell="${_k}:$(fmt_cell "$_kok" "$_kms" "$_kb")"
					break
				fi
			done
			printf '%-14s %-14s %-12s %-12s %-12s %-12s\n' \
				"$_srv" "$_pcell" "$_rcell" "$_xcell" "$_ycell" "$_ocell"
		fi
	done < "$_servers_list"

	rm -f "$_norm" "$_servers_list"
	release_lock
}

run_speedtest() {
	_target_srv="${1:-}"
	init_storage
	detect_engine
	_norm="$RAM_DIR/targets.st.$$"
	normalize_targets "$_norm" || { printf '{"error":"targets not found"}\n'; return 1; }
	_res_rows="$RAM_DIR/st.rows.$$"
	: > "$_res_rows"
	_sbytes="${SPEEDTEST_BYTES:-1048576}"
	_smin=$((_sbytes / 2))
	_old_timeout="$TRANSPORT_TIMEOUT_SEC"
	TRANSPORT_TIMEOUT_SEC=12
	_FORCE_TRANSPORT=1

	while IFS='|' read -r _name _host _type _val; do
		[ -n "$_target_srv" ] && [ "$_name" != "$_target_srv" ] && continue
		case "$_type" in
			reality|xhttp|vless|hy2|trojan|ss|awg|wg) ;;
			*) continue ;;
		esac
		_jr=$(probe_transport "$_type" "$_val" "$_sbytes" "$_smin")
		_mbps=$(printf '%s' "$_jr" | jq -r 'if .ok == true and .ms > 0 then ((((.bytes * 8) / (.ms / 1000)) / 1000000) * 100 | round / 100) else null end')
		printf '%s' "$_jr" | jq -c --arg name "$_name" --arg host "$_host" --arg type "$_type" --argjson mbps "$_mbps" \
			'. + {server:$name, host:$host, type:$type, mbps:$mbps}' >> "$_res_rows"
	done < "$_norm"

	_FORCE_TRANSPORT=0
	TRANSPORT_TIMEOUT_SEC="$_old_timeout"
	rm -f "$_norm"
	if [ -s "$_res_rows" ]; then
		jq -cs --argjson bytes "$_sbytes" '{bytes_target:$bytes, results:.}' "$_res_rows"
	else
		jq -cn --argjson bytes "$_sbytes" '{bytes_target:$bytes, results:[]}'
	fi
	rm -f "$_res_rows"
}

_curl_socks_check() {
	_socks_port="$1"
	_url="$2"
	_timeout="$3"
	_res=$(curl -sS --socks5-hostname "127.0.0.1:${_socks_port}" --max-time "$_timeout" -o /dev/null -w '%{http_code} %{time_total}' "$_url" 2>/dev/null || true)
	_code=$(printf '%s' "$_res" | awk '{print $1}')
	_sec=$(printf '%s' "$_res" | awk '{print $2}')
	_code="${_code:-0}"
	_sec="${_sec:-0}"
	_ms=$(awk -v s="$_sec" 'BEGIN { printf "%.0f", s * 1000 }')
	if [ "$_code" -ge 200 ] 2>/dev/null && [ "$_code" -lt 500 ] 2>/dev/null; then
		jq -cn --argjson ms "$_ms" '{ok:true,ms:$ms}'
	else
		jq -cn --argjson ms "$_ms" '{ok:false,ms:$ms}'
	fi
}

_curl_iface_check() {
	_dev="$1"
	_url="$2"
	_timeout="$3"
	_res=$(curl -sS --interface "$_dev" --max-time "$_timeout" -o /dev/null -w '%{http_code} %{time_total}' "$_url" 2>/dev/null || true)
	_code=$(printf '%s' "$_res" | awk '{print $1}')
	_sec=$(printf '%s' "$_res" | awk '{print $2}')
	_code="${_code:-0}"
	_sec="${_sec:-0}"
	_ms=$(awk -v s="$_sec" 'BEGIN { printf "%.0f", s * 1000 }')
	if [ "$_code" -ge 200 ] 2>/dev/null && [ "$_code" -lt 500 ] 2>/dev/null; then
		jq -cn --argjson ms "$_ms" '{ok:true,ms:$ms}'
	else
		jq -cn --argjson ms "$_ms" '{ok:false,ms:$ms}'
	fi
}

run_service_check() {
	_target_srv="${1:-}"
	init_storage
	detect_engine
	_norm="$RAM_DIR/targets.svc.$$"
	normalize_targets "$_norm" || { printf '{"error":"targets not found"}\n'; return 1; }
	_servers="$RAM_DIR/svc.srvs.$$"
	: > "$_servers"
	while IFS='|' read -r _name _host _type _val; do
		[ -n "$_target_srv" ] && [ "$_name" != "$_target_srv" ] && continue
		grep -qxF "${_name}|${_host}" "$_servers" 2>/dev/null || printf '%s|%s\n' "$_name" "$_host" >> "$_servers"
	done < "$_norm"

	_targets_str="${SERVICE_TARGETS:-YouTube|https://www.youtube.com/generate_204,Instagram|https://i.instagram.com/robots.txt,Telegram|https://api.telegram.org}"
	_svc_list="$RAM_DIR/svc.targets.$$"
	printf '%s\n' "$_targets_str" | tr ',' '\n' > "$_svc_list"

	_rows="$RAM_DIR/svc.rows.$$"
	: > "$_rows"
	_timeout=4

	while IFS='|' read -r _srv _host; do
		_ptype=""
		_plink=""
		for _pref in reality xhttp vless hy2 trojan ss awg wg; do
			_hit=$(awk -F'|' -v s="$_srv" -v t="$_pref" '$1==s && $3==t {print $4; exit}' "$_norm")
			if [ -n "$_hit" ]; then
				_ptype="$_pref"
				_plink="$_hit"
				break
			fi
		done
		[ -n "$_plink" ] || continue

		_scheme=$(printf '%s' "${_plink%%://*}" | tr 'A-Z' 'a-z')
		_items_file="$RAM_DIR/svc.items.$$"
		_items_dir="$RAM_DIR/svc.idir.$$"
		: > "$_items_file"
		rm -rf "$_items_dir"
		mkdir -p "$_items_dir"
		_daemon_pid=""
		_port=""
		_cfg="$RAM_DIR/svc.cfg.$$.json"
		rm -f "$_cfg"
		_idx=0

		if [ "$_scheme" = "iface" ]; then
			_dev="${_plink#iface://}"
			_dev="${_dev%%#*}"
			while IFS='|' read -r _lbl _url; do
				_lbl=$(trim "$_lbl")
				_url=$(trim "$_url")
				[ -n "$_lbl" ] && [ -n "$_url" ] || continue
				_idx=$((_idx + 1))
				(
					_r=$(_curl_iface_check "$_dev" "$_url" "$_timeout")
					printf '%s' "$_r" | jq -c --arg label "$_lbl" --arg url "$_url" '. + {label:$label,url:$url}' > "$_items_dir/${_idx}.json"
				) &
			done < "$_svc_list"
			wait
		elif [ "$ENGINE_HAS_SINGBOX" -eq 1 ] && { [ "$_ptype" != "xhttp" ] || [ "$ENGINE_SINGBOX_XHTTP" -eq 1 ]; }; then
			if [ "$ENGINE_SINGBOX_DECODE" -eq 1 ]; then
				_ob=$(sing-box tools decode-link "$_plink" --compact 2>/dev/null || true)
			else
				_ob=$(decode_link_singbox_fallback "$_plink" 2>/dev/null || true)
			fi
			if [ -n "$_ob" ]; then
				if [ "$ENGINE_SINGBOX_FETCH" -eq 1 ]; then
					if printf '%s' "$_ob" | jq -c --argjson mark "$ENGINE_ACTIVE_MARK" \
						'{log:{level:"error"},outbounds:[(. + {tag:"probe"} + (if $mark > 0 then {routing_mark:$mark} else {} end))]}' >"$_cfg" 2>/dev/null; then
						while IFS='|' read -r _lbl _url; do
							_lbl=$(trim "$_lbl")
							_url=$(trim "$_url")
							[ -n "$_lbl" ] && [ -n "$_url" ] || continue
							_idx=$((_idx + 1))
							(
								_LAST_RUN_MS=0
								if run_with_timeout "$_timeout" sing-box tools fetch --disable-color -c "$_cfg" -o probe "$_url" >/dev/null 2>&1; then
									_ok="true"
								else
									_ok="false"
								fi
								jq -cn --arg label "$_lbl" --arg url "$_url" --argjson ok "$_ok" --argjson ms "$_LAST_RUN_MS" \
									'{label:$label,url:$url,ok:$ok,ms:$ms}' > "$_items_dir/${_idx}.json"
							) &
						done < "$_svc_list"
						wait
					fi
				else
					_port=$(find_free_loopback_port)
					if printf '%s' "$_ob" | jq -c --argjson port "$_port" --argjson mark "$ENGINE_ACTIVE_MARK" \
						'{log:{level:"error"},inbounds:[{type:"socks",tag:"in",listen:"127.0.0.1",listen_port:$port}],outbounds:[(. + {tag:"probe"} + (if $mark > 0 then {routing_mark:$mark} else {} end))]}' >"$_cfg" 2>/dev/null; then
						sing-box run --disable-color -c "$_cfg" >/dev/null 2>&1 &
						_daemon_pid=$!
						sleep 1
						_upids=""
						while IFS='|' read -r _lbl _url; do
							_lbl=$(trim "$_lbl")
							_url=$(trim "$_url")
							[ -n "$_lbl" ] && [ -n "$_url" ] || continue
							_idx=$((_idx + 1))
							(
								_r=$(_curl_socks_check "$_port" "$_url" "$_timeout")
								printf '%s' "$_r" | jq -c --arg label "$_lbl" --arg url "$_url" '. + {label:$label,url:$url}' > "$_items_dir/${_idx}.json"
							) &
							_upids="$_upids $!"
						done < "$_svc_list"
						for _up in $_upids; do
							wait "$_up" 2>/dev/null || true
						done
						kill "$_daemon_pid" 2>/dev/null || true
						wait "$_daemon_pid" 2>/dev/null || true
					fi
				fi
			fi
			rm -f "$_cfg"
		elif [ "$ENGINE_HAS_XRAY" -eq 1 ]; then
			if _ob=$(decode_link_xray_outbound "$_plink" "$ENGINE_ACTIVE_MARK" 2>/dev/null); then
				_port=$(find_free_loopback_port)
				jq -cn --argjson ob "$_ob" --argjson port "$_port" \
					'{log:{loglevel:"error"},inbounds:[{listen:"127.0.0.1",port:$port,protocol:"socks",settings:{udp:true}}],outbounds:[$ob]}' >"$_cfg"
				xray run -c "$_cfg" >/dev/null 2>&1 &
				_daemon_pid=$!
				sleep 1
				_upids=""
				while IFS='|' read -r _lbl _url; do
					_lbl=$(trim "$_lbl")
					_url=$(trim "$_url")
					[ -n "$_lbl" ] && [ -n "$_url" ] || continue
					_idx=$((_idx + 1))
					(
						_r=$(_curl_socks_check "$_port" "$_url" "$_timeout")
						printf '%s' "$_r" | jq -c --arg label "$_lbl" --arg url "$_url" '. + {label:$label,url:$url}' > "$_items_dir/${_idx}.json"
					) &
					_upids="$_upids $!"
				done < "$_svc_list"
				for _up in $_upids; do
					wait "$_up" 2>/dev/null || true
				done
				kill "$_daemon_pid" 2>/dev/null || true
				wait "$_daemon_pid" 2>/dev/null || true
			fi
			rm -f "$_cfg"
		fi

		_i=1
		while [ "$_i" -le "$_idx" ]; do
			[ -f "$_items_dir/${_i}.json" ] && cat "$_items_dir/${_i}.json" >> "$_items_file"
			_i=$((_i + 1))
		done
		rm -rf "$_items_dir"

		if [ ! -s "$_items_file" ]; then
			while IFS='|' read -r _lbl _url; do
				_lbl=$(trim "$_lbl")
				_url=$(trim "$_url")
				[ -n "$_lbl" ] && [ -n "$_url" ] || continue
				jq -cn --arg label "$_lbl" --arg url "$_url" '{label:$label,url:$url,ok:false,ms:0}' >> "$_items_file"
			done < "$_svc_list"
		fi

		jq -cs --arg server "$_srv" --arg host "$_host" --arg transport "$_ptype" '
			. as $items |
			([ $items[] | select(.ok == false) | .label ]) as $failed |
			(if ($items | length) == 0 then
				{v:"Нет данных", l:"muted"}
			 elif ($failed | length) == 0 then
				{v:"Работает", l:"ok"}
			 elif ($failed | length) == ($items | length) then
				{v:"Недоступен", l:"bad"}
			 else
				{v:("Нет: " + ($failed | join(", "))), l:"warn"}
			 end) as $vl |
			{
				server:$server, host:$host, transport:$transport,
				items:$items,
				verdict:$vl.v, level:$vl.l
			}
		' "$_items_file" >> "$_rows"
		rm -f "$_items_file"
	done < "$_servers"

	rm -f "$_norm" "$_servers" "$_svc_list"
	_epoch=$(date +%s)
	_iso=$(date -u +%Y-%m-%dT%H:%M:%SZ)
	if [ -s "$_rows" ]; then
		_new_json=$(jq -cs --argjson ep "$_epoch" --arg iso "$_iso" '{checked_at:$ep, checked_iso:$iso, results:.}' "$_rows")
	else
		_new_json=$(jq -cn --argjson ep "$_epoch" --arg iso "$_iso" '{checked_at:$ep, checked_iso:$iso, results:[]}')
	fi
	rm -f "$_rows"

	if [ -z "$_target_srv" ]; then
		printf '%s\n' "$_new_json" > "$RAM_DIR/services_last.json"
	elif [ -s "$RAM_DIR/services_last.json" ]; then
		_one=$(printf '%s' "$_new_json" | jq -c '.results[0] // empty')
		if [ -n "$_one" ]; then
			jq -c --argjson ep "$_epoch" --arg iso "$_iso" --arg srv "$_target_srv" --argjson item "$_one" '
				.checked_at = $ep | .checked_iso = $iso |
				if ((.results // []) | any(.server == $srv)) then
					.results = (.results | map(if .server == $srv then $item else . end))
				else
					.results = ((.results // []) + [$item])
				end
			' "$RAM_DIR/services_last.json" > "$RAM_DIR/services_last.tmp" 2>/dev/null && \
				mv "$RAM_DIR/services_last.tmp" "$RAM_DIR/services_last.json"
		fi
	else
		printf '%s\n' "$_new_json" > "$RAM_DIR/services_last.json"
	fi
	printf '%s\n' "$_new_json"
}

_sub_curl_request() {
	_req_url="$1"
	_req_ua="$2"
	_req_hwid="$3"
	_req_raw="$4"
	_req_hdr="$5"
	_req_err="$6"
	rm -f "$_req_raw" "$_req_hdr" "$_req_err"
	if [ "$_req_hwid" -eq 1 ]; then
		curl -fsSL --max-time 18 -D "$_req_hdr" \
			-A "$_req_ua" \
			-H "Accept: */*" \
			-H "x-hwid: $_SUB_HWID" \
			-H "x-device-os: Linux" \
			-H "x-ver-os: $_SUB_OSVER" \
			-H "x-device-model: $_SUB_MODEL" \
			"$_req_url" >"$_req_raw" 2>"$_req_err"
	else
		curl -fsSL --max-time 18 -D "$_req_hdr" \
			-A "$_req_ua" \
			-H "Accept: */*" \
			"$_req_url" >"$_req_raw" 2>"$_req_err"
	fi
}

_sub_decode_and_split() {
	_in_raw="$1"
	_in_dec="$2"
	_in_tmp="$3"
	rm -f "$_in_dec" "$_in_tmp"
	if jq -e . "$_in_raw" >/dev/null 2>&1; then
		extract_links_from_sub_json < "$_in_raw" > "$_in_dec"
	elif grep -qE '^(vless|hy2|hysteria2|trojan|ss)://' "$_in_raw" 2>/dev/null; then
		cp "$_in_raw" "$_in_dec"
	else
		_b64=$(tr -d ' \t\r\n' < "$_in_raw")
		if b64decode "$_b64" >"$_in_tmp" 2>/dev/null; then
			if jq -e . "$_in_tmp" >/dev/null 2>&1; then
				extract_links_from_sub_json < "$_in_tmp" > "$_in_dec"
			else
				mv "$_in_tmp" "$_in_dec"
			fi
		else
			cp "$_in_raw" "$_in_dec"
		fi
	fi
	rm -f "$_in_tmp"
	_all_items=$(parse_links_preview_json < "$_in_dec")
	printf '%s' "$_all_items" | jq -c '
		def is_dummy:
			(.host == "0.0.0.0" or .host == "127.0.0.1" or .host == "localhost" or
			 .host == "::" or .host == "::1" or .host == "[::]" or .host == "[::1]" or
			 .port == "0" or .port == "1");
		{
			items: [ .[] | select(is_dummy | not) ],
			notes: ([ .[] | select(is_dummy) | (.remark // .name // "") | select(length > 0) ] | unique)
		}
	'
}

fetch_subscription_json() {
	_url="$1"
	_profile="${2:-auto}"
	if [ -z "$_url" ]; then
		printf '{"ok":false,"error":"empty url","items":[],"notes":[]}\n'
		return 0
	fi
	init_storage
	detect_engine
	_SUB_HWID=$(get_router_hwid)
	_SUB_MODEL=$(get_router_model)
	_SUB_OSVER=$(get_openwrt_ver)

	_raw="$RAM_DIR/sub.$$.raw"
	_hdr="$RAM_DIR/sub.$$.hdr"
	_dec="$RAM_DIR/sub.$$.dec"
	_tmp="$RAM_DIR/sub.$$.tmp"
	_errf="$RAM_DIR/sub.$$.err"
	rm -f "$_raw" "$_hdr" "$_dec" "$_tmp" "$_errf"

	_ua="v2rayTun/3.12.25"
	_use_hwid=1
	case "$_profile" in
		happ) _ua="Happ/2.4.0"; _use_hwid=1 ;;
		v2rayng) _ua="v2rayNG/1.9.39"; _use_hwid=1 ;;
		singbox) _ua="sing-box 1.13.0"; _use_hwid=1 ;;
		plain) _ua="v2rayN/7.10.5"; _use_hwid=0 ;;
		*) _ua="v2rayTun/3.12.25"; _use_hwid=1 ;;
	esac

	if ! _sub_curl_request "$_url" "$_ua" "$_use_hwid" "$_raw" "$_hdr" "$_errf"; then
		_err=$(head -n 1 "$_errf" 2>/dev/null || echo "download failed")
		rm -f "$_raw" "$_hdr" "$_dec" "$_tmp" "$_errf"
		jq -cn --arg err "$_err" '{ok:false,error:$err,items:[],notes:[]}'
		return 0
	fi

	if grep -qi '^x-hwid-max-devices-reached:[[:space:]]*true' "$_hdr" 2>/dev/null; then
		rm -f "$_raw" "$_hdr" "$_dec" "$_tmp" "$_errf"
		jq -cn --arg hwid "$_SUB_HWID" \
			'{ok:false,error:"Remnawave: достигнут лимит устройств (HWID) по этой подписке. Освободите слот или увеличьте лимит в панели.",items:[],notes:[],hwid:$hwid}'
		return 0
	fi

	_parsed=$(_sub_decode_and_split "$_raw" "$_dec" "$_tmp")
	_cnt=$(printf '%s' "$_parsed" | jq '.items | length')

	# Auto fallback to Happ/2.4.0 + HWID if panel SRR rejected v2rayTun or returned 0 real nodes
	if [ "$_profile" = "auto" ] && [ "$_cnt" -eq 0 ]; then
		if _sub_curl_request "$_url" "Happ/2.4.0" 1 "$_raw" "$_hdr" "$_errf"; then
			if grep -qi '^x-hwid-max-devices-reached:[[:space:]]*true' "$_hdr" 2>/dev/null; then
				rm -f "$_raw" "$_hdr" "$_dec" "$_tmp" "$_errf"
				jq -cn --arg hwid "$_SUB_HWID" \
					'{ok:false,error:"Remnawave: достигнут лимит устройств (HWID) по этой подписке. Освободите слот или увеличьте лимит в панели.",items:[],notes:[],hwid:$hwid}'
				return 0
			fi
			_parsed=$(_sub_decode_and_split "$_raw" "$_dec" "$_tmp")
			_cnt=$(printf '%s' "$_parsed" | jq '.items | length')
		fi
	fi

	_hwid_rej=0
	grep -qi '^x-hwid-not-supported:[[:space:]]*true' "$_hdr" 2>/dev/null && _hwid_rej=1
	rm -f "$_raw" "$_hdr" "$_dec" "$_tmp" "$_errf"

	if [ "$_cnt" -eq 0 ]; then
		printf '%s' "$_parsed" | jq -c --argjson rej "$_hwid_rej" --arg hwid "$_SUB_HWID" '
			(.notes // []) as $notes |
			(if $rej == 1 then
				"Панель Remnawave отклонила клиент/HWID (проверьте Response Rules или выберите профиль Happ / Sing-box)."
			 elif ($notes | length) > 0 then
				"В подписке нет активных серверов (" + ($notes | join("; ")) + ")"
			 else
				"В ответе подписки не найдено поддерживаемых нод (VLESS, HY2, Trojan, SS)."
			 end) as $err |
			{ok:false, error:$err, items:[], notes:$notes, hwid:$hwid}
		'
		return 0
	fi

	printf '%s' "$_parsed" | jq -c --arg hwid "$_SUB_HWID" '{ok:true, error:null, items:.items, notes:.notes, hwid:$hwid}'
}

run_daemon() {
	_DAEMON_STOP=0
	_sleep_pid=""
	trap '_DAEMON_STOP=1; cleanup_tmp_awg; [ -n "$_sleep_pid" ] && kill "$_sleep_pid" 2>/dev/null || true' TERM INT
	init_storage
	printf '%s\n' "$$" > "$RAM_DIR/daemon.pid"
	_last_flush=$(date +%s)
	log_info "DoZor daemon started (interval=${INTERVAL_SEC}s, jitter=±${JITTER_PCT}%, payload=${PAYLOAD_MIN_KB}-${PAYLOAD_MAX_KB}KB, storage=${STORAGE_MODE})"

	while [ "$_DAEMON_STOP" -eq 0 ]; do
		load_settings
		run_once 1 || log_err "Error during probe cycle"
		_now=$(date +%s)
		if [ $((_now - _last_flush)) -ge "$FLUSH_INTERVAL_SEC" ]; then
			flush_to_flash || log_err "Error flushing to flash"
			_last_flush="$_now"
		fi
		[ "$_DAEMON_STOP" -eq 1 ] && break
		_wait_sec=$(compute_jittered_interval)
		sleep_interruptible "$_wait_sec"
	done

	flush_to_flash || true
	rm -f "$RAM_DIR/daemon.pid"
	log_info "DoZor daemon stopped"
}
