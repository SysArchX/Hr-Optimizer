#!/system/bin/sh
# ============================================================
# Hr-Optimizer - customize.sh
# Interactive customization entry point (on-device).
# Clean choice box, countdown, OEM detection, Vol+ / Vol-
# prompts with 30s timeout via getevent. Default on timeout
# is Vol- (abort: install without applying tweaks now).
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

# Optional ANSI colors only when stdout is a terminal.
if [ -t 1 ]; then
  C_BOX='\033[38;5;39m'
  C_TTL='\033[1;97m'
  C_OK='\033[1;32m'
  C_NO='\033[1;31m'
  C_DIM='\033[2;37m'
  C_RST='\033[0m'
else
  C_BOX=''; C_TTL=''; C_OK=''; C_NO=''; C_DIM=''; C_RST=''
fi

_banner() {
  _bver="$(grep '^version=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2)"
  [ -n "$_bver" ] || _bver="v?"
  printf '\n'
  printf "${C_BOX}  +==========================================================+${C_RST}\n"
  printf "${C_BOX}  |${C_RST}               ${C_TTL}H R - O P T I M I Z E R${C_RST}                    ${C_BOX}|${C_RST}\n"
  printf "${C_BOX}  |${C_RST}       ${C_DIM}Configuracao da instalacao - %-10s${C_RST}            ${C_BOX}|${C_RST}\n" "$_bver"
  printf "${C_BOX}  +==========================================================+${C_RST}\n"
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
  printf '[%s]' "$_pb_bar"
}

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
      _vk_bar="$(progress_bar $((_vk_left * 100 / _vk_secs)))"
      printf "\r${C_DIM}  Tempo restante: %2ds  %s${C_RST}" "$_vk_left" "$_vk_bar"
    fi
    sleep 1
    _vk_i=$((_vk_i + 1))
  done
  if [ -n "$_vk_pid" ]; then
    kill "$_vk_pid" 2>/dev/null
  fi
  rm -f "$_vk_file" 2>/dev/null
  if [ "$_vk_tty" = "1" ]; then
    printf "\r%80s\r" ""
  fi
  [ -n "$VOL_KEY" ]
}

_banner

_oem_label="${OEM_NAME:-${OEM_FAMILY:-unknown}}"
_oem_ui="${OEM_UI:-unknown}"
_oem_key="${OEM_KEY:-unknown}"
_profile_now="$(cfg_get profile balanced)"

printf '\n'
printf '     %-11s : %s\n' "OEM" "$_oem_label"
printf '     %-11s : %s\n' "Interface" "$_oem_ui"
printf '     %-11s : %s\n' "Family/Key" "${OEM_FAMILY:-unknown} / $_oem_key"
printf '     %-11s : %s\n' "Perfil base" "$_profile_now"
printf '     %-11s : %s\n' "Dados" "$HR_DATA"
printf '\n'
printf "${C_BOX}  +----------------------------------------------------------+${C_RST}\n"
printf "${C_BOX}  |${C_RST}                    ${C_TTL}ESCOLHA UMA OPCAO${C_RST}                     ${C_BOX}|${C_RST}\n"
printf "${C_BOX}  +----------------------------------------------------------+${C_RST}\n"
printf "${C_BOX}  |${C_RST}                                                          ${C_BOX}|${C_RST}\n"
printf "${C_BOX}  |${C_RST}   ${C_OK}[ VOL + ]${C_RST}  Continuar e aplicar o perfil balanced       ${C_BOX}|${C_RST}\n"
printf "${C_BOX}  |${C_RST}   ${C_DIM}           (otimiza CPU, VM, I/O e ajustes do OEM)${C_RST}     ${C_BOX}|${C_RST}\n"
printf "${C_BOX}  |${C_RST}                                                          ${C_BOX}|${C_RST}\n"
printf "${C_BOX}  |${C_RST}   ${C_NO}[ VOL - ]${C_RST}  Abortar (nao alterar nada agora)            ${C_BOX}|${C_RST}\n"
printf "${C_BOX}  |${C_RST}   ${C_DIM}           (o modulo fica instalado, sem ajustes)${C_RST}      ${C_BOX}|${C_RST}\n"
printf "${C_BOX}  |${C_RST}                                                          ${C_BOX}|${C_RST}\n"
printf "${C_BOX}  +----------------------------------------------------------+${C_RST}\n"
printf "     ${C_DIM}Tempo: 30s  |  Padrao se acabar: ${C_NO}VOL- (abortar)${C_DIM}${C_RST}\n"
printf '\n'

hr_log INFO "OEM detectado: family=${OEM_FAMILY:-unknown} key=${OEM_KEY:-unknown} ui=${OEM_UI:-unknown} name=${OEM_NAME:-unknown}"

if [ -t 1 ]; then
  vol_key_wait
else
  echo "  Aguardando Vol+ ou Vol- por ate 30s..."
  vol_key_wait
fi

_do_apply=0
case "$VOL_KEY" in
  UP)
    _do_apply=1
    hr_log INFO "Escolha: VOL+ (continuar e aplicar perfil balanced)"
    printf "  ${C_OK}>> Escolha: VOL+  Continuar e aplicar o perfil balanced${C_RST}\n"
    ;;
  DOWN)
    hr_log INFO "Escolha: VOL- (abortar)"
    printf "  ${C_NO}>> Escolha: VOL-  Abortar (nada foi alterado)${C_RST}\n"
    ;;
  *)
    hr_log WARN "Tempo esgotado (30s): padrao VOL- (abortar)"
    printf "  ${C_NO}>> Tempo esgotado (30s): padrao VOL-  Abortar (nada foi alterado)${C_RST}\n"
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
