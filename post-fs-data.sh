#!/system/bin/sh
# ============================================================
# Hr-Optimizer - post-fs-data.sh
# Watchdog: if the .booting flag appears (service.sh created it
# but boot never completed), log the incident, create the
# watchdog disable marker and remove the flag.
# ============================================================

: "${MODDIR:=/data/adb/modules/hr_optimizer}"
[ -n "$MODDIR" ] || MODDIR="$(cd "${0%/*}" 2>/dev/null && pwd)"
. "$MODDIR/common/functions.sh"
hr_init_dirs

_booting="$HR_DATA/.booting"
_i=0
while [ "$_i" -lt 120 ]; do
  if [ -f "$_booting" ]; then
    hr_log ERROR "Incidente: .booting detectado (boot nao concluiu em ~60s)"
    mkdir -p "$MODDIR"
    printf 'Watchdog ativado: modulo desativado apos boot pendente\n' > "$MODDIR/disable"
    rm -f "$_booting"
    exit 0
  fi
  sleep 1
  _i=$((_i + 1))
done
exit 0
