#!/bin/sh
# DoZor one-line installer for OpenWrt 24.10 (opkg) and 25.12+ (apk).
set -eu

REPO="${DOZOR_REPO:-Tekkerr/openwrt-dozor}"
VERSION="${DOZOR_VERSION:-latest}"
TMP_DIR="/tmp/dozor-install"

log() {
	printf '[DoZor] %s\n' "$*"
}

die() {
	printf '[DoZor] ERROR: %s\n' "$*" >&2
	rm -rf "$TMP_DIR"
	exit 1
}

[ "$(id -u)" -eq 0 ] || die "Run as root."

if command -v apk >/dev/null 2>&1; then
	PKG_MGR="apk"
	PKG_EXT="apk"
elif command -v opkg >/dev/null 2>&1; then
	PKG_MGR="opkg"
	PKG_EXT="ipk"
else
	die "Neither apk nor opkg found."
fi

# Verify free space on /overlay (minimum 200 KB)
if df /overlay >/dev/null 2>&1; then
	FREE_KB=$(df -k /overlay | awk 'NR==2 {print $4}')
	if [ -n "$FREE_KB" ] && [ "$FREE_KB" -lt 200 ] 2>/dev/null; then
		die "Insufficient free space on /overlay (${FREE_KB} KB < 200 KB)."
	fi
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

log "Installing dependencies and packages..."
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
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache
/etc/init.d/rpcd reload >/dev/null 2>&1 || true

log "Installation complete! Open LuCI -> Services -> DoZor."
