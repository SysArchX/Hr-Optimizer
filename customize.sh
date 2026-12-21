#!/system/bin/sh
# ============================================================
# Hr-Optimizer - customize.sh
# Simple install prompt: clean text, 30s countdown, Vol+ to
# apply the balanced profile, Vol- to abort. Timeout = Vol-.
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

set_perm_recursive() {
  # set_perm_recursive <path> <mode>
  # Applies mode to all .sh files under <path> (auto permission fix)
  if command -v find >/dev/null 2>&1 && [ -d "$1" ]; then
    find "$1" -name '*.sh' -exec chmod "$2" {} + 2>/dev/null
  fi
}

# Wait up to 30 seconds for a volume key.
# Sets VOL_KEY to "UP", "DOWN" or "" (timeout).
vol_key_wait() {
  _vk_secs=30
  _vk_tty=0
  [ -t 1 ] && _vk_tty=1
  _vk_file="${TMPDIR:-/data/local/tmp}/hr_volkey.$$"
  rm -f "$_vk_file" 2>/dev/null
  _vk_pid=""
  if command -v getevent >/dev/null 2>&1; then
    ( getevent -l 2>/dev/null > "$_vk_file" ) &
    _vk_pid=$!
  fi
  VOL_KEY=""
  _vk_i=0
  while [ "$_vk_i" -lt "$_vk_secs" ]; do
    _vk_left=$((_vk_secs - _vk_i))
    if [ -n "$_vk_pid" ] && [ -s "$_vk_file" ]; then
      if grep -q -E 'VOLUMEUP|VOLUME_UP' "$_vk_file" 2>/dev/null; then
        VOL_KEY="UP"
        break
      fi
      if grep -q -E 'VOLUMEDOWN|VOLUME_DOWN' "$_vk_file" 2>/dev/null; then
        VOL_KEY="DOWN"
        break
      fi
    fi
    if [ "$_vk_tty" = "1" ]; then
      printf '\r  Tempo restante: %2ds ' "$_vk_left"
    fi
    sleep 1
    _vk_i=$((_vk_i + 1))
  done
  if [ -n "$_vk_pid" ]; then
    kill "$_vk_pid" 2>/dev/null
  fi
  rm -f "$_vk_file" 2>/dev/null
  if [ "$_vk_tty" = "1" ]; then
    printf '\r                        \r'
  fi
  [ -n "$VOL_KEY" ]
}

_oem_label="${OEM_NAME:-${OEM_FAMILY:-unknown}}"
_profile_now="$(cfg_get profile balanced)"
_bver="$(grep '^version=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2)"
[ -n "$_bver" ] || _bver=""

printf '\n'
printf '  Hr-Optimizer %s\n' "$_bver"
printf '\n'
printf '  Dispositivo detectado: %s (%s)\n' "$_oem_label" "${OEM_UI:-unknown}"
printf '\n'
printf '  Sobre o perfil "balanced" (balanceado) — padrao sugerido:\n'
printf '    - CPU: usa governor equilibrado (schedutil/ondemand) com limites conservadores.\n'
printf '    - Memoria/VM: ajusta swappiness e cache para equilibrar fluidez e bateria.\n'
printf '    - I/O: scheduler e read-ahead equilibrados para leitura/armazenamento.\n'
printf '    - Nao desativa apps, nao apaga dados e nao altera contas.\n'
printf '    - Valores originais sao salvos e podem ser restaurados pela WebUI.\n'
printf '\n'
printf '  Outros perfis disponiveis na WebUI:\n'
printf '    - powersave  : prioriza bateria (mais lento).\n'
printf '    - performance: prioriza desempenho (pode aquecer mais).\n'
printf '    - gaming     : desempenho maximo durante sessoes de jogo.\n'
printf '\n'
printf '  O que deseja fazer agora?\n'
printf '\n'
printf '    Vol +   Aplicar o perfil balanceado agora (recomendado)\n'
printf '    Vol -   NAO aplicar nada agora (voce pode escolher depois na WebUI)\n'
printf '\n'
printf '  Voce tem 30 segundos. Sem resposta, nada sera alterado (padrao seguro).\n'
printf '\n'

hr_log INFO "OEM detectado: family=${OEM_FAMILY:-unknown} key=${OEM_KEY:-unknown} ui=${OEM_UI:-unknown} name=${OEM_NAME:-unknown}"

vol_key_wait

_do_apply=0
case "$VOL_KEY" in
  UP)
    _do_apply=1
    hr_log INFO "Escolha: Vol+ (continuar e aplicar perfil balanced)"
    printf '  Escolha: Vol+ - aplicar perfil balanceado\n'
    ;;
  DOWN)
    hr_log INFO "Escolha: Vol- (abortar)"
    printf '  Escolha: Vol- - nada aplicado. Escolha depois na WebUI.\n'
    ;;
  *)
    hr_log WARN "Tempo esgotado (30s): padrao Vol- (abortar)"
    printf '  Tempo esgotado: nada aplicado. Escolha o perfil depois na WebUI.\n'
    ;;
esac

if [ "$_do_apply" = "1" ]; then
  if [ "$(cfg_get dry_run 0)" != "1" ]; then
    apply_profile balanced 2>/dev/null || hr_log WARN "apply_profile failed during install (non-fatal)"
  fi
fi

# Ensure executables have proper permissions (755 on all .sh files)
# This is auto-applied during install; no manual chmod needed by user
set_perm_recursive "$MODDIR" 0755
set_perm_recursive "$MODDIR/common" 0755

hr_log INFO "customize concluido"
# Do not call exit here: Magisk/KernelSU source customize.sh. Exiting would
# terminate the installer before it finishes. Let the script end naturally.
