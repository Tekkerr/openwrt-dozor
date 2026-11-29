#!/bin/sh
# Reporting, JSON summary (verdicts, heatbar, timeseries), status, and cached GitHub release checks.

# shellcheck disable=SC2016
_SUMMARY_JQ_PROG='
def tpct($k):
	([ .[] | select(.[$k] != null) ]) as $sub |
	if ($sub | length) == 0 then null
	else ((([ $sub[] | select(.[$k] == true) ] | length) / ($sub | length) * 1000) | round / 10)
	end;
def tavg($k_ok; $k_ms):
	([ .[] | select(.[$k_ok] == true and .[$k_ms] != null) | .[$k_ms] ]) as $arr |
	if ($arr | length) == 0 then null
	else ((($arr | add) / ($arr | length) * 10) | round / 10)
	end;
def tstalls($k_ok; $k_b):
	([ .[] | select(.[$k_ok] == false and .[$k_b] != null and .[$k_b] > 0 and .[$k_b] <= 24576) ]) | length;
def slot_status:
	. as $row |
	[ .reality_ok, .xhttp_ok, .vless_ok, .hy2_ok, .trojan_ok, .ss_ok, .awg_ok, .wg_ok ] | map(select(. != null)) as $tr |
	if ($tr | length) > 0 then
		if ($tr | all(. == true)) then 2
		elif ($tr | any(. == true)) then 1
		else 0 end
	else
		if $row.ping_ok == true then 2
		elif $row.ping_ok == false then 0
		else -1 end
	end;
def bucket_rows($rows; $max_b):
	($rows | length) as $len |
	if $len == 0 then []
	elif $len <= $max_b then ($rows | map([.]))
	else
		((($len + $max_b - 1) / $max_b) | floor) as $step |
		[ range(0; $len; $step) as $i | $rows[$i : ($i + $step)] ]
	end;
def make_heatbar($rows):
	bucket_rows($rows; 36) | map(
		. as $b |
		($b | map(slot_status)) as $st |
		{
			ts: $b[-1].ts,
			ts_start: $b[0].ts,
			n: ($b | length),
			s: (if ($st | all(. == 2)) then 2
				elif ($st | all(. == 0)) then 0
				elif ($st | any(. >= 0)) then 1
				else -1 end)
		}
	);
def b_ok($b; $k):
	([ $b[] | .[$k] | select(. != null) ]) as $v |
	if ($v | length) == 0 then null
	elif ($v | any(. == false)) then false
	else true end;
def b_ms($b; $k_ok; $k_ms):
	([ $b[] | select(.[$k_ok] == true and .[$k_ms] != null) | .[$k_ms] ]) as $v |
	if ($v | length) == 0 then null
	else ((($v | add) / ($v | length) * 10) | round / 10) end;

[ .[] | select((.ts_epoch // 0) >= $cutoff) ] as $all |
(if ($all | length) == 0 then [] else
	[ $all[] | .name ] as $names |
	[ (reduce $names[] as $nm ([]; if index($nm) then . else . + [$nm] end))[] as $srv |
		[ $all[] | select(.name == $srv) ] as $srows |
		($srows | length) as $n |
		($srows[-1].host) as $host |
		($srows | tpct("ping_ok")) as $pp |
		($srows | tavg("ping_ok"; "ping_ms")) as $avgrtt |
		($srows | tpct("ssh_ok")) as $sp |
		($srows | tpct("https_ok")) as $hp |
		($srows | tpct("reality_ok")) as $rp |
		($srows | tavg("reality_ok"; "reality_ms")) as $rms |
		($srows | tstalls("reality_ok"; "reality_bytes")) as $rstall |
		($srows | tpct("xhttp_ok")) as $xp |
		($srows | tavg("xhttp_ok"; "xhttp_ms")) as $xms |
		($srows | tstalls("xhttp_ok"; "xhttp_bytes")) as $xstall |
		($srows | tpct("vless_ok")) as $vp |
		($srows | tavg("vless_ok"; "vless_ms")) as $vms |
		($srows | tpct("hy2_ok")) as $yp |
		($srows | tavg("hy2_ok"; "hy2_ms")) as $yms |
		($srows | tpct("trojan_ok")) as $tp |
		($srows | tavg("trojan_ok"; "trojan_ms")) as $tms |
		($srows | tpct("ss_ok")) as $ssp |
		($srows | tavg("ss_ok"; "ss_ms")) as $ssms |
		($srows | tpct("awg_ok")) as $ap |
		($srows | tavg("awg_ok"; "awg_ms")) as $ams |
		($srows | tpct("wg_ok")) as $wp |
		($srows | tavg("wg_ok"; "wg_ms")) as $wms |
		([ $rp, $xp, $vp, $yp, $tp, $ssp, $ap, $wp ] | map(select(. != null))) as $act |
		(if ($act | length) == 0 then
			(if $pp == null then {v:"Нет данных", l:"muted"}
			 elif $pp >= 99 and ($hp == null or $hp >= 99) then {v:"Стабилен", l:"ok"}
			 elif $pp >= 95 then {v:"Просадки", l:"warn"}
			 else {v:"Нестабилен", l:"bad"} end)
		 elif $n < 5 and ($act | min) >= 95 then
			{v:("Сбор (" + ($n | tostring) + "/5)"), l:"muted"}
		 elif ($rp != null and $xp != null and $rp < 95 and $xp >= 98) then
			{v:"Режется Reality", l:"warn"}
		 elif ($rp != null and $xp != null and $xp < 95 and $rp >= 98) then
			{v:"Режется XHTTP", l:"warn"}
		 elif (($rstall + $xstall) >= 2) and (($act | min) < 98) then
			{v:"Блок 16 КБ", l:"bad"}
		 elif (($act | min) >= 99) then
			{v:"Стабилен", l:"ok"}
		 elif (($act | max) >= 98 and ($act | min) < 95) then
			{v:"Частичный сбой", l:"warn"}
		 elif (($act | max) >= 95) then
			{v:"Просадки", l:"warn"}
		 else
			{v:"Нестабилен", l:"bad"}
		 end) as $vl |
		{
			name: $srv,
			host: $host,
			count: $n,
			ping_pct: $pp, avg_rtt: $avgrtt,
			ssh_pct: $sp, https_pct: $hp,
			reality_pct: $rp, reality_ms: $rms,
			xhttp_pct: $xp, xhttp_ms: $xms,
			vless_pct: $vp, vless_ms: $vms,
			hy2_pct: $yp, hy2_ms: $yms,
			trojan_pct: $tp, trojan_ms: $tms,
			ss_pct: $ssp, ss_ms: $ssms,
			awg_pct: $ap, awg_ms: $ams,
			wg_pct: $wp, wg_ms: $wms,
			stalls_16k: ($rstall + $xstall),
			heatbar: make_heatbar($srows),
			verdict: $vl.v,
			level: $vl.l
		}
	]
end) as $summary |
[ $all[] | . as $r |
	(if $r.ping_ok == false then {ts:$r.ts, name:$r.name, check:"ping", err:("loss " + ($r.ping_loss_pct | tostring) + "%"), stall:false} else empty end),
	(if $r.ssh_ok == false then {ts:$r.ts, name:$r.name, check:"ssh", err:"SSH:22 timeout", stall:false} else empty end),
	(if $r.https_ok == false then {ts:$r.ts, name:$r.name, check:"https", err:"HTTPS failed", stall:false} else empty end),
	(if $r.reality_ok == false then {ts:$r.ts, name:$r.name, check:"reality", err:($r.reality_err // "failed"), stall:(($r.reality_bytes // 0) > 0 and ($r.reality_bytes // 0) <= 24576)} else empty end),
	(if $r.xhttp_ok == false then {ts:$r.ts, name:$r.name, check:"xhttp", err:($r.xhttp_err // "failed"), stall:(($r.xhttp_bytes // 0) > 0 and ($r.xhttp_bytes // 0) <= 24576)} else empty end),
	(if $r.vless_ok == false then {ts:$r.ts, name:$r.name, check:"vless", err:($r.vless_err // "failed"), stall:(($r.vless_bytes // 0) > 0 and ($r.vless_bytes // 0) <= 24576)} else empty end),
	(if $r.hy2_ok == false then {ts:$r.ts, name:$r.name, check:"hy2", err:($r.hy2_err // "failed"), stall:false} else empty end),
	(if $r.trojan_ok == false then {ts:$r.ts, name:$r.name, check:"trojan", err:($r.trojan_err // "failed"), stall:(($r.trojan_bytes // 0) > 0 and ($r.trojan_bytes // 0) <= 24576)} else empty end),
	(if $r.ss_ok == false then {ts:$r.ts, name:$r.name, check:"ss", err:($r.ss_err // "failed"), stall:(($r.ss_bytes // 0) > 0 and ($r.ss_bytes // 0) <= 24576)} else empty end),
	(if $r.awg_ok == false then {ts:$r.ts, name:$r.name, check:"awg", err:($r.awg_err // "failed"), stall:false} else empty end),
	(if $r.wg_ok == false then {ts:$r.ts, name:$r.name, check:"wg", err:($r.wg_err // "failed"), stall:false} else empty end)
] | reverse | .[0:30] as $failures |
[ ([ $all[] | .name ] | reduce .[] as $nm ([]; if index($nm) then . else . + [$nm] end))[] as $srv |
  [ $all[] | select(.name == $srv) ] as $srows |
  bucket_rows($srows; 96)[] as $b |
  {
    ts: $b[-1].ts,
    ts_epoch: $b[-1].ts_epoch,
    name: $srv,
    host: $b[-1].host,
    ping_ok: b_ok($b; "ping_ok"), ping_ms: b_ms($b; "ping_ok"; "ping_ms"),
    ssh_ok: b_ok($b; "ssh_ok"),
    https_ok: b_ok($b; "https_ok"),
    reality_ok: b_ok($b; "reality_ok"), reality_ms: b_ms($b; "reality_ok"; "reality_ms"),
    xhttp_ok: b_ok($b; "xhttp_ok"), xhttp_ms: b_ms($b; "xhttp_ok"; "xhttp_ms"),
    vless_ok: b_ok($b; "vless_ok"), vless_ms: b_ms($b; "vless_ok"; "vless_ms"),
    hy2_ok: b_ok($b; "hy2_ok"), hy2_ms: b_ms($b; "hy2_ok"; "hy2_ms"),
    trojan_ok: b_ok($b; "trojan_ok"), trojan_ms: b_ms($b; "trojan_ok"; "trojan_ms"),
    ss_ok: b_ok($b; "ss_ok"), ss_ms: b_ms($b; "ss_ok"; "ss_ms"),
    awg_ok: b_ok($b; "awg_ok"), awg_ms: b_ms($b; "awg_ok"; "awg_ms"),
    wg_ok: b_ok($b; "wg_ok"), wg_ms: b_ms($b; "wg_ok"; "wg_ms")
  }
] as $timeseries |
([ $all[] | {
	ts, ts_epoch, name, host,
	ping_ok, ping_ms, ssh_ok, https_ok,
	reality_ok, reality_ms, xhttp_ok, xhttp_ms,
	vless_ok, vless_ms, hy2_ok, hy2_ms,
	trojan_ok, trojan_ms, ss_ok, ss_ms,
	awg_ok, awg_ms, wg_ok, wg_ms
} ] | reverse | .[0:25]) as $recent |
{
	version: $version,
	engine: $engine,
	status: {
		running: $running,
		pid: $pid,
		probe_running: $probe_running,
		probe_state: $probe_state,
		ram_records: $rcnt,
		flash_records: $fcnt,
		ram_kb: $ram_kb,
		flash_kb: $flash_kb,
		last_ts: (if $last == "" then null else $last end),
		autostart: $auto,
		interval_sec: $interval,
		jitter_pct: $jitter,
		payload_min_kb: $pmin,
		payload_max_kb: $pmax,
		retention_days: $retention,
		storage_mode: $storage_mode
	},
	days: $days,
	summary: $summary,
	timeseries: $timeseries,
	failures: $failures,
	recent: $recent,
	targets: $targets,
	services: $services
}
'

print_json_summary() {
	_days="${1:-5}"
	init_storage
	_engine_json=$(detect_engine_json)
	_targets_json=$(targets_structured_json)

	_src="$RAM_DIR/results.jsonl"
	_src_gz=""
	if [ ! -s "$_src" ]; then
		if [ -s "$FLASH_DIR/results.jsonl.gz" ]; then
			_src_gz="$FLASH_DIR/results.jsonl.gz"
		elif [ -s "$FLASH_DIR/results.jsonl" ]; then
			_src="$FLASH_DIR/results.jsonl"
		fi
	fi
	_cutoff=$(($(date +%s) - _days * 86400))

	_pid=$(daemon_pid || true)
	if [ -n "$_pid" ]; then
		_running="true"
		_pid_json="$_pid"
	else
		_running="false"
		_pid_json="null"
	fi

	_probe_running="false"
	is_probe_running && _probe_running="true"
	_probe_state="null"
	if [ -s "$RAM_DIR/run.state" ]; then
		_probe_state=$(cat "$RAM_DIR/run.state" 2>/dev/null || printf 'null')
	fi

	_rcnt=0
	_ram_kb=0
	if [ -f "$RAM_DIR/results.jsonl" ]; then
		_rcnt=$(wc -l < "$RAM_DIR/results.jsonl" | tr -d ' ')
		_rbytes=$(wc -c < "$RAM_DIR/results.jsonl" | tr -d ' ')
		_ram_kb=$(((_rbytes + 1023) / 1024))
	fi
	_fcnt=0
	_flash_kb=0
	if [ -f "$FLASH_DIR/results.jsonl.gz" ]; then
		_fcnt=$(zcat "$FLASH_DIR/results.jsonl.gz" 2>/dev/null | wc -l | tr -d ' ')
		_fbytes=$(wc -c < "$FLASH_DIR/results.jsonl.gz" | tr -d ' ')
		_flash_kb=$(((_fbytes + 1023) / 1024))
	elif [ -f "$FLASH_DIR/results.jsonl" ]; then
		_fcnt=$(wc -l < "$FLASH_DIR/results.jsonl" | tr -d ' ')
		_fbytes=$(wc -c < "$FLASH_DIR/results.jsonl" | tr -d ' ')
		_flash_kb=$(((_fbytes + 1023) / 1024))
	fi
	_last=$(tail -n 1 "$_src" 2>/dev/null | jq -r '.ts // ""' 2>/dev/null || true)

	_auto="false"
	ls /etc/rc.d/S*dozor >/dev/null 2>&1 && _auto="true"

	_svc_json="null"
	if [ -s "$RAM_DIR/services_last.json" ] && jq empty "$RAM_DIR/services_last.json" 2>/dev/null; then
		_svc_json=$(cat "$RAM_DIR/services_last.json")
	fi

	if [ -n "$_src_gz" ]; then
		zcat "$_src_gz" 2>/dev/null | jq -cs \
			--arg version "$DOZOR_VERSION" \
			--argjson engine "$_engine_json" \
			--argjson targets "$_targets_json" \
			--argjson services "$_svc_json" \
			--argjson cutoff "$_cutoff" --argjson days "$_days" \
			--argjson running "$_running" --argjson pid "$_pid_json" \
			--argjson probe_running "$_probe_running" --argjson probe_state "$_probe_state" \
			--argjson rcnt "$_rcnt" --argjson fcnt "$_fcnt" \
			--argjson ram_kb "$_ram_kb" --argjson flash_kb "$_flash_kb" \
			--arg last "$_last" --argjson auto "$_auto" \
			--argjson interval "$INTERVAL_SEC" --argjson jitter "$JITTER_PCT" \
			--argjson pmin "$PAYLOAD_MIN_KB" --argjson pmax "$PAYLOAD_MAX_KB" \
			--argjson retention "$RETENTION_DAYS" --arg storage_mode "$STORAGE_MODE" \
			"$_SUMMARY_JQ_PROG"
	elif [ -s "$_src" ]; then
		jq -cs \
			--arg version "$DOZOR_VERSION" \
			--argjson engine "$_engine_json" \
			--argjson targets "$_targets_json" \
			--argjson services "$_svc_json" \
			--argjson cutoff "$_cutoff" --argjson days "$_days" \
			--argjson running "$_running" --argjson pid "$_pid_json" \
			--argjson probe_running "$_probe_running" --argjson probe_state "$_probe_state" \
			--argjson rcnt "$_rcnt" --argjson fcnt "$_fcnt" \
			--argjson ram_kb "$_ram_kb" --argjson flash_kb "$_flash_kb" \
			--arg last "$_last" --argjson auto "$_auto" \
			--argjson interval "$INTERVAL_SEC" --argjson jitter "$JITTER_PCT" \
			--argjson pmin "$PAYLOAD_MIN_KB" --argjson pmax "$PAYLOAD_MAX_KB" \
			--argjson retention "$RETENTION_DAYS" --arg storage_mode "$STORAGE_MODE" \
			"$_SUMMARY_JQ_PROG" "$_src"
	else
		jq -cn \
			--arg version "$DOZOR_VERSION" \
			--argjson engine "$_engine_json" \
			--argjson targets "$_targets_json" \
			--argjson services "$_svc_json" \
			--argjson cutoff "$_cutoff" --argjson days "$_days" \
			--argjson running "$_running" --argjson pid "$_pid_json" \
			--argjson probe_running "$_probe_running" --argjson probe_state "$_probe_state" \
			--argjson rcnt "$_rcnt" --argjson fcnt "$_fcnt" \
			--argjson ram_kb "$_ram_kb" --argjson flash_kb "$_flash_kb" \
			--arg last "$_last" --argjson auto "$_auto" \
			--argjson interval "$INTERVAL_SEC" --argjson jitter "$JITTER_PCT" \
			--argjson pmin "$PAYLOAD_MIN_KB" --argjson pmax "$PAYLOAD_MAX_KB" \
			--argjson retention "$RETENTION_DAYS" --arg storage_mode "$STORAGE_MODE" \
			"$_SUMMARY_JQ_PROG"
	fi
}

print_report() {
	_days="${1:-5}"
	_json=$(print_json_summary "$_days")
	_cnt=$(printf '%s' "$_json" | jq '.summary | length')
	if [ "$_cnt" -eq 0 ]; then
		printf 'No data yet for the last %s day(s). Run: dozor once\n' "$_days"
		return 0
	fi
	printf '\n=== DoZor availability summary (%s days, OpenWrt 24/7) ===\n' "$_days"
	printf '%-14s %6s %7s %8s %8s %8s %8s %8s  %s\n' \
		"Server" "Count" "Ping%" "AvgRTT" "Reality%" "XHTTP%" "HY2%" "AWG%" "Verdict"
	printf '%s\n' '----------------------------------------------------------------------------------------------------'
	printf '%s' "$_json" | jq -r '
		def fp($v): if $v == null then "-" else (($v | tostring) + "%") end;
		.summary[] |
		[
			.name,
			(.count | tostring),
			fp(.ping_pct),
			(if .avg_rtt == null then "-" else ((.avg_rtt | tostring) + "ms") end),
			fp(.reality_pct),
			fp(.xhttp_pct),
			fp(.hy2_pct),
			fp(.awg_pct),
			.verdict
		] | @tsv
	' | awk -F'\t' '{ printf "%-14s %6s %7s %8s %8s %8s %8s %8s  %s\n", $1, $2, $3, $4, $5, $6, $7, $8, $9 }'
}

show_status() {
	init_storage
	detect_engine
	_pid=$(daemon_pid || true)
	if [ -n "$_pid" ]; then
		printf 'Service dozor: RUNNING (PID: %s)\n' "$_pid"
	else
		printf 'Service dozor: STOPPED\n'
	fi
	printf 'Engine: %s | Podkop bypass mark: %s\n' "$ENGINE_LABEL" "$ENGINE_ACTIVE_MARK"
	printf 'Storage mode: %s | Interval: %ss (±%s%%) | Payload: %s-%s KB\n' \
		"$STORAGE_MODE" "$INTERVAL_SEC" "$JITTER_PCT" "$PAYLOAD_MIN_KB" "$PAYLOAD_MAX_KB"
	_rcnt=0
	[ -f "$RAM_DIR/results.jsonl" ] && _rcnt=$(wc -l < "$RAM_DIR/results.jsonl" | tr -d ' ')
	_fcnt=0
	if [ -f "$FLASH_DIR/results.jsonl.gz" ]; then
		_fcnt=$(zcat "$FLASH_DIR/results.jsonl.gz" 2>/dev/null | wc -l | tr -d ' ')
	elif [ -f "$FLASH_DIR/results.jsonl" ]; then
		_fcnt=$(wc -l < "$FLASH_DIR/results.jsonl" | tr -d ' ')
	fi
	_last=$(tail -n 1 "$RAM_DIR/results.jsonl" 2>/dev/null | jq -r '.ts // "none"' 2>/dev/null || echo "none")
	printf 'Records RAM (%s): %s | Flash (%s): %s\n' "$RAM_DIR/results.jsonl" "$_rcnt" "$FLASH_DIR" "$_fcnt"
	printf 'Last probe (UTC): %s\n' "$_last"
	printf 'Autostart (rc.d): %s\n' "$(ls /etc/rc.d/S*dozor 2>/dev/null || echo 'disabled')"
}

semver_gt() {
	_a="${1#v}"
	_b="${2#v}"
	[ "$_a" = "$_b" ] && return 1
	_top=$(printf '%s\n%s\n' "$_a" "$_b" | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1)
	[ "$_top" = "$_a" ]
}

check_github_update() {
	_force="${1:-0}"
	init_storage
	_cache="$RAM_DIR/update_cache.json"
	_now=$(date +%s)
	if [ "$_force" -eq 0 ] && [ -s "$_cache" ]; then
		_cts=$(jq -r '.checked_at // 0' "$_cache" 2>/dev/null || echo 0)
		if [ $((_now - _cts)) -lt 43200 ]; then
			cat "$_cache"
			return 0
		fi
	fi

	_api="https://api.github.com/repos/${GITHUB_REPO}/releases/latest"
	_resp=$(curl -fsSL --max-time 6 -A "DoZor/${DOZOR_VERSION}" "$_api" 2>/dev/null || true)
	if [ -z "$_resp" ]; then
		jq -cn --arg cur "$DOZOR_VERSION" --arg repo "$GITHUB_REPO" --argjson ts "$_now" \
			'{checked_at:$ts,current:$cur,latest:null,update_available:false,url:("https://github.com/" + $repo + "/releases"),notes:null,offline:true}' > "$_cache"
		cat "$_cache"
		return 0
	fi

	_tag=$(printf '%s' "$_resp" | jq -r '.tag_name // ""' 2>/dev/null || true)
	_url=$(printf '%s' "$_resp" | jq -r '.html_url // ""' 2>/dev/null || true)
	_body=$(printf '%s' "$_resp" | jq -r '.body // ""' 2>/dev/null | head -c 400 || true)
	_avail="false"
	if [ -n "$_tag" ] && semver_gt "$_tag" "$DOZOR_VERSION"; then
		_avail="true"
	fi
	jq -cn --argjson ts "$_now" --arg cur "$DOZOR_VERSION" \
		--arg latest "$_tag" --argjson avail "$_avail" \
		--arg url "${_url:-https://github.com/${GITHUB_REPO}/releases}" --arg notes "$_body" \
		'{checked_at:$ts,current:$cur,latest:(if $latest == "" then null else $latest end),update_available:$avail,url:$url,notes:(if $notes == "" then null else $notes end),offline:false}' > "$_cache"
	cat "$_cache"
}
