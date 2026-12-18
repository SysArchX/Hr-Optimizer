# Hr-Optimizer

Hr-Optimizer is an offline-first, OEM-aware Android module for Magisk, KernelSU and APatch. It debloats bloatware packages, tunes VM/memory/CPU/IO, boosts game performance and provides a native WebUI served through the host bridge (KsuWebUI / MMRL).

## Purpose

- Remove bloatware for many OEMs (Motorola, Samsung, Xiaomi, Transsion, OPPO, vivo, Honor, Huawei, ASUS and Google).
- Tune `vm.*` settings, CPU governor/frequency limits, I/O scheduler and read-ahead.
- Game booster: refresh rate limits, touch tweak, AOT (speed-profile) and game mode.
- Offline WebUI with telemetry, package manager, presets, logs and maintenance actions.
- Server support is opt-in only: version check and database sync happen only when explicitly enabled.

## Supported OEMs

The module detects the OEM from system properties (`OEM_FAMILY`, `OEM_KEY`, `OEM_UI`, `OEM_NAME`, `OEM_TAGS`). Debloat entries are stored in `common/debloat_db.json` (real package names per OEM).

## Install

1. Copy the module to `/data/adb/modules/hr_optimizer`.
2. Install as a Magisk module / KernelSU module / APatch patch, or use the customize entry point.
3. Script permissions are set automatically (755 on all `.sh` files) by the module during install. No manual `chmod` is required.

Scripts at the module root:

- `customize.sh` - interactive customization (banner, progress bar, OEM detection, Vol+ / Vol- prompts with 15s timeout).
- `service.sh` - boot service. It waits for the temporary root (`wait_for_root`, up to 180s), creates the `.booting` flag, waits the mandatory 60 seconds, then waits for `sys.boot_completed=1` plus launcher confirmation, applies the boot profile and removes the flag.
- `post-fs-data.sh` - watchdog: if the `.booting` flag appears without boot completion, it logs the incident, creates the module disable marker and removes the flag.
- `action.sh` - status summary; attempts to open the WebUI.
- `uninstall.sh` - restores settings, VM/CPU/IO backups, re-enables disabled packages, removes the data dir and clears flags.

## WebUI

The WebUI lives in `webroot/` (`index.html`, `style.css`, `app.js`). It is designed for dark palette (#0D0F12 / #121417), cards (#23272F), monospace (JetBrains Mono / monospace) for metrics. It has 5 bottom tabs: Dashboard & Telemetria, Debloat & Package Manager, Game Booster, Maintenance & Cache and Advanced / Server / Logs. Charts are SVG only. Telemetry polls every 2 seconds only when the tab is visible and the console is closed.

The WebUI talks to the shell API in `common/webui.sh` through the host bridge (`window.ksu.exec` / `window.mmrl.exec`). Multi-line outputs (for example the debloat database) are base64 wrapped inside the command because the bridge may truncate output.

## Dry-Run and safety

- `dry_run` is opt-in. When enabled, commands are logged but not executed.
- Critical packages (system packages) require double confirmation.
- Snapshots are taken before debloat batches; use undo (`undo_last`) to restore the last batch.
- Overdrive mode is protected: whitelisting and cleaning are blocked while it is active.

## Server (opt-in)

Server support is disabled by default. Enable with:

- `webui.sh server_set enabled 1` (or via the WebUI Advanced tab).
- Set the server URL with `server_set url https://...`.

Then check version (`server_check_version`) and update the debloat database (`server_update_db`).

## Validation performed

- `sh -n` on every `.sh` file.
- JSON validation of `common/debloat_db.json`.
- JavaScript syntax check on `webroot/app.js`.
- Security audit: no hardcoded credentials, no unsafe commands.

## Related projects and references

Optimization modules and tools that influenced or complement this module. Use them as references for specific tweaks.

- [VOID ADB](https://github.com/Ryuta290/VOID_ADB) - Gaming and performance optimizer that runs via Shizuku without root. Writes ADB-level system flags while a game is open and restores on exit.
- [Core Task Optimizer](https://github.com/c0d3h01/coretaskoptimizer) - Tunes CPU affinity, scheduler priorities and I/O policies via direct Linux syscalls, one-shot at boot.
- [OmniSched](https://github.com/hsskyboy/OmniSched) - Event-driven Android scheduling and Vulkan optimization module with cpuset, uclamp, memory, I/O and GPU tuning plus a WebUI.
- [AppOpt](https://github.com/cinitdev/AppOpt) - Per-package CPU thread affinity optimization with auto-calibration and eBPF FPS monitoring.
- [CLEAR Android Optimizer](https://github.com/revanthsaii/CLEAR-AndroidOptimizer) - Root-only cleanup module that wipes junk files, caches and logs, with FSTRIM on key partitions.
- [Awesome Android Root](https://github.com/awesome-android-root/awesome-android-root) - Curated list of 850+ root apps and Magisk, KernelSU and APatch modules.

## Disclaimer

This software is provided as-is, without warranty. Use at your own risk. Some OEMs may change package names or behave differently; the module checks for existence before applying changes.
