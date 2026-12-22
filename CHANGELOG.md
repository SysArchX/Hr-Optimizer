# Changelog

## v1.1.2
- Fixed WebUI initialization failure on some KernelSU versions (`exit 0` / empty callback handling) by hardening the JS bridge (promise + callback + return-value support, better error normalization).
- Added diagnostic details on init failure screen to make future troubleshooting easier.

## v1.1.1
- Installer now explains the `balanced` profile in clear language (CPU/VM/IO behavior, no debloat/data loss, reversible via WebUI) before asking for Vol+ / Vol-.
- Installer default is explicitly safe: no profile applied on timeout (Vol- equivalent), and users can choose any profile later in the WebUI.

## v1.1.0
- WebUI startup resilience: hardened KernelSU/MMRL `exec` bridge (callback shapes, timeouts, error normalization) to avoid `exit 0` on init.
- Debloat is now OEM-aware: unified database with 419 packages covering Samsung, Xiaomi, Motorola, OPPO/realme/OnePlus, vivo, Transsion, Huawei, Honor, ASUS, Google; auto-filters by detected device brand and allows manual brand selection.

## v1.0.9
- Adjusted "Smooth UI" preset to a relaxed Xiaomi-flagship feel (animation scale 0.85x: slightly slower, but fluid).
- WebUI: animation preset label/options updated (default 0.85x) and smoother/clearer tuning UX.
- Kept max-refresh best-effort and animation re-enable safeguards for consistent smoothness.

## v1.0.8
- Fixed KernelSU action button: `action.sh` now shows module status (no broken Activity launch).
- Fixed WebUI `init failed`: rewrote `webroot/app.js` with robust KernelSU/MMRL bridge handling, protocol parsing, and error UI.
- Rebuilt WebUI interface (clean dark layout, smooth tab transitions, skeleton loaders, toasts, responsive cards).
- Added missing WebUI handlers in `common/webui.sh` (`game_add/remove/start/stop/aot`) and profile aliases (`powersave`/`gaming`).
- Added "Smooth UI (flagship feel)" action: sets animation scales to 0.5x, re-enables animations, and tries max refresh rate (best-effort).
- Improved logs/telemetry rendering and general UX polish.

## v1.0.7
- KernelSU/Magisk update support: `updateJson` in `module.prop` pointing to `update.json`, so the manager shows the update button when a new release is published.
- `update.json` contains version, versionCode, zipUrl and changelog for the latest release.
- Install prompt simplified: 30s timeout, Vol- default (abort), Vol+ applies the balanced profile.
- `customize.sh` resolves the module dir via `MODPATH` (works when sourced by KernelSU/Magisk).

## Unreleased

### Added
- Offline-first, OEM-aware module with debloat database (Motorola, Samsung, Xiaomi, Transsion, OPPO, vivo, Honor, Huawei, ASUS, Google, third-party).
- VM tuning (swappiness, dirty_background_ratio, dirty_ratio, vfs_cache_pressure) with backup/restore.
- CPU governor and frequency limit tuning with backup/restore.
- I/O scheduler and read_ahead tuning with backup/restore.
- Game booster: refresh rate limits, touch tweak, AOT (speed-profile), game mode, game detection and manual game list.
- WebUI (index.html, style.css, app.js) with 5 tabs, SVG charts, skeleton loaders, toasts, console, 2s telemetry polling gated on tab visibility and console state.
- Shell API (`common/webui.sh`) with init, telemetry, storage, profile, vm_info, packages, db, apply_preset, disable_pkg, enable_pkg, undo_last, export_disabled, restore_all, games, game_* , refresh_rate, touch, clean, optimize, dns, anim, dry_run, server_*, log_*.
- Boot service (`service.sh`) with wait_for_root, mandatory 60s sleep, .booting watchdog (post-fs-data.sh), boot profile application.
- Server opt-in: version check, debloat database sync, report preview/send.
- Dry-Run mode, critical package protection, snapshot/undo, whitelist protection for Overdrive mode.
- README (English) and CHANGELOG.

### Fixed
- Validated debloat database JSON (419 package entries).
- Syntax checks pass for all shell scripts; JavaScript syntax check passes for app.js.
