#!/bin/sh
# Static checks: zero CRLF, shellcheck -s sh, node --check, jq empty, and privacy guard.
set -eu

ROOT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT_DIR"

fail=0

echo "=== 1. Checking LF line endings ==="
find . -maxdepth 6 -type f \( -name '*.sh' -o -name '*.js' -o -name '*.json' -o -name '*.conf' -o -name '*.yml' -o -name '*.md' -o -name 'Makefile' -o -path './dozor/files/usr/bin/dozor' -o -path './dozor/files/etc/init.d/dozor' \) -exec sh -c '
	for f do
		if grep -q "$(printf "\r")" "$f"; then
			echo "FAIL: CRLF detected in $f" >&2
			exit 1
		fi
	done
' sh {} + || fail=1

echo "=== 2. Running shellcheck -s sh ==="
if command -v shellcheck >/dev/null 2>&1; then
	for f in \
		dozor/files/usr/bin/dozor \
		dozor/files/usr/lib/dozor/*.sh \
		scripts/install.sh \
		tests/lint.sh \
		tests/unit.sh \
		tests/docker-test.sh; do
		# SC2018/SC2019: BusyBox tr on OpenWrt often lacks character classes like [:upper:]
		if ! shellcheck -s sh -e SC1090,SC1091,SC2018,SC2019,SC2034,SC3043 "$f"; then
			echo "FAIL: shellcheck failed on $f"
			fail=1
		fi
	done
else
	echo "WARN: shellcheck not installed in this environment"
fi

echo "=== 3. Running node --check on LuCI JS ==="
if command -v node >/dev/null 2>&1; then
	node --check luci-app-dozor/htdocs/luci-static/resources/view/dozor/dashboard.js
else
	echo "WARN: node not installed in this environment"
fi

echo "=== 4. Validating JSON files with jq ==="
if command -v jq >/dev/null 2>&1; then
	find . -maxdepth 6 -type f -name '*.json' -exec jq empty {} +
else
	echo "WARN: jq not installed in this environment"
fi

echo "=== 5. Privacy, brand-rename & theme-color check ==="
if grep -rnE 'quickconv-app|192\.168\.1\.1|openwrt_temp_key' dozor/ luci-app-dozor/ scripts/ README* .github/; then
	echo "FAIL: potential personal reference detected!"
	fail=1
fi
if grep -rnEi 'proxy''watch' dozor/ luci-app-dozor/ scripts/ README* AGENTS.md CONTRIBUTING.md .github/ tests/; then
	echo "FAIL: stale legacy name detected!"
	fail=1
fi
if grep -rnE '#fff\b|#ffffff\b|#0f172a\b' luci-app-dozor/; then
	echo "FAIL: hardcoded theme color detected in LuCI view!"
	fail=1
fi

[ "$fail" -eq 0 ] && echo "LINT OK" || exit 1
