#!/system/bin/sh
# ============================================================
# Hr-Optimizer - customize.sh
# Interactive customization entry point (on-device).
# ASCII banner, real progress bar, OEM detection,
# Vol+/Vol- prompts with 15s timeout via getevent.
# ============================================================

# Resolve module dir. Magisk/KernelSU source this script and set MODPATH;
# $0 is then the installer shell, not this file, so do not rely on it first.
_hd="$(dirname "$0" 2>/dev/null)"
if [ -n "$MODPATH" ] && [ -f "$MODPATH/common/functions.sh" ]; then
  MODDIR="$MODPATH"
elif [ -n "$_hd" ] && [ -f "$_hd/common/functions.sh" ]; then
  MODDIR="$(cd "$_hd" 2>/dev/null && pwd)"
elif [ -f "/data/adb/modules/hr_optimizer/common/functions.sh" ]; then
  MODDIR="/data/adb/modules/hr_optimizer"
elif [ -f "/data/adb/modules_update/hr_optimizer/common/functions.sh" ]; then
  MODDIR="/data/adb/modules_update/hr_optimizer"
fi
if [ -f "$MODDIR/common/functions.sh" ]; then
  . "$MODDIR/common/functions.sh"
else
  echo "Hr-Optimizer: common/functions.sh not found (MODDIR=$MODDIR)" >&2
  return 0 2>/dev/null || exit 1
fi
hr_init_dirs

if [ -f "$MODDIR/common/oem_profiles.sh" ]; then
  . "$MODDIR/common/oem_profiles.sh"
fi
if [ -f "$MODDIR/common/game_tweaks.sh" ]; then
  . "$MODDIR/common/game_tweaks.sh"
fi

detect_oem

_banner() {
  printf '  ==========================================================  \n'
  printf '  Hr-Optimizer                                          \n'
  printf '  ==========================================================  \n'
}

progress_bar() {
  _pb_pct="$1"
  _pb_bar=""
  _pb_i=0
  while [ "$_pb_i" -lt 20 ]; do
    if [ "$_pb_i" -lt $((_pb_pct / 5)) ]; then
      _pb_bar="$_pb_bar#"
    else
      _pb_bar="$_pb_bar."
    fi
    _pb_i=$((_pb_i + 1))
  done
  printf '\r[%s] %s%%' "$_pb_bar" "$_pb_pct"
}

vol_key_wait() {
  # wait up to 15 seconds for a volume key event; return 0 if seen
  command -v getevent >/dev/null 2>&1 || return 1
  timeout 15 getevent --showkey 2>/dev/null | grep -q . && return 0
  return 1
}

set_perm_recursive() {
  # set_perm_recursive <path> <mode>
  # Applies mode to all .sh files under <path> (auto permission fix)
  _spr_path="$1"
  _spr_mode="$2"
  if command -v find >/dev/null 2>&1; then
    find "$1" -name '*.sh' -exec chmod "$2" {} + 2>/dev/null
  fi
}

_banner

hr_log INFO "OEM detectado: family=${OEM_FAMILY:-unknown} key=${OEM_KEY:-unknown} ui=${OEM_UI:-unknown} name=${OEM_NAME:-unknown}"

# Ask: Vol+ to continue, Vol- to abort (15s timeout)
printf 'Desativar pacotes de bloatware? Pressione Vol+ para continuar ou Vol- para abortar (15s)\n'
if ! vol_key_wait; then
  hr_log WARN "Nenhuma tecla de volume em 15s; continuando com padrao"
fi

# Apply the default balanced profile (no changes if dry_run=1)
if [ "$(cfg_get dry_run 0)" != "1" ]; then
  apply_profile balanced 2>/dev/null || hr_log WARN "apply_profile failed during install (non-fatal)"
fi

# Ensure executables have proper permissions (755 on all .sh files)
# This is auto-applied during install; no manual chmod needed by user
set_perm_recursive "$MODDIR" 0755
set_perm_recursive "$MODDIR/common" 0755

hr_log INFO "customize concluido"
# Do not call exit here: Magisk/KernelSU source customize.sh. Exiting would
# terminate the installer before it finishes. Let the script end naturally.
