# Contributing to DoZor

Thank you for helping improve DoZor!

## Before Opening a Pull Request

1. **Keep changes focused:** One feature or fix per PR, without unrelated formatting churn.
2. **Follow OpenWrt & BusyBox rules** (see [AGENTS.md](AGENTS.md)):
   - POSIX `sh` (`#!/bin/sh`, `shellcheck -s sh` clean).
   - Use `tr 'A-Z' 'a-z'` and `tr -d ' \t\r\n'` instead of `[:upper:]` / `[:space:]`.
   - Keep LF (`\n`) line endings on all Unix scripts and configs.
   - Never hardcode `#fff` / `#ffffff` / `#0f172a` in `dashboard.js`; use `--dz-*` LuCI theme variables.
   - Never commit real server domains, IPs, UUIDs, or tokens — use RFC 2606 / RFC 5737 test values only.
3. **Run checks locally:**
   ```sh
   node --check luci-app-dozor/htdocs/luci-static/resources/view/dozor/dashboard.js
   node tests/js-unit.js
   sh tests/lint.sh
   sh tests/unit.sh
   ```
   (And `sh tests/docker-test.sh` inside OpenWrt `24.10` / `25.12` containers if Docker is available.)
4. **Licensing:** By submitting a pull request, you agree that your contributions are licensed under **AGPL-3.0-only** and compatible with the project's dual-licensing model in [LICENSE](LICENSE).
