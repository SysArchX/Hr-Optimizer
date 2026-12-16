#!/system/bin/sh
# ============================================================
# Hr-Optimizer - service.sh
# Runs at boot. Waits for temporary root (wait_for_root),
# creates the .booting flag, waits the mandatory 60s sleep,
# then waits for sys.boot_completed=1 + launcher confirmation,
# applies the boot profile and removes the flag.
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

wait_for_root || {
  hr_log ERROR "wait_for_root falhou (timeout 180s)"
  exit 1
}

_booting="$HR_DATA/.booting"
mkdir -p "$HR_DATA"
: > "$_booting"
hr_log INFO "flag .booting criado; esperando 60s obrigatorios"

hr_sleep 60

# wait for sys.boot_completed=1
_i=0
while [ "$_i" -lt 180 ]; do
  _bc="$(prop_get sys.boot_completed 2>/dev/null | tr -d '\r\n ')"
  if [ "$_bc" = "1" ]; then
    break
  fi
  hr_sleep 1
  _i=$((_i + 1))
done

# wait for launcher confirmation (dumpsys activity)
_la=""
_i=0
while [ "$_i" -lt 60 ]; do
  _la="$(dumpsys activity 2>/dev/null | grep -c "hr_optimizer")"
  if [ "$_la" -gt 0 ]; then
    break
  fi
  hr_sleep 1
  _i=$((_i + 1))
done

apply_boot_profile

rm -f "$_booting"
hr_log INFO "service concluido; flag .booting removida"
exit 0
