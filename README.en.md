# DoZor for OpenWrt

<p align="center">
  <img src="assets/dozor-banner.jpg" alt="DoZor" width="840">
</p>

[![CI](https://github.com/Tekkerr/openwrt-dozor/actions/workflows/ci.yml/badge.svg)](https://github.com/Tekkerr/openwrt-dozor/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/Tekkerr/openwrt-dozor)](https://github.com/Tekkerr/openwrt-dozor/releases)
[![License: AGPL-3.0](https://img.shields.io/badge/License-AGPL--3.0-blue.svg)](LICENSE)

[Русская версия (README.md)](README.md)

**DoZor** is a lightweight (~25 KB) **24/7 passive VPS & proxy transport monitor** for OpenWrt routers (`24.10` `opkg` and `25.12+` `apk`, `PKGARCH:=all`).

It never modifies routing tables, `nftables`, `podkop`, or `homeproxy`. It tests every server and transport independently over days or weeks (1–30 day history) so you know which VPS is genuinely stable and which one is throttled, DPI-blocked, or has broken IPv6 egress.

---

## What It Detects

1. **16 KB DPI/TSPU stalls:** Ping and TLS handshakes succeed, then the connection stalls after ~16 KB of payload. Every background probe downloads a randomized **40–95 KB** block (`>32 KB` required).
2. **Protocol-specific blocking:** Tests `VLESS-Reality`, `VLESS-XHTTP`, `Hysteria2`, `Trojan`, `Shadowsocks`, `AmneziaWG`, and `WireGuard` separately on the same server.
3. **Service-specific timeouts through a node (YouTube, Instagram, Telegram, or custom URLs):** A server may respond to Ping yet hang on Instagram's mobile API (`i.instagram.com`) or YouTube due to broken VPS egress or IPv6 routing. The on-demand **Services** check (`dozor check-services`) tests YouTube, Instagram, and Telegram by default, and you can edit or add custom URLs right in LuCI Settings. Note: optional `https://...` host stub checks are only used if you explicitly configure a URL for a host (no web server on the VPS is required).

---

## Ping RTT vs. Transport Probe Time

- **Ping (RTT):** Pure ICMP round-trip latency to the server IP (typically 35–80 ms).
- **Transport probe time (`Reality`, `XHTTP`, `HY2`):** Full cold cycle duration: spawning `sing-box` or `xray`, completing TLS/Reality handshake, and transferring 40–95 KB (250–550 ms on ARM routers is normal).

---

## Installation

### One-line Installer

```sh
sh -c "$(curl -fsSL https://raw.githubusercontent.com/Tekkerr/openwrt-dozor/main/scripts/install.sh)"
```

Auto-detects `apk` or `opkg`, checks `/overlay` free space, verifies `SHA256SUMS`, installs base dependencies (`jq`, `curl`, `ca-bundle`), and reloads `rpcd`.

- **Proxy core detection & interactive menu:** If `sing-box` or `xray` is already installed (e.g., alongside `podkop`, `HomeProxy`, or `PassWall`), DoZor uses it automatically (`-- --choose-engine` forces the core menu). If no core is installed yet, a bilingual RU/EN prompt lets you install `sing-box`, `xray-core`, both cores, `amneziawg-tools`, or skip (`Ping + HTTPS` only), checking `/overlay` free space before installing heavy cores.
- **Compatibility with `podkop` updates:** DoZor never modifies `/etc/config/podkop` or `nftables`; before every cycle it dynamically reads the return mark from `inet PodkopTable` (`mangle_output`) and degrades gracefully if engine capabilities change.

Open **LuCI → Services → DoZor** once complete.

### Manual Installation

Download `.ipk` (OpenWrt 24.10) or `.apk` (OpenWrt 25.12+) packages + `SHA256SUMS` from [Releases](https://github.com/Tekkerr/openwrt-dozor/releases) into `/tmp`:

- **OpenWrt 24.10 (`opkg`):** `sha256sum -c SHA256SUMS && opkg update && opkg install jq curl ca-bundle && opkg install dozor_*.ipk luci-app-dozor_*.ipk`
- **OpenWrt 25.12+ (`apk`):** `sha256sum -c SHA256SUMS && apk update && apk add jq curl ca-bundle && apk add --allow-untrusted dozor-*.apk luci-app-dozor-*.apk`

---

## Clean Uninstallation

Remove packages, background service, RAM/flash data, lock file, `/etc/dozor` configs, and LuCI caches with one command:

```sh
sh -c "$(curl -fsSL https://raw.githubusercontent.com/Tekkerr/openwrt-dozor/main/scripts/install.sh)" -- --uninstall --purge
```

Or manually via SSH (`opkg` / `apk`):

```sh
/etc/init.d/dozor stop
/etc/init.d/dozor disable
opkg remove luci-app-dozor dozor   # or: apk del luci-app-dozor dozor
rm -rf /etc/dozor /tmp/dozor /tmp/lock/procd_dozor.lock /tmp/luci-indexcache* /tmp/luci-modulecache
/etc/init.d/rpcd reload
```

Shared packages (`sing-box`, `xray-core`, `jq`, `curl`) are intentionally left untouched so `podkop` or other VPN tools remain unaffected.

---

## RAM & Flash Footprint (7, 14, and 30 Days)

Background measurements stay in `/tmp/dozor/results.jsonl` and flush every 6 hours (+ on stop) as a gzip-compressed `/etc/dozor/data/results.jsonl.gz` (~20x compression). Flushes are skipped automatically if `/overlay` has `< 2 MB` free, or disabled completely in `ram_only` mode.

| Servers | 7 days (RAM / Flash `.gz`) | 14 days (RAM / Flash `.gz`) | 30 days (RAM / Flash `.gz`) |
| :--- | :--- | :--- | :--- |
| **1 server** | ~0.4 MB / ~22 KB | ~0.8 MB / ~45 KB | ~1.7 MB / ~95 KB |
| **5 servers** | ~2.0 MB / ~110 KB | ~4.0 MB / ~220 KB | ~8.5 MB / ~460 KB |
| **10 servers** | ~4.0 MB / ~220 KB | ~8.0 MB / ~440 KB | ~17.0 MB / ~920 KB |

Recommended for 30-day retention in `hybrid` mode: **128 MB+ RAM** and **3–5 MB free `/overlay`**. For 64 MB RAM / 8–16 MB NOR routers, use 7-day retention or `ram_only` mode.

---

## CLI & Development

```sh
dozor once            # Run one probe cycle and print table
dozor report 30       # 30-day summary table with verdicts
dozor check-services  # Check configured services (YouTube, Instagram, Telegram) via each node
dozor speedtest       # On-demand 1 MB speedtest (not saved to history)
dozor check-config    # Validate /etc/dozor/targets.conf
dozor detect-engine   # Show engine, Podkop bypass mark, and AWG/WG interfaces
dozor flush           # Compress and flush RAM history to flash
dozor status          # Service status, RAM/flash size, and counters
```

See [CONTRIBUTING.md](CONTRIBUTING.md) and [AGENTS.md](AGENTS.md) for contributor guidelines and CI checks.

---

## License

Dual-licensed under **GNU AGPL-3.0-only** and a Commercial License (see [LICENSE](LICENSE)):
- Free and open-source under **AGPL-3.0-only**. Forks and derivative works MUST preserve author attribution and disclose modified source code under AGPL-3.0-only.
- Closed-source commercial firmware integration or proprietary products require a separate paid commercial license.
