#!/bin/sh
# DoZor one-line installer, bilingual proxy-core picker, and clean uninstaller for OpenWrt 24.10 (opkg) and 25.12+ (apk).
set -eu

REPO="${DOZOR_REPO:-Tekkerr/openwrt-dozor}"
VERSION="${DOZOR_VERSION:-latest}"
TMP_DIR="/tmp/dozor-install"

MODE="install"
PURGE=0
CHOOSE_ENGINE=0
ENGINE_ARG=""

log() {
	printf '[DoZor] %s\n' "$*"
}

die() {
	printf '[DoZor] ERROR: %s\n' "$*" >&2
	rm -rf "$TMP_DIR"
	exit 1
}

show_help() {
	cat << '__HELP_EOF__'
DoZor installer & uninstaller for OpenWrt 24.10+ (opkg / apk)

Usage / Использование:
  install.sh [options]

Options / Параметры:
  --choose-engine        Show core menu even if sing-box/xray is already installed
                         Показать выбор ядра, даже если sing-box/xray уже установлен
  --engine <name>        Install core non-interactively: sing-box | xray | both | awg | skip
                         Установить ядро без вопросов: sing-box | xray | both | awg | skip
  --uninstall            Remove DoZor packages, service, cache, and runtime data
                         Удалить DoZor, службу, кэш и временные данные
  --purge                With --uninstall: also delete /etc/dozor configs & server list
                         Вместе с --uninstall: удалить также /etc/dozor (конфиги и серверы)
  -h, --help             Show this help / Показать эту справку
__HELP_EOF__
}

while [ $# -gt 0 ]; do
	case "$1" in
		--uninstall|uninstall|remove)
			MODE="uninstall"
			;;
		--purge)
			PURGE=1
			;;
		--choose-engine)
			CHOOSE_ENGINE=1
			;;
		--engine)
			[ $# -ge 2 ] || die "Missing value for --engine"
			ENGINE_ARG="$2"
			shift
			;;
		-h|--help|help)
			show_help
			exit 0
			;;
		*)
			die "Unknown option: $1 (see --help)"
			;;
	esac
	shift
done

[ "$(id -u)" -eq 0 ] || die "Run as root / Запустите скрипт от root."

if command -v apk >/dev/null 2>&1; then
	PKG_MGR="apk"
	PKG_EXT="apk"
elif command -v opkg >/dev/null 2>&1; then
	PKG_MGR="opkg"
	PKG_EXT="ipk"
else
	die "Neither apk nor opkg found."
fi

can_prompt() {
	[ -z "${DOZOR_NONINTERACTIVE:-}" ] && [ -r /dev/tty ] && [ -t 1 ]
}

get_overlay_free_kb() {
	if df /overlay >/dev/null 2>&1; then
		df -k /overlay | awk 'NR==2 {print $4}'
	else
		printf ''
	fi
}

install_sys_pkgs() {
	if [ "$PKG_MGR" = "apk" ]; then
		apk add "$@"
	else
		opkg install "$@"
	fi
}

do_uninstall() {
	log "Остановка и удаление DoZor / Stopping and removing DoZor..."
	if [ -x /etc/init.d/dozor ]; then
		/etc/init.d/dozor stop >/dev/null 2>&1 || true
		/etc/init.d/dozor disable >/dev/null 2>&1 || true
	fi

	if [ "$PKG_MGR" = "apk" ]; then
		apk del luci-app-dozor dozor >/dev/null 2>&1 || true
	else
		opkg remove luci-app-dozor dozor >/dev/null 2>&1 || true
	fi

	rm -f /etc/init.d/dozor /etc/rc.d/S*dozor /etc/rc.d/K*dozor /usr/bin/dozor
	rm -rf /usr/lib/dozor /www/luci-static/resources/view/dozor
	rm -f /usr/share/luci/menu.d/luci-app-dozor.json /usr/share/rpcd/acl.d/luci-app-dozor.json
	rm -rf /tmp/dozor /etc/dozor/data /tmp/lock/procd_dozor.lock /tmp/luci-indexcache* /tmp/luci-modulecache

	if [ "$PURGE" -eq 1 ]; then
		rm -rf /etc/dozor
		log "Конфиги /etc/dozor удалены / Removed /etc/dozor configs."
	elif [ -d /etc/dozor ] && can_prompt; then
		printf 'Удалить конфиги и список серверов /etc/dozor? / Delete /etc/dozor configs too? [y/N]: '
		read -r _ans < /dev/tty || _ans="n"
		case "$_ans" in
			y|Y|yes|YES|д|Д|да|ДА)
				rm -rf /etc/dozor
				log "Конфиги /etc/dozor удалены / Removed /etc/dozor configs."
				;;
			*)
				log "Конфиги сохранены в /etc/dozor / Preserved configs in /etc/dozor."
				;;
		esac
	fi

	/etc/init.d/rpcd reload >/dev/null 2>&1 || true
	log "Удаление завершено чисто (sing-box, xray, jq и curl не затронуты) / Clean uninstall complete."
}

if [ "$MODE" = "uninstall" ]; then
	do_uninstall
	exit 0
fi

# Verify free space on /overlay (minimum 200 KB for DoZor packages)
FREE_KB=$(get_overlay_free_kb)
if [ -n "$FREE_KB" ] && [ "$FREE_KB" -lt 200 ] 2>/dev/null; then
	die "Insufficient free space on /overlay (${FREE_KB} KB < 200 KB)."
fi

mkdir -p "$TMP_DIR"

if [ "$VERSION" = "latest" ]; then
	BASE_URL="https://github.com/${REPO}/releases/latest/download"
else
	BASE_URL="https://github.com/${REPO}/releases/download/${VERSION}"
fi

fetch_file() {
	_url="$1"
	_dst="$2"
	if command -v curl >/dev/null 2>&1; then
		curl -fsSL -o "$_dst" "$_url"
	elif command -v uclient-fetch >/dev/null 2>&1; then
		uclient-fetch -q -O "$_dst" "$_url"
	elif command -v wget >/dev/null 2>&1; then
		wget -q -O "$_dst" "$_url"
	else
		die "No download tool (curl/uclient-fetch/wget) available."
	fi
}

log "Detected OpenWrt package manager: $PKG_MGR"
log "Fetching SHA256SUMS from $BASE_URL..."
fetch_file "${BASE_URL}/SHA256SUMS" "$TMP_DIR/SHA256SUMS" || die "Failed to download SHA256SUMS."

CORE_PKG=$(awk -v ext="$PKG_EXT" '$2 ~ ("^dozor[_-].*\\." ext "$") {print $2; exit}' "$TMP_DIR/SHA256SUMS")
LUCI_PKG=$(awk -v ext="$PKG_EXT" '$2 ~ ("^luci-app-dozor[_-].*\\." ext "$") {print $2; exit}' "$TMP_DIR/SHA256SUMS")

if [ -z "$CORE_PKG" ] || [ -z "$LUCI_PKG" ]; then
	die "Could not find .$PKG_EXT packages in SHA256SUMS."
fi

log "Downloading $CORE_PKG and $LUCI_PKG..."
fetch_file "${BASE_URL}/${CORE_PKG}" "$TMP_DIR/${CORE_PKG}" || die "Failed to download $CORE_PKG."
fetch_file "${BASE_URL}/${LUCI_PKG}" "$TMP_DIR/${LUCI_PKG}" || die "Failed to download $LUCI_PKG."

log "Verifying SHA-256 checksums..."
(
	cd "$TMP_DIR"
	grep -E "(${CORE_PKG}|${LUCI_PKG})$" SHA256SUMS | sha256sum -c -
) || die "SHA-256 verification failed!"

log "Installing dependencies and DoZor packages..."
if [ "$PKG_MGR" = "apk" ]; then
	apk update
	apk add jq curl ca-bundle
	apk add --allow-untrusted "$TMP_DIR/${CORE_PKG}" "$TMP_DIR/${LUCI_PKG}"
else
	opkg update
	opkg install jq curl ca-bundle
	opkg install "$TMP_DIR/${CORE_PKG}" "$TMP_DIR/${LUCI_PKG}"
fi

rm -rf "$TMP_DIR"

setup_proxy_engine() {
	_has_sb=0
	_has_xr=0
	command -v sing-box >/dev/null 2>&1 && _has_sb=1
	command -v xray >/dev/null 2>&1 && _has_xr=1

	if [ -z "$ENGINE_ARG" ] && [ "$CHOOSE_ENGINE" -eq 0 ] && { [ "$_has_sb" -eq 1 ] || [ "$_has_xr" -eq 1 ]; }; then
		_found=""
		[ "$_has_sb" -eq 1 ] && _found="sing-box"
		if [ "$_has_xr" -eq 1 ]; then
			[ -n "$_found" ] && _found="${_found} + xray" || _found="xray"
		fi
		log "Найдено прокси-ядро: ${_found} (используется автоматически; --choose-engine для доустановки)"
		log "Proxy core detected: ${_found} (used automatically; pass --choose-engine to add another)"
		return 0
	fi

	_choice=""
	if [ -n "$ENGINE_ARG" ]; then
		case "$ENGINE_ARG" in
			sing-box|sb|1) _choice="1" ;;
			xray|xray-core|xr|2) _choice="2" ;;
			both|all|3) _choice="3" ;;
			awg|amneziawg|amneziawg-tools|4) _choice="4" ;;
			skip|none|ping|5) _choice="5" ;;
			*) die "Unknown --engine value: $ENGINE_ARG" ;;
		esac
	elif can_prompt; then
		printf '\n'
		log "Прокси-ядро не найдено. Выберите движок / No proxy core found. Choose engine:"
		printf '  1) sing-box          - VLESS-Reality, XHTTP (1.13+), HY2, Trojan, SS, WG [Рекомендуется / Recommended]\n'
		printf '  2) xray-core         - VLESS-Reality, VLESS-XHTTP, Trojan, Shadowsocks\n'
		printf '  3) sing-box + xray   - Установить оба ядра / Install both cores\n'
		printf '  4) amneziawg-tools   - Инструменты AmneziaWG (awg + kmod-amneziawg)\n'
		printf '  5) Пропустить / Skip - Только Ping + HTTPS (без установки ядра / no core install)\n'
		printf 'Ваш выбор / Your choice [1-5, Enter=1]: '
		read -r _choice < /dev/tty || _choice="1"
		[ -n "$_choice" ] || _choice="1"
	else
		log "Неинтерактивный режим без ядра: пропускаю установку / Non-interactive mode: skipping core install."
		_choice="5"
	fi

	case "$_choice" in
		1|2|3)
			_ov_kb=$(get_overlay_free_kb)
			if [ -n "$_ov_kb" ] && [ "$_ov_kb" -lt 22528 ] 2>/dev/null; then
				log "ВНИМАНИЕ: на /overlay осталось ${_ov_kb} КБ (< 22 МБ), ядро может не поместиться."
				log "WARNING: only ${_ov_kb} KB (< 22 MB) free on /overlay; core package may not fit."
				if can_prompt; then
					printf 'Продолжить установку ядра? / Continue installing core? [y/N]: '
					read -r _go < /dev/tty || _go="n"
					case "$_go" in
						y|Y|yes|YES|д|Д|да|ДА) ;;
						*) return 0 ;;
					esac
				else
					return 0
				fi
			fi
			;;
	esac

	case "$_choice" in
		1)
			log "Установка sing-box / Installing sing-box..."
			install_sys_pkgs sing-box || log "Не удалось поставить sing-box из фидов OpenWrt / Failed to install sing-box from feeds."
			;;
		2)
			log "Установка xray-core / Installing xray-core..."
			install_sys_pkgs xray-core || log "Не удалось поставить xray-core из фидов OpenWrt / Failed to install xray-core from feeds."
			;;
		3)
			log "Установка sing-box и xray-core / Installing sing-box + xray-core..."
			install_sys_pkgs sing-box || log "Не удалось поставить sing-box / Failed to install sing-box."
			install_sys_pkgs xray-core || log "Не удалось поставить xray-core / Failed to install xray-core."
			;;
		4)
			log "Установка AmneziaWG / Installing amneziawg-tools + kmod-amneziawg..."
			install_sys_pkgs kmod-amneziawg amneziawg-tools || install_sys_pkgs amneziawg-tools || \
				log "Пакеты AmneziaWG отсутствуют в текущих фидах OpenWrt / AmneziaWG packages unavailable in current feeds."
			;;
		*)
			log "Установка ядра пропущена (режим Ping + HTTPS) / Core install skipped (Ping + HTTPS mode)."
			;;
	esac

	[ -x /etc/init.d/dozor ] && /etc/init.d/dozor restart >/dev/null 2>&1 || true
}

setup_proxy_engine

rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache
/etc/init.d/rpcd reload >/dev/null 2>&1 || true

log "Готово! Откройте LuCI -> Services -> DoZor / Installation complete! Open LuCI -> Services -> DoZor."
