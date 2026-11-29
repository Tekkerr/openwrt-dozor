# AGENTS.md

Guidelines for AI coding assistants and human contributors working in `openwrt-dozor`.

## Architecture

DoZor is a passive 24/7 VPS & proxy transport monitor for OpenWrt (`24.10` `opkg` and `25.12+` `apk`, `PKGARCH:=all`). It never modifies system routing, `nftables`, `podkop`, or `homeproxy`.

- `dozor/` — Core package:
  - `files/usr/bin/dozor` — CLI entrypoint (`once`, `trigger-once`, `daemon`, `report`, `json-summary`, `check-config`, `speedtest`, `check-services`, `fetch-sub`, `parse-links`, `detect-engine`, `check-update`, `flush`, `clear-data`, `status`).
  - `files/usr/lib/dozor/common.sh` — Safe config parser, `/tmp/dozor` RAM workspace, gzip flash persistence (`results.jsonl.gz` with `/overlay` space guard), `ram_only` mode, jitter, lock & progress state.
  - `files/usr/lib/dozor/parser.sh` — URI & pipe-format parser, auto-grouping, Base64 subscription decoder, fallback `sing-box` / `xray` outbound JSON builders, AmneziaWG/WireGuard INI handling.
  - `files/usr/lib/dozor/engines.sh` — Engine autodetection (`sing-box 1.13+` -> `sing-box` fallback -> `xray` -> `Ping + HTTPS`), dynamic `PodkopTable` `mangle_output` mark detection, `awg`/`wg` interface discovery.
  - `files/usr/lib/dozor/probes.sh` — Probes (Ping, HTTPS, SSH:22, 40–95 KB transport probes, 1 MB on-demand speedtest, parallel-per-node `check-services` for Telegram / Instagram Web / `i.instagram.com` / YouTube / IPv6).
  - `files/usr/lib/dozor/report.sh` — CLI report, full-window 1..30-day chronological bucketing (`heatbar` 36 buckets, `timeseries` up to 96 buckets per server), verdicts, and 12h cached GitHub Release update check.
- `luci-app-dozor/` — Web UI (`Services -> DoZor`):
  - `htdocs/luci-static/resources/view/dozor/dashboard.js` — Native LuCI JS view with theme CSS variables, SVG latency chart, 36-slot heatbar, Service/IPv6 matrix, 1 MB speedtest modal, client-side `vpn://` decoder, link preview & subscription importer.
- `scripts/install.sh` — One-line installer (`apk` / `opkg`, `/overlay` check, `SHA256SUMS` verification).

## Strict Invariants

1. **POSIX `sh` / BusyBox `ash` compatibility:**
   - All shell scripts MUST use `#!/bin/sh` and pass `shellcheck -s sh` (`tests/lint.sh`).
   - **NEVER** use `tr '[:upper:]' '[:lower:]'` or `tr -d '[:space:]'`! BusyBox `tr` on OpenWrt often lacks `CONFIG_FEATURE_TR_CLASSES` and treats `[:upper:]` / `[:space:]` as literal character lists (corrupting `xhttp` and Base64). Always use `tr 'A-Z' 'a-z'` and `tr -d ' \t\r\n'`.
   - **NEVER** mutate `$1` inside `awk` before reading `$0` (it rewrites `$0` using `OFS`). Copy `$1` to a temporary variable first.
   - **NEVER** use tab `\t` as an `IFS` delimiter in POSIX `read` when fields may be empty. Use `|` with the raw link last.
   - All Unix files must use LF (`\n`) line endings.
2. **LuCI UI:**
   - Zero hardcoded `#fff`, `#ffffff`, or `#0f172a` colors. Use `--dz-*` CSS variables mapped to LuCI theme variables.
   - Run `check-services` and `speedtest` per server sequentially in JS to keep each `fs.exec` XHR well below LuCI's client RPC timeout.
   - Keep `dashboard.js` passing `node --check` and `tests/js-unit.js`.
3. **Packaging & Flash Safety:**
   - `Package/dozor/conffiles` lists ONLY `/etc/dozor/settings.conf` and `/etc/dozor/targets.conf`. Never write to `/etc/sysupgrade.conf`.
   - `STORAGE_MODE="ram_only"` performs zero flash writes.
4. **Privacy:**
   - Never commit real domains, VPS IPs, UUIDs, passwords, or keys. Use only RFC 2606 / RFC 5737 placeholders (`example.com`, `198.51.100.10`, `203.0.113.20`, `00000000-0000-0000-0000-000000000000`).

## Verification

```sh
node --check luci-app-dozor/htdocs/luci-static/resources/view/dozor/dashboard.js
node tests/js-unit.js
sh tests/lint.sh
sh tests/unit.sh
```
