#!/system/bin/sh
# ============================================================
# Hr-Optimizer - uninstall.sh
# Restores settings, VM/CPU/IO backups, re-enables disabled
# packages, removes the data dir and clears flags.
# ============================================================

: "${MODDIR:=/data/adb/modules/hr_optimizer}"
[ -n "$MODDIR" ] || MODDIR="$(cd "${0%/*}" 2>/dev/null && pwd)"
. "$MODDIR/common/functions.sh"
hr_init_dirs

if [ -f "$MODDIR/common/oem_profiles.sh" ]; then
  . "$MODDIR/common/oem_profiles.sh"
fi
if [ -f "$MODDIR/common/game_tweaks.sh" ]; then
  . "$MODDIR/common/game_tweaks.sh"
fi

restore_all_settings

restore_vm_profile
restore_cpu_backup
restore_io_backup

pm_refresh_cache
_ra_n=0
_ra_f=0
for _ra_p in $(cat "$HR_DATA/pkgs_disabled.txt" 2>/dev/null); do
  if pkg_enable "$_ra_p"; then
    _ra_n=$((_ra_n + 1))
  else
    _ra_f=$((_ra_f + 1))
  fi
done

rm -rf "$HR_DATA" 2>/dev/null
rm -f "$MODDIR/disable" 2>/dev/null
rm -f "$MODDIR/common/overdrive.on" 2>/dev/null
hr_log INFO "uninstall concluido (reabilitados=$_ra_n falhas=$_ra_f)"
exit 0
