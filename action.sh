#!/system/bin/sh
# ============================================================
# Hr-Optimizer - action.sh
# Status summary; attempts to open the WebUI if possible.
# ============================================================

: "${MODDIR:=/data/adb/modules/hr_optimizer}"
[ -n "$MODDIR" ] || MODDIR="$(cd "${0%/*}" 2>/dev/null && pwd)"
. "$MODDIR/common/functions.sh"
hr_init_dirs

if [ -f "$MODDIR/common/oem_profiles.sh" ]; then
  . "$MODDIR/common/oem_profiles.sh"
fi

_banner() {
  printf 'Hr-Optimizer - status\n'
}

_banner

detect_oem
printf 'oem family: %s\n' "${OEM_FAMILY:-unknown}"
printf 'oem key: %s\n' "${OEM_KEY:-unknown}"
printf 'oem ui: %s\n' "${OEM_UI:-unknown}"
printf 'android: %s\n' "$(prop_get ro.build.version.release 2>/dev/null)"
printf 'profile: %s\n' "$(cfg_get profile balanced)"
printf 'boot_profile: %s\n' "$(cfg_get boot_profile balanced)"
printf 'dry_run: %s\n' "$(cfg_get dry_run 0)"
printf 'overdrive: %s\n' "$(cfg_get overdrive 0)"

# Attempt to open the WebUI activity (best effort)
if command -v am >/dev/null 2>&1; then
  if am start -n com.lazaro.hr_optimizer/.MainActivity >/dev/null 2>&1; then
    printf 'webui: aberta via am start\n'
  else
    printf 'webui: nao foi possivel abrir automaticamente; abra manualmente o index.html\n'
  fi
else
  printf 'webui: abra manualmente webroot/index.html\n'
fi

exit 0
