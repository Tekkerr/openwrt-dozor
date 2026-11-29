#!/bin/sh
# Link/target parser, auto-grouper, subscription decoder, and fallback outbound JSON builders.

urldecode() {
	printf '%s' "$1" | awk '
	BEGIN {
		for (i = 1; i < 256; i++) {
			hex[sprintf("%02X", i)] = sprintf("%c", i)
			hex[sprintf("%02x", i)] = sprintf("%c", i)
		}
	}
	{
		s = $0
		out = ""
		while (length(s) > 0) {
			p = index(s, "%")
			if (p == 0) {
				gsub(/\+/, " ", s)
				out = out s
				break
			}
			head = substr(s, 1, p - 1)
			gsub(/\+/, " ", head)
			out = out head
			code = substr(s, p + 1, 2)
			if (length(code) == 2 && (code in hex)) {
				out = out hex[code]
				s = substr(s, p + 3)
			} else {
				out = out "%"
				s = substr(s, p + 1)
			}
		}
		printf "%s", out
	}'
}

b64decode() {
	_in=$(printf '%s' "$1" | tr -d ' \t\r\n' | tr '_-' '/+')
	[ -n "$_in" ] || return 1
	_mod=$((${#_in} % 4))
	case "$_mod" in
		2) _in="${_in}==" ;;
		3) _in="${_in}=" ;;
		1) return 1 ;;
	esac
	if printf '%s' "$_in" | base64 -d 2>/dev/null; then
		return 0
	fi
	printf '%s' "$_in" | base64 -D 2>/dev/null
}

url_query_param() {
	_q="$1"
	_k="$2"
	printf '%s' "$_q" | tr '&' '\n' | awk -F'=' -v k="$_k" '
	$1 == k {
		sub(/^[^=]*=/, "", $0)
		print $0
		exit
	}'
}

clean_server_name() {
	_raw="$1"
	_fallback="$2"
	_n=$(urldecode "$_raw")
	_n=$(printf '%s' "$_n" | sed -E \
		-e 's/\[[^]]*\]//g' \
		-e 's/\([^)]*\)//g' \
		-e 's/[[:space:]]*[-|_:\/]+[[:space:]]*(VLESS|vless|Reality|REALITY|reality|XHTTP|xhttp|SplitHTTP|HY2|hy2|Hysteria2|hysteria2|Trojan|trojan|SS|Shadowsocks|AWG|awg|AmneziaWG|WG|wg|WireGuard)[[:space:]]*$//g' \
		-e 's/[[:space:]]+(VLESS|vless|Reality|REALITY|reality|XHTTP|xhttp|SplitHTTP|HY2|hy2|Hysteria2|hysteria2|Trojan|trojan|SS|Shadowsocks|AWG|awg|AmneziaWG|WG|wg|WireGuard)[[:space:]]*$//g')
	_n=$(trim "$_n")
	if [ -z "$_n" ]; then
		_n="$_fallback"
	fi
	printf '%s' "$_n" | tr '|' '-' | tr -d '\r\n'
}

extract_host_port_from_authority() {
	_auth="$1"
	_auth="${_auth##*@}"
	case "$_auth" in
		\[*\]*)
			_h="${_auth#\[}"
			_h="${_h%%\]*}"
			_rest="${_auth#*\]}"
			_p="${_rest#:}"
			;;
		*:*)
			_h="${_auth%%:*}"
			_p="${_auth#*:}"
			;;
		*)
			_h="$_auth"
			_p=""
			;;
	esac
	_h="${_h%%/*}"
	_h="${_h%%\?*}"
	_h="${_h%%#*}"
	_p="${_p%%/*}"
	_p="${_p%%\?*}"
	_p="${_p%%#*}"
	printf '%s|%s' "$_h" "$_p"
}

parse_awg_ini_value() {
	_ini="$1"
	_key="$2"
	printf '%s\n' "$_ini" | tr -d '\r' | awk -F'=' -v k="$_key" '
	{
		k1 = $1
		gsub(/^[[:space:]]+|[[:space:]]+$/, "", k1)
		if (tolower(k1) == tolower(k)) {
			v = $0
			sub(/^[^=]*=/, "", v)
			gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
			print v
			exit
		}
	}'
}

is_awg_conf_text() {
	_txt="$1"
	_jc=$(parse_awg_ini_value "$_txt" "Jc")
	_h1=$(parse_awg_ini_value "$_txt" "H1")
	_s1=$(parse_awg_ini_value "$_txt" "S1")
	[ -n "$_jc" ] || [ -n "$_h1" ] || [ -n "$_s1" ]
}

parse_single_link() {
	_line=$(trim "$(printf '%s' "$1" | tr -d '\r')")
	[ -n "$_line" ] || return 1

	_frag=""
	case "$_line" in
		*'#'*)
			_frag="${_line##*#}"
			_core="${_line%#*}"
			;;
		*)
			_core="$_line"
			;;
	esac

	_scheme="${_core%%://*}"
	_rest="${_core#*://}"
	_scheme=$(printf '%s' "$_scheme" | tr 'A-Z' 'a-z')

	_type=""
	_host=""
	_port=""
	_err=""

	case "$_scheme" in
		vless)
			_auth="${_rest%%\?*}"
			_query=""
			case "$_rest" in *'?'*) _query="${_rest#*\?}" ;; esac
			_hp=$(extract_host_port_from_authority "$_auth")
			_host="${_hp%%|*}"
			_port="${_hp#*|}"
			[ -n "$_port" ] || _port="443"
			_tparam=$(printf '%s' "$(url_query_param "$_query" "type")" | tr 'A-Z' 'a-z')
			_sec=$(printf '%s' "$(url_query_param "$_query" "security")" | tr 'A-Z' 'a-z')
			if [ "$_tparam" = "xhttp" ] || [ "$_tparam" = "splithttp" ]; then
				_type="xhttp"
			elif [ "$_sec" = "reality" ]; then
				_type="reality"
			else
				_type="vless"
			fi
			case "$_auth" in *@*) ;; *) _err="missing uuid" ;; esac
			;;
		hysteria2|hy2)
			_type="hy2"
			_auth="${_rest%%\?*}"
			_hp=$(extract_host_port_from_authority "$_auth")
			_host="${_hp%%|*}"
			_port="${_hp#*|}"
			[ -n "$_port" ] || _port="443"
			;;
		trojan)
			_type="trojan"
			_auth="${_rest%%\?*}"
			_hp=$(extract_host_port_from_authority "$_auth")
			_host="${_hp%%|*}"
			_port="${_hp#*|}"
			[ -n "$_port" ] || _port="443"
			case "$_auth" in *@*) ;; *) _err="missing password" ;; esac
			;;
		ss)
			_type="ss"
			_main="${_rest%%\?*}"
			if printf '%s' "$_main" | grep -q '@'; then
				_hp=$(extract_host_port_from_authority "$_main")
				_host="${_hp%%|*}"
				_port="${_hp#*|}"
			else
				_dec=$(b64decode "${_main%%/*}" 2>/dev/null || true)
				if printf '%s' "$_dec" | grep -q '@'; then
					_hp=$(extract_host_port_from_authority "$_dec")
					_host="${_hp%%|*}"
					_port="${_hp#*|}"
				else
					_err="invalid ss uri"
				fi
			fi
			;;
		iface)
			_dev="${_rest%%/*}"
			_dev="${_dev%%\?*}"
			_host="$_dev"
			_port="0"
			case "$_dev" in
				awg*) _type="awg" ;;
				wg*) _type="wg" ;;
				*) _type="awg" ;;
			esac
			;;
		awgconf|wgconf)
			_ini=$(b64decode "$_rest" 2>/dev/null || true)
			if [ -z "$_ini" ]; then
				_err="invalid base64 config"
				_type="awg"
			else
				_ep=$(parse_awg_ini_value "$_ini" "Endpoint")
				_hp=$(extract_host_port_from_authority "$_ep")
				_host="${_hp%%|*}"
				_port="${_hp#*|}"
				if [ "$_scheme" = "awgconf" ] || is_awg_conf_text "$_ini"; then
					_type="awg"
				else
					_type="wg"
				fi
			fi
			;;
		http|https)
			_type="host"
			_hp=$(extract_host_port_from_authority "$_rest")
			_host="${_hp%%|*}"
			_port="${_hp#*|}"
			[ -n "$_port" ] || _port="443"
			;;
		*)
			return 1
			;;
	esac

	if [ -z "$_host" ] && [ -z "$_err" ]; then
		_err="missing host"
	fi

	_remark=$(urldecode "$_frag" | tr '|' '-')
	_err=$(printf '%s' "$_err" | tr '|' '-')
	_name=$(clean_server_name "$_frag" "$_host")
	[ -n "$_name" ] || _name="$_host"
	printf '%s|%s|%s|%s|%s|%s|%s\n' \
		"$_name" "$_remark" "$_host" "$_port" "$_type" "$_err" "$_line"
}

normalize_targets() {
	_out="$1"
	_tf="${2:-$TARGETS_FILE}"
	[ -f "$_tf" ] || return 1
	: > "$_out"

	_host_map="$RAM_DIR/norm_hosts.map"
	: > "$_host_map"

	while IFS= read -r _line || [ -n "$_line" ]; do
		_line=$(printf '%s' "$_line" | tr -d '\r')
		case "$_line" in
			''|'#'*) continue ;;
		esac
		_tline=$(trim "$_line")
		[ -n "$_tline" ] || continue
		case "$_tline" in
			'#'*) continue ;;
		esac

		if printf '%s' "$_tline" | grep -q '|'; then
			_clean=$(printf '%s' "$_tline" | sed 's/[[:space:]]*|[[:space:]]*/|/g')
			IFS='|' read -r _n _h _t _v <<__PIPE_EOF__
$_clean
__PIPE_EOF__
			_n=$(trim "$_n")
			_h=$(trim "$_h")
			_t=$(printf '%s' "$(trim "$_t")" | tr 'A-Z' 'a-z')
			_v=$(trim "$_v")
			[ -n "$_n" ] && [ -n "$_h" ] && [ -n "$_t" ] && \
				printf '%s|%s|%s|%s\n' "$_n" "$_h" "$_t" "$_v" >> "$_out"
		else
			if _parsed=$(parse_single_link "$_tline"); then
				IFS='|' read -r _n _rem _h _p _t _err _v <<__LINK_EOF__
$_parsed
__LINK_EOF__
				[ -z "$_err" ] || continue
				_existing=$(awk -F'|' -v h="$_h" '$1 == h {print $2; exit}' "$_host_map")
				if [ -n "$_existing" ]; then
					_n="$_existing"
				else
					printf '%s|%s\n' "$_h" "$_n" >> "$_host_map"
				fi
				printf '%s|%s|%s|%s\n' "$_n" "$_h" "$_t" "$_v" >> "$_out"
			fi
		fi
	done < "$_tf"
	rm -f "$_host_map"
}

parse_links_preview_json() {
	_tmp_rows="$RAM_DIR/preview_rows.$$"
	: > "$_tmp_rows"
	while IFS= read -r _line || [ -n "$_line" ]; do
		_line=$(trim "$(printf '%s' "$_line" | tr -d '\r')")
		case "$_line" in
			''|'#'*) continue ;;
		esac
		if _parsed=$(parse_single_link "$_line"); then
			IFS='|' read -r _n _rem _h _p _t _err _v <<__PV_EOF__
$_parsed
__PV_EOF__
			_valid="true"
			[ -n "$_err" ] && _valid="false"
			jq -cn \
				--arg name "$_n" \
				--arg remark "$_rem" \
				--arg host "$_h" \
				--arg port "$_p" \
				--arg type "$_t" \
				--arg link "$_v" \
				--argjson valid "$_valid" \
				--arg error "$_err" \
				'{name:$name,remark:$remark,host:$host,port:$port,type:$type,link:$link,valid:$valid,error:(if $error == "" then null else $error end)}' >> "$_tmp_rows"
		fi
	done
	if [ -s "$_tmp_rows" ]; then
		jq -cs '.' "$_tmp_rows"
	else
		printf '[]\n'
	fi
	rm -f "$_tmp_rows"
}

targets_structured_json() {
	_norm="$RAM_DIR/targets.struct.norm.$$"
	if ! normalize_targets "$_norm"; then
		printf '[]\n'
		rm -f "$_norm"
		return 0
	fi
	if [ ! -s "$_norm" ]; then
		printf '[]\n'
		rm -f "$_norm"
		return 0
	fi
	jq -Rcs '
		split("\n") | map(select(length > 0) | split("|") | {
			name: .[0],
			host: .[1],
			type: .[2],
			value: (.[3:] | join("|"))
		}) |
		reduce .[] as $item ([];
			(map(.name) | index($item.name)) as $idx |
			if $idx != null then
				.[$idx].items += [{type: $item.type, value: $item.value, host: $item.host}]
			else
				. + [{
					name: $item.name,
					host: $item.host,
					items: [{type: $item.type, value: $item.value, host: $item.host}]
				}]
			end
		)
	' "$_norm"
	rm -f "$_norm"
}

decode_link_singbox_fallback() {
	_link="$1"
	_core="${_link%%#*}"
	_scheme=$(printf '%s' "${_core%%://*}" | tr 'A-Z' 'a-z')
	_rest="${_core#*://}"

	case "$_scheme" in
		vless)
			_auth="${_rest%%\?*}"
			_query=""
			case "$_rest" in *'?'*) _query="${_rest#*\?}" ;; esac
			_uuid="${_auth%%@*}"
			_hp=$(extract_host_port_from_authority "$_auth")
			_host="${_hp%%|*}"
			_port="${_hp#*|}"
			[ -n "$_port" ] || _port=443
			_net=$(printf '%s' "$(url_query_param "$_query" "type")" | tr 'A-Z' 'a-z')
			_sec=$(printf '%s' "$(url_query_param "$_query" "security")" | tr 'A-Z' 'a-z')
			_sni=$(urldecode "$(url_query_param "$_query" "sni")")
			_fp=$(urldecode "$(url_query_param "$_query" "fp")")
			_pbk=$(urldecode "$(url_query_param "$_query" "pbk")")
			_sid=$(urldecode "$(url_query_param "$_query" "sid")")
			_flow=$(urldecode "$(url_query_param "$_query" "flow")")
			_path=$(urldecode "$(url_query_param "$_query" "path")")
			_hhost=$(urldecode "$(url_query_param "$_query" "host")")
			_svc=$(urldecode "$(url_query_param "$_query" "serviceName")")
			[ "$_net" = "xhttp" ] || [ "$_net" = "splithttp" ] && return 2
			jq -cn \
				--arg host "$_host" --argjson port "$_port" --arg uuid "$_uuid" \
				--arg flow "$_flow" --arg sec "$_sec" --arg sni "${_sni:-$_host}" \
				--arg fp "${_fp:-chrome}" --arg pbk "$_pbk" --arg sid "$_sid" \
				--arg net "${_net:-tcp}" --arg path "${_path:-/}" \
				--arg hhost "${_hhost:-$_sni}" --arg svc "$_svc" \
				'{
					type:"vless",
					server:$host,
					server_port:$port,
					uuid:$uuid
				}
				+ (if $flow != "" then {flow:$flow} else {} end)
				+ (if $sec == "reality" then {
					tls:{enabled:true,server_name:$sni,utls:{enabled:true,fingerprint:$fp},reality:{enabled:true,public_key:$pbk,short_id:$sid}}
				} elif $sec == "tls" then {
					tls:{enabled:true,server_name:$sni,utls:{enabled:true,fingerprint:$fp}}
				} else {} end)
				+ (if $net == "ws" then {
					transport:{type:"ws",path:$path,headers:(if $hhost != "" then {Host:$hhost} else {} end)}
				} elif $net == "grpc" then {
					transport:{type:"grpc",service_name:$svc}
				} else {} end)'
			;;
		hysteria2|hy2)
			_auth="${_rest%%\?*}"
			_query=""
			case "$_rest" in *'?'*) _query="${_rest#*\?}" ;; esac
			_pass=$(urldecode "${_auth%%@*}")
			_hp=$(extract_host_port_from_authority "$_auth")
			_host="${_hp%%|*}"
			_port="${_hp#*|}"
			[ -n "$_port" ] || _port=443
			_sni=$(urldecode "$(url_query_param "$_query" "sni")")
			_ins=$(url_query_param "$_query" "insecure")
			_obfs=$(url_query_param "$_query" "obfs")
			_obfspw=$(urldecode "$(url_query_param "$_query" "obfs-password")")
			_insec="false"
			[ "$_ins" = "1" ] || [ "$_ins" = "true" ] && _insec="true"
			jq -cn \
				--arg host "$_host" --argjson port "$_port" --arg pass "$_pass" \
				--arg sni "${_sni:-$_host}" --argjson insec "$_insec" \
				--arg obfs "$_obfs" --arg obfspw "$_obfspw" \
				'{
					type:"hysteria2",
					server:$host,
					server_port:$port,
					password:$pass,
					tls:{enabled:true,server_name:$sni,insecure:$insec}
				} + (if $obfs != "" then {obfs:{type:$obfs,password:$obfspw}} else {} end)'
			;;
		trojan)
			_auth="${_rest%%\?*}"
			_query=""
			case "$_rest" in *'?'*) _query="${_rest#*\?}" ;; esac
			_pass=$(urldecode "${_auth%%@*}")
			_hp=$(extract_host_port_from_authority "$_auth")
			_host="${_hp%%|*}"
			_port="${_hp#*|}"
			[ -n "$_port" ] || _port=443
			_sni=$(urldecode "$(url_query_param "$_query" "sni")")
			_fp=$(urldecode "$(url_query_param "$_query" "fp")")
			_net=$(printf '%s' "$(url_query_param "$_query" "type")" | tr 'A-Z' 'a-z')
			_path=$(urldecode "$(url_query_param "$_query" "path")")
			_hhost=$(urldecode "$(url_query_param "$_query" "host")")
			jq -cn \
				--arg host "$_host" --argjson port "$_port" --arg pass "$_pass" \
				--arg sni "${_sni:-$_host}" --arg fp "${_fp:-chrome}" \
				--arg net "${_net:-tcp}" --arg path "${_path:-/}" --arg hhost "${_hhost:-$_sni}" \
				'{
					type:"trojan",
					server:$host,
					server_port:$port,
					password:$pass,
					tls:{enabled:true,server_name:$sni,utls:{enabled:true,fingerprint:$fp}}
				} + (if $net == "ws" then {
					transport:{type:"ws",path:$path,headers:{Host:$hhost}}
				} else {} end)'
			;;
		ss)
			_main="${_rest%%\?*}"
			if printf '%s' "$_main" | grep -q '@'; then
				_uinfo="${_main%%@*}"
				_hp=$(extract_host_port_from_authority "$_main")
				_creds=$(b64decode "$_uinfo" 2>/dev/null || printf '%s' "$(urldecode "$_uinfo")")
			else
				_dec=$(b64decode "${_main%%/*}" 2>/dev/null || true)
				_creds="${_dec%%@*}"
				_hp=$(extract_host_port_from_authority "$_dec")
			fi
			_method="${_creds%%:*}"
			_pass="${_creds#*:}"
			_host="${_hp%%|*}"
			_port="${_hp#*|}"
			[ -n "$_host" ] && [ -n "$_port" ] && [ -n "$_method" ] || return 1
			jq -cn \
				--arg host "$_host" --argjson port "$_port" \
				--arg method "$_method" --arg pass "$_pass" \
				'{type:"shadowsocks",server:$host,server_port:$port,method:$method,password:$pass}'
			;;
		wgconf)
			_ini=$(b64decode "$_rest" 2>/dev/null || return 1)
			_priv=$(parse_awg_ini_value "$_ini" "PrivateKey")
			_addr=$(parse_awg_ini_value "$_ini" "Address")
			_pub=$(parse_awg_ini_value "$_ini" "PublicKey")
			_psk=$(parse_awg_ini_value "$_ini" "PresharedKey")
			_ep=$(parse_awg_ini_value "$_ini" "Endpoint")
			_mtu=$(parse_awg_ini_value "$_ini" "MTU")
			_hp=$(extract_host_port_from_authority "$_ep")
			_host="${_hp%%|*}"
			_port="${_hp#*|}"
			[ -n "$_port" ] || _port=51820
			[ -n "$_mtu" ] || _mtu=1280
			_addr1=$(printf '%s' "$_addr" | awk -F',' '{gsub(/^[[:space:]]+|[[:space:]]+$/,"",$1); print $1}')
			[ -n "$_priv" ] && [ -n "$_pub" ] && [ -n "$_host" ] && [ -n "$_addr1" ] || return 1
			jq -cn \
				--arg host "$_host" --argjson port "$_port" \
				--arg priv "$_priv" --arg pub "$_pub" --arg psk "$_psk" \
				--arg addr "$_addr1" --argjson mtu "$_mtu" \
				'{
					type:"wireguard",
					server:$host,
					server_port:$port,
					local_address:[$addr],
					private_key:$priv,
					peer_public_key:$pub,
					mtu:$mtu
				} + (if $psk != "" then {pre_shared_key:$psk} else {} end)'
			;;
		*)
			return 1
			;;
	esac
}

decode_link_xray_outbound() {
	_link="$1"
	_mark="${2:-0}"
	_core="${_link%%#*}"
	_scheme=$(printf '%s' "${_core%%://*}" | tr 'A-Z' 'a-z')
	_rest="${_core#*://}"

	case "$_scheme" in
		vless)
			_auth="${_rest%%\?*}"
			_query=""
			case "$_rest" in *'?'*) _query="${_rest#*\?}" ;; esac
			_uuid="${_auth%%@*}"
			_hp=$(extract_host_port_from_authority "$_auth")
			_host="${_hp%%|*}"
			_port="${_hp#*|}"
			[ -n "$_port" ] || _port=443
			_net=$(printf '%s' "$(url_query_param "$_query" "type")" | tr 'A-Z' 'a-z')
			_sec=$(printf '%s' "$(url_query_param "$_query" "security")" | tr 'A-Z' 'a-z')
			_sni=$(urldecode "$(url_query_param "$_query" "sni")")
			_fp=$(urldecode "$(url_query_param "$_query" "fp")")
			_pbk=$(urldecode "$(url_query_param "$_query" "pbk")")
			_sid=$(urldecode "$(url_query_param "$_query" "sid")")
			_flow=$(urldecode "$(url_query_param "$_query" "flow")")
			_path=$(urldecode "$(url_query_param "$_query" "path")")
			_hhost=$(urldecode "$(url_query_param "$_query" "host")")
			_mode=$(urldecode "$(url_query_param "$_query" "mode")")
			[ "$_net" = "splithttp" ] && _net="xhttp"
			jq -cn \
				--arg host "$_host" --argjson port "$_port" --arg uuid "$_uuid" \
				--arg flow "$_flow" --arg sec "$_sec" --arg sni "${_sni:-$_host}" \
				--arg fp "${_fp:-chrome}" --arg pbk "$_pbk" --arg sid "$_sid" \
				--arg net "${_net:-tcp}" --arg path "${_path:-/}" \
				--arg hhost "${_hhost:-$_sni}" --arg mode "${_mode:-auto}" \
				--argjson mark "$_mark" \
				'{
					tag:"probe",
					protocol:"vless",
					settings:{vnext:[{address:$host,port:$port,users:[({id:$uuid,encryption:"none"} + (if $flow != "" then {flow:$flow} else {} end))]}]},
					streamSettings:(
						{network:$net}
						+ (if $sec == "reality" then {security:"reality",realitySettings:{serverName:$sni,fingerprint:$fp,publicKey:$pbk,shortId:$sid}}
						   elif $sec == "tls" then {security:"tls",tlsSettings:{serverName:$sni,fingerprint:$fp}}
						   else {security:"none"} end)
						+ (if $net == "xhttp" then {xhttpSettings:{path:$path,host:$hhost,mode:$mode}}
						   elif $net == "ws" then {wsSettings:{path:$path,headers:{Host:$hhost}}}
						   else {} end)
						+ (if $mark > 0 then {sockopt:{mark:$mark}} else {} end)
					)
				}'
			;;
		trojan)
			_auth="${_rest%%\?*}"
			_query=""
			case "$_rest" in *'?'*) _query="${_rest#*\?}" ;; esac
			_pass=$(urldecode "${_auth%%@*}")
			_hp=$(extract_host_port_from_authority "$_auth")
			_host="${_hp%%|*}"
			_port="${_hp#*|}"
			[ -n "$_port" ] || _port=443
			_sni=$(urldecode "$(url_query_param "$_query" "sni")")
			_fp=$(urldecode "$(url_query_param "$_query" "fp")")
			jq -cn \
				--arg host "$_host" --argjson port "$_port" --arg pass "$_pass" \
				--arg sni "${_sni:-$_host}" --arg fp "${_fp:-chrome}" --argjson mark "$_mark" \
				'{
					tag:"probe",
					protocol:"trojan",
					settings:{servers:[{address:$host,port:$port,password:$pass}]},
					streamSettings:({network:"tcp",security:"tls",tlsSettings:{serverName:$sni,fingerprint:$fp}}
						+ (if $mark > 0 then {sockopt:{mark:$mark}} else {} end))
				}'
			;;
		ss)
			_main="${_rest%%\?*}"
			if printf '%s' "$_main" | grep -q '@'; then
				_uinfo="${_main%%@*}"
				_hp=$(extract_host_port_from_authority "$_main")
				_creds=$(b64decode "$_uinfo" 2>/dev/null || printf '%s' "$(urldecode "$_uinfo")")
			else
				_dec=$(b64decode "${_main%%/*}" 2>/dev/null || true)
				_creds="${_dec%%@*}"
				_hp=$(extract_host_port_from_authority "$_dec")
			fi
			_method="${_creds%%:*}"
			_pass="${_creds#*:}"
			_host="${_hp%%|*}"
			_port="${_hp#*|}"
			[ -n "$_host" ] && [ -n "$_port" ] && [ -n "$_method" ] || return 1
			jq -cn \
				--arg host "$_host" --argjson port "$_port" \
				--arg method "$_method" --arg pass "$_pass" --argjson mark "$_mark" \
				'{
					tag:"probe",
					protocol:"shadowsocks",
					settings:{servers:[{address:$host,port:$port,method:$method,password:$pass}]},
					streamSettings:(if $mark > 0 then {sockopt:{mark:$mark}} else {} end)
				}'
			;;
		*)
			return 2
			;;
	esac
}

# shellcheck disable=SC2016
extract_links_from_sub_json() {
	jq -r '
		def fmt_host($h):
			if ($h | contains(":")) and ($h | startswith("[") | not) then "[\($h)]" else $h end;
		def mk_qs($obj):
			($obj | to_entries | map(select(.value != null and (.value | tostring) != "") | "\(.key)=\(.value | tostring | @uri)") | join("&"));
		def xray_stream_qs($ss; $flow):
			($ss.network // "tcp") as $net |
			($ss.security // "none") as $sec |
			($ss.realitySettings // {}) as $rl |
			($ss.tlsSettings // {}) as $tl |
			($ss.xhttpSettings // $ss.splithttpSettings // {}) as $xh |
			($ss.wsSettings // {}) as $ws |
			($ss.grpcSettings // {}) as $gr |
			($ss.httpupgradeSettings // {}) as $hu |
			mk_qs({
				type: $net,
				security: $sec,
				flow: $flow,
				sni: ($rl.serverName // $tl.serverName // ""),
				fp: ($rl.fingerprint // $tl.fingerprint // ""),
				pbk: ($rl.publicKey // ""),
				sid: ($rl.shortId // ""),
				spx: ($rl.spiderX // ""),
				alpn: (if ($tl.alpn | type) == "array" then ($tl.alpn | join(",")) else "" end),
				path: ($xh.path // $ws.path // $hu.path // ""),
				host: ($xh.host // $ws.headers.Host // $ws.host // $hu.host // ""),
				mode: ($xh.mode // ""),
				serviceName: ($gr.serviceName // "")
			});
		def emit_xray_ob($ob; $rem):
			($ob.protocol // "") as $p |
			($rem // $ob.tag // "") as $tag |
			if $p == "vless" and (($ob.settings.vnext // []) | length) > 0 then
				($ob.settings.vnext[0]) as $v |
				(($v.users // [{}])[0]) as $u |
				(xray_stream_qs($ob.streamSettings // {}; ($u.flow // ""))) as $q |
				"vless://\($u.id // "")@\(fmt_host($v.address // "")):\($v.port // 443)?\($q)#\($tag | @uri)"
			elif $p == "trojan" and (($ob.settings.servers // []) | length) > 0 then
				($ob.settings.servers[0]) as $s |
				(xray_stream_qs($ob.streamSettings // {}; "")) as $q |
				"trojan://\((($s.password // "") | @uri))@\(fmt_host($s.address // "")):\($s.port // 443)?\($q)#\($tag | @uri)"
			elif $p == "shadowsocks" and (($ob.settings.servers // []) | length) > 0 then
				($ob.settings.servers[0]) as $s |
				"\($s.method // ""):\($s.password // "")" as $cred |
				"ss://\($cred | @base64)@\(fmt_host($s.address // "")):\($s.port // 8388)#\($tag | @uri)"
			elif $p == "hysteria2" and (($ob.settings.servers // []) | length) > 0 then
				($ob.settings.servers[0]) as $s |
				($ob.streamSettings.tlsSettings // {}) as $tl |
				(mk_qs({ sni: ($tl.serverName // "") })) as $q |
				"hysteria2://\((($s.password // "") | @uri))@\(fmt_host($s.address // "")):\($s.port // 443)?\($q)#\($tag | @uri)"
			else
				empty
			end;
		def emit_singbox_ob($ob):
			($ob.type // "") as $t |
			($ob.tag // "") as $tag |
			($ob.server // "") as $srv |
			($ob.server_port // 443) as $port |
			($ob.tls // {}) as $tl |
			($ob.transport // {}) as $tr |
			if $srv == "" then
				empty
			elif $t == "vless" then
				(if ($tl.reality.enabled // false) == true then "reality"
				 elif ($tl.enabled // false) == true then "tls"
				 else "none" end) as $sec |
				(mk_qs({
					type: ($tr.type // "tcp"),
					security: $sec,
					flow: ($ob.flow // ""),
					sni: ($tl.server_name // ""),
					fp: ($tl.utls.fingerprint // ""),
					pbk: ($tl.reality.public_key // ""),
					sid: ($tl.reality.short_id // ""),
					path: ($tr.path // ""),
					host: ($tr.headers.Host // $tr.host // ""),
					serviceName: ($tr.service_name // "")
				})) as $q |
				"vless://\($ob.uuid // "")@\(fmt_host($srv)):\($port)?\($q)#\($tag | @uri)"
			elif $t == "hysteria2" then
				(mk_qs({
					sni: ($tl.server_name // ""),
					obfs: ($ob.obfs.type // ""),
					"obfs-password": ($ob.obfs.password // "")
				})) as $q |
				"hysteria2://\((($ob.password // "") | @uri))@\(fmt_host($srv)):\($port)?\($q)#\($tag | @uri)"
			elif $t == "trojan" then
				(mk_qs({
					type: ($tr.type // "tcp"),
					security: (if ($tl.enabled // true) then "tls" else "none" end),
					sni: ($tl.server_name // ""),
					fp: ($tl.utls.fingerprint // ""),
					path: ($tr.path // ""),
					host: ($tr.headers.Host // "")
				})) as $q |
				"trojan://\((($ob.password // "") | @uri))@\(fmt_host($srv)):\($port)?\($q)#\($tag | @uri)"
			elif $t == "shadowsocks" then
				"\($ob.method // ""):\($ob.password // "")" as $cred |
				"ss://\($cred | @base64)@\(fmt_host($srv)):\($port)#\($tag | @uri)"
			else
				empty
			end;
		(if type == "array" then . else [.] end)[] |
		. as $cfg |
		if ($cfg | type) == "object" and (($cfg.outbounds // []) | type) == "array" then
			($cfg.outbounds[] |
				if has("protocol") then emit_xray_ob(.; $cfg.remarks)
				elif has("type") then emit_singbox_ob(.)
				else empty end
			)
		else
			empty
		end
	' 2>/dev/null || true
}
