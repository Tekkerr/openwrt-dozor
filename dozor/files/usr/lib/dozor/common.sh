#!/bin/sh
# Common utilities, safe settings loader, RAM/flash storage, jitter, and locking.

DOZOR_VERSION="0.1.1"
_DAEMON_STOP=0

log_info() {
	logger -t dozor -p daemon.info "$*" 2>/dev/null || true
}

log_err() {
	logger -t dozor -p daemon.err "$*" 2>/dev/null || true
	printf 'ERR: %s\n' "$*" >&2
}

trim() {
	printf '%s' "$1" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'
}

now_ms() {
	if [ -r /proc/uptime ]; then
		awk '{printf "%.0f\n", $1 * 1000}' /proc/uptime
	else
		printf '%s000\n' "$(date +%s)"
	fi
}

rand_u16() {
	if [ -r /dev/urandom ] && command -v od >/dev/null 2>&1; then
		od -An -tu2 -N2 /dev/urandom 2>/dev/null | tr -d ' \t\r\n'
	else
		awk -v s="$(date +%s)$$" 'BEGIN{srand(s); printf "%d\n", int(rand()*65535)}'
	fi
}

rand_between() {
	_min="$1"
	_max="$2"
	if [ "$_max" -le "$_min" ] 2>/dev/null; then
		printf '%s\n' "$_min"
		return 0
	fi
	_r=$(rand_u16)
	[ -n "$_r" ] || _r=12345
	_span=$((_max - _min + 1))
	printf '%s\n' $((_min + (_r % _span)))
}

is_uint() {
	case "$1" in
		''|*[!0-9]*) return 1 ;;
		*) return 0 ;;
	esac
}

set_default_settings() {
	INTERVAL_SEC=720
	JITTER_PCT=30
	PAYLOAD_MIN_KB=40
	PAYLOAD_MAX_KB=95
	MIN_BYTES=32768
	PAYLOAD_URL_TEMPLATE="https://speed.cloudflare.com/__down?bytes={BYTES}"
	INTER_TRANSPORT_DELAY_MIN=1
	INTER_TRANSPORT_DELAY_MAX=3
	SPEEDTEST_BYTES=1048576
	SERVICE_TARGETS="YouTube|https://www.youtube.com/generate_204,Instagram|https://i.instagram.com/robots.txt,Telegram|https://api.telegram.org"
	TRANSPORT_CHECK_ENABLED=1
	PING_ENABLED=1
	PING_COUNT=3
	HTTPS_ENABLED=1
	HTTPS_TIMEOUT_SEC=8
	SSH_ENABLED=0
	SSH_TIMEOUT_SEC=5
	TRANSPORT_TIMEOUT_SEC=18
	STORAGE_MODE="hybrid"
	FLUSH_INTERVAL_SEC=21600
	RETENTION_DAYS=30
	PODKOP_BYPASS_MODE="auto"
	PODKOP_BYPASS_MARK=2097152
	ENGINE_MODE="auto"
	GITHUB_REPO="Tekkerr/openwrt-dozor"
	RAM_DIR="/tmp/dozor"
	FLASH_DIR="/etc/dozor/data"
	TARGETS_FILE="/etc/dozor/targets.conf"
}

load_settings() {
	set_default_settings
	_sf="${DOZOR_SETTINGS_FILE:-${SETTINGS_FILE:-/etc/dozor/settings.conf}}"
	[ -f "$_sf" ] || return 0
	while IFS= read -r _line || [ -n "$_line" ]; do
		_line=$(printf '%s' "$_line" | tr -d '\r')
		case "$_line" in
			''|'#'*) continue ;;
		esac
		case "$_line" in
			*=*)
				_key=$(trim "${_line%%=*}")
				_val=$(trim "${_line#*=}")
				case "$_val" in
					\"*\") _val="${_val#\"}"; _val="${_val%\"}" ;;
					\'*\') _val="${_val#\'}"; _val="${_val%\'}" ;;
				esac
				case "$_key" in
					INTERVAL_SEC) is_uint "$_val" && [ "$_val" -ge 30 ] && INTERVAL_SEC="$_val" ;;
					JITTER_PCT) is_uint "$_val" && [ "$_val" -le 50 ] && JITTER_PCT="$_val" ;;
					PAYLOAD_MIN_KB) is_uint "$_val" && [ "$_val" -ge 16 ] && PAYLOAD_MIN_KB="$_val" ;;
					PAYLOAD_MAX_KB) is_uint "$_val" && [ "$_val" -ge 16 ] && PAYLOAD_MAX_KB="$_val" ;;
					MIN_BYTES) is_uint "$_val" && MIN_BYTES="$_val" ;;
					PAYLOAD_URL_TEMPLATE) [ -n "$_val" ] && PAYLOAD_URL_TEMPLATE="$_val" ;;
					INTER_TRANSPORT_DELAY_MIN) is_uint "$_val" && INTER_TRANSPORT_DELAY_MIN="$_val" ;;
					INTER_TRANSPORT_DELAY_MAX) is_uint "$_val" && INTER_TRANSPORT_DELAY_MAX="$_val" ;;
					SPEEDTEST_BYTES) is_uint "$_val" && [ "$_val" -ge 65536 ] && SPEEDTEST_BYTES="$_val" ;;
					SERVICE_TARGETS) [ -n "$_val" ] && SERVICE_TARGETS="$_val" ;;
					TRANSPORT_CHECK_ENABLED) case "$_val" in 0|1) TRANSPORT_CHECK_ENABLED="$_val" ;; esac ;;
					PING_ENABLED) case "$_val" in 0|1) PING_ENABLED="$_val" ;; esac ;;
					PING_COUNT) is_uint "$_val" && [ "$_val" -ge 1 ] && [ "$_val" -le 10 ] && PING_COUNT="$_val" ;;
					HTTPS_ENABLED) case "$_val" in 0|1) HTTPS_ENABLED="$_val" ;; esac ;;
					HTTPS_TIMEOUT_SEC) is_uint "$_val" && [ "$_val" -ge 1 ] && HTTPS_TIMEOUT_SEC="$_val" ;;
					SSH_ENABLED) case "$_val" in 0|1) SSH_ENABLED="$_val" ;; esac ;;
					SSH_TIMEOUT_SEC) is_uint "$_val" && [ "$_val" -ge 1 ] && SSH_TIMEOUT_SEC="$_val" ;;
					TRANSPORT_TIMEOUT_SEC) is_uint "$_val" && [ "$_val" -ge 3 ] && TRANSPORT_TIMEOUT_SEC="$_val" ;;
					STORAGE_MODE) case "$_val" in hybrid|ram_only) STORAGE_MODE="$_val" ;; esac ;;
					FLUSH_INTERVAL_SEC) is_uint "$_val" && [ "$_val" -ge 60 ] && FLUSH_INTERVAL_SEC="$_val" ;;
					RETENTION_DAYS) is_uint "$_val" && [ "$_val" -ge 1 ] && [ "$_val" -le 90 ] && RETENTION_DAYS="$_val" ;;
					PODKOP_BYPASS_MODE) case "$_val" in auto|off|custom) PODKOP_BYPASS_MODE="$_val" ;; esac ;;
					PODKOP_BYPASS_MARK) is_uint "$_val" && PODKOP_BYPASS_MARK="$_val" ;;
					ENGINE_MODE) case "$_val" in auto|sing-box|xray|none) ENGINE_MODE="$_val" ;; esac ;;
					GITHUB_REPO) [ -n "$_val" ] && GITHUB_REPO="$_val" ;;
					RAM_DIR) [ -n "$_val" ] && RAM_DIR="$_val" ;;
					FLASH_DIR) [ -n "$_val" ] && FLASH_DIR="$_val" ;;
					TARGETS_FILE) [ -n "$_val" ] && TARGETS_FILE="$_val" ;;
				esac
				;;
		esac
	done < "$_sf"
	if [ "$PAYLOAD_MAX_KB" -lt "$PAYLOAD_MIN_KB" ]; then
		PAYLOAD_MAX_KB="$PAYLOAD_MIN_KB"
	fi
	if [ "$INTER_TRANSPORT_DELAY_MAX" -lt "$INTER_TRANSPORT_DELAY_MIN" ]; then
		INTER_TRANSPORT_DELAY_MAX="$INTER_TRANSPORT_DELAY_MIN"
	fi
}

build_payload_url() {
	_bytes="$1"
	printf '%s' "$PAYLOAD_URL_TEMPLATE" | sed "s|{BYTES}|${_bytes}|g"
}

init_storage() {
	mkdir -p "$RAM_DIR"
	if [ "$STORAGE_MODE" = "hybrid" ]; then
		mkdir -p "$FLASH_DIR"
		if [ ! -f "$RAM_DIR/results.jsonl" ]; then
			if [ -f "$FLASH_DIR/results.jsonl.gz" ]; then
				zcat "$FLASH_DIR/results.jsonl.gz" > "$RAM_DIR/results.jsonl" 2>/dev/null || : > "$RAM_DIR/results.jsonl"
			elif [ -f "$FLASH_DIR/results.jsonl" ]; then
				cp "$FLASH_DIR/results.jsonl" "$RAM_DIR/results.jsonl"
			fi
		fi
	fi
	[ -f "$RAM_DIR/results.jsonl" ] || : > "$RAM_DIR/results.jsonl"
}

prune_ram_results() {
	init_storage
	_cutoff=$(($(date +%s) - RETENTION_DAYS * 86400))
	if [ -s "$RAM_DIR/results.jsonl" ]; then
		jq -c --argjson cutoff "$_cutoff" 'select((.ts_epoch // 0) >= $cutoff)' \
			"$RAM_DIR/results.jsonl" > "$RAM_DIR/results.pruned.tmp" 2>/dev/null || cp "$RAM_DIR/results.jsonl" "$RAM_DIR/results.pruned.tmp"
		mv "$RAM_DIR/results.pruned.tmp" "$RAM_DIR/results.jsonl"
	fi
}

flush_to_flash() {
	prune_ram_results
	if [ "$STORAGE_MODE" = "ram_only" ]; then
		return 0
	fi
	if df -k /overlay >/dev/null 2>&1; then
		_free_kb=$(df -k /overlay | awk 'NR==2 {print $4}')
		if [ -n "$_free_kb" ] && [ "$_free_kb" -lt 2048 ] 2>/dev/null; then
			log_err "Skipping flash flush: /overlay free space (${_free_kb} KB) < 2048 KB"
			return 0
		fi
	fi
	mkdir -p "$FLASH_DIR"
	if [ -s "$RAM_DIR/results.jsonl" ]; then
		gzip -c "$RAM_DIR/results.jsonl" > "$FLASH_DIR/results.jsonl.gz.tmp"
		sync 2>/dev/null || true
		mv "$FLASH_DIR/results.jsonl.gz.tmp" "$FLASH_DIR/results.jsonl.gz"
	else
		rm -f "$FLASH_DIR/results.jsonl.gz"
	fi
	rm -f "$FLASH_DIR/results.jsonl" "$FLASH_DIR/results.jsonl.tmp"
	date +%s > "$RAM_DIR/last_flush_epoch"
}

clear_history_data() {
	init_storage
	: > "$RAM_DIR/results.jsonl"
	rm -f "$RAM_DIR/results.pruned.tmp"
	rm -f "$FLASH_DIR/results.jsonl" "$FLASH_DIR/results.jsonl.tmp" \
		"$FLASH_DIR/results.jsonl.gz" "$FLASH_DIR/results.jsonl.gz.tmp"
}

compute_jittered_interval() {
	_base="$INTERVAL_SEC"
	_pct="$JITTER_PCT"
	if [ "$_pct" -eq 0 ] 2>/dev/null; then
		printf '%s\n' "$_base"
		return 0
	fi
	_delta=$((_base * _pct / 100))
	_min=$((_base - _delta))
	_max=$((_base + _delta))
	[ "$_min" -lt 15 ] && _min=15
	rand_between "$_min" "$_max"
}

acquire_lock() {
	_lock="$RAM_DIR/run.lock"
	if mkdir "$_lock" 2>/dev/null; then
		printf '%s\n' "$$" > "$_lock/pid"
		return 0
	fi
	if [ -f "$_lock/pid" ]; then
		_old=$(cat "$_lock/pid" 2>/dev/null || true)
		if [ -n "$_old" ] && kill -0 "$_old" 2>/dev/null; then
			return 1
		fi
	fi
	rm -rf "$_lock"
	mkdir "$_lock" 2>/dev/null || return 1
	printf '%s\n' "$$" > "$_lock/pid"
	return 0
}

release_lock() {
	rm -rf "$RAM_DIR/run.lock"
	rm -f "$RAM_DIR/run.state"
}

is_probe_running() {
	_lock="$RAM_DIR/run.lock"
	if [ -f "$_lock/pid" ]; then
		_p=$(cat "$_lock/pid" 2>/dev/null || true)
		if [ -n "$_p" ] && kill -0 "$_p" 2>/dev/null; then
			return 0
		fi
	fi
	return 1
}

set_run_state() {
	_srv="$1"
	_step="$2"
	_idx="$3"
	_total="$4"
	if jq -cn --arg srv "$_srv" --arg step "$_step" \
		--argjson idx "${_idx:-0}" --argjson total "${_total:-0}" \
		--argjson ts "$(date +%s)" \
		'{server:$srv,step:$step,index:$idx,total:$total,updated:$ts}' > "$RAM_DIR/run.state.tmp" 2>/dev/null; then
		mv "$RAM_DIR/run.state.tmp" "$RAM_DIR/run.state" 2>/dev/null || true
	fi
}

daemon_pid() {
	if [ -f "$RAM_DIR/daemon.pid" ]; then
		_p=$(cat "$RAM_DIR/daemon.pid" 2>/dev/null || true)
		if [ -n "$_p" ] && kill -0 "$_p" 2>/dev/null; then
			printf '%s' "$_p"
			return 0
		fi
	fi
	return 1
}

sleep_interruptible() {
	_secs="$1"
	[ "$_secs" -gt 0 ] 2>/dev/null || return 0
	sleep "$_secs" &
	_sleep_pid=$!
	wait "$_sleep_pid" 2>/dev/null || true
	_sleep_pid=""
}

get_router_hwid() {
	_seed=""
	for _mf in /sys/class/net/br-lan/address /sys/class/net/eth0/address /sys/class/net/*/address; do
		[ -r "$_mf" ] || continue
		_m=$(tr -d ' \t\r\n' < "$_mf" 2>/dev/null || true)
		if [ -n "$_m" ] && [ "$_m" != "00:00:00:00:00:00" ]; then
			_seed="$_m"
			break
		fi
	done
	if [ -r /etc/machine-id ]; then
		_seed="${_seed}|$(tr -d ' \t\r\n' < /etc/machine-id 2>/dev/null || true)"
	fi
	if [ -r /proc/sys/kernel/hostname ]; then
		_seed="${_seed}|$(tr -d ' \t\r\n' < /proc/sys/kernel/hostname 2>/dev/null || true)"
	fi
	[ -n "$_seed" ] || _seed="dozor-openwrt-default"
	if command -v sha256sum >/dev/null 2>&1; then
		_hex=$(printf '%s' "$_seed" | sha256sum | awk '{print substr($1, 1, 18)}')
	else
		_hex=$(printf '%s' "$_seed" | cksum | awk '{printf "%010u%08u", $1, $2}' | cut -c1-18)
	fi
	printf 'dozor-%s' "$_hex"
}

get_router_model() {
	_mod=""
	if [ -r /tmp/sysinfo/model ]; then
		_mod=$(tr -cd 'A-Za-z0-9 ._-' < /tmp/sysinfo/model 2>/dev/null | cut -c1-48 || true)
		_mod=$(trim "$_mod")
	fi
	printf '%s' "${_mod:-OpenWrt Router}"
}

get_openwrt_ver() {
	_ver=""
	if [ -r /etc/openwrt_release ]; then
		_ver=$(awk -F'=' '/^DISTRIB_RELEASE=/ { gsub(/['\''"]/, "", $2); print "OpenWrt " $2; exit }' /etc/openwrt_release 2>/dev/null | tr -cd 'A-Za-z0-9 ._-' | cut -c1-32 || true)
		_ver=$(trim "$_ver")
	fi
	printf '%s' "${_ver:-OpenWrt}"
}
