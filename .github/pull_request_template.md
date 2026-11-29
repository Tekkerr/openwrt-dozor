## Summary
<!-- Briefly describe what this PR changes and why -->

## Checklist
- [ ] Tested on POSIX `sh` / BusyBox `ash` (no bashisms, no `tr '[:upper:]'` / `tr '[:space:]'`)
- [ ] `sh tests/lint.sh` passes (`shellcheck -s sh`, LF endings, JSON valid, no hardcoded theme colors)
- [ ] `node --check` and `node tests/js-unit.js` pass
- [ ] `sh tests/unit.sh` passes
- [ ] No private domains, IPs, UUIDs, or tokens included
- [ ] Tested on real OpenWrt router or OpenWrt `24.10` / `25.12` rootfs container (if applicable)
