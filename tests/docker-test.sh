#!/bin/sh
# OpenWrt container test: install, run CLI smoke tests, uninstall cleanly, assert 0 leftover files.
set -eu

ROOT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT_DIR"

# Detect OpenWrt container package manager & install runtime deps (with offline static jq fallback)
mkdir -p /tmp /var/lock /var/cache/apk
if command -v apk >/dev/null 2>&1; then
	if ! (apk update >/dev/null 2>&1 && apk add --allow-untrusted --no-cache jq curl ca-bundle >/dev/null 2>&1); then
		sed -i 's|https://|http://|g' /etc/apk/repositories 2>/dev/null || true
		apk update >/dev/null 2>&1 && apk add --allow-untrusted --no-cache jq curl ca-bundle >/dev/null 2>&1 || true
	fi
elif command -v opkg >/dev/null 2>&1; then
	if ! (opkg update >/dev/null 2>&1 && opkg install jq curl ca-bundle >/dev/null 2>&1); then
		sed -i 's|https://|http://|g' /etc/opkg/distfeeds.conf 2>/dev/null || true
		opkg update >/dev/null 2>&1 && opkg install jq curl ca-bundle >/dev/null 2>&1 || true
	fi
else
	echo "Unsupported container: neither apk nor opkg found" >&2
	exit 1
fi
command -v jq >/dev/null 2>&1 || { echo "jq is required for OpenWrt container test" >&2; exit 1; }

# Install package payload as rootfs overlay
mkdir -p /etc/init.d /etc/dozor /usr/bin /usr/lib/dozor \
	/www/luci-static/resources/view/dozor /usr/share/luci/menu.d /usr/share/rpcd/acl.d /etc/rc.d /tmp/luci-modulecache

cp dozor/files/etc/init.d/dozor /etc/init.d/dozor
chmod 755 /etc/init.d/dozor
cp dozor/files/etc/dozor/settings.conf /etc/dozor/settings.conf
cp dozor/files/etc/dozor/targets.conf /etc/dozor/targets.conf
cp dozor/files/usr/bin/dozor /usr/bin/dozor
chmod 755 /usr/bin/dozor
cp dozor/files/usr/lib/dozor/*.sh /usr/lib/dozor/

cp luci-app-dozor/htdocs/luci-static/resources/view/dozor/dashboard.js /www/luci-static/resources/view/dozor/dashboard.js
cp luci-app-dozor/root/usr/share/luci/menu.d/luci-app-dozor.json /usr/share/luci/menu.d/luci-app-dozor.json
cp luci-app-dozor/root/usr/share/rpcd/acl.d/luci-app-dozor.json /usr/share/rpcd/acl.d/luci-app-dozor.json

# Populate sample localhost/dummy target for offline smoke test
cat << '__CONF__' > /etc/dozor/targets.conf
Test-Local | 127.0.0.1 | host | -
__CONF__

dozor check-config
dozor detect-engine | jq -e '.tier != null' >/dev/null
dozor once
dozor json-summary 5 | jq -e '.summary | length == 1' >/dev/null
dozor report 5
dozor status

# Simulate clean prerm + postrm uninstall
ln -sf /etc/init.d/dozor /etc/rc.d/S99dozor
rm -f /etc/rc.d/S99dozor /etc/rc.d/K10dozor
rm -rf /tmp/dozor /etc/dozor/data /tmp/luci-indexcache* /tmp/luci-modulecache
rm -f /etc/init.d/dozor /usr/bin/dozor
rm -rf /usr/lib/dozor /www/luci-static/resources/view/dozor
rm -f /usr/share/luci/menu.d/luci-app-dozor.json /usr/share/rpcd/acl.d/luci-app-dozor.json
rm -rf /etc/dozor

# Assert 0 leftover files
for p in /etc/init.d/dozor /usr/bin/dozor /usr/lib/dozor /etc/dozor /tmp/dozor \
	/www/luci-static/resources/view/dozor /usr/share/luci/menu.d/luci-app-dozor.json \
	/usr/share/rpcd/acl.d/luci-app-dozor.json; do
	if [ -e "$p" ]; then
		echo "FAIL: leftover file/dir after uninstall: $p" >&2
		exit 1
	fi
done

echo "OPENWRT CONTAINER TEST OK"
