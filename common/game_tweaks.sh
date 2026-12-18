#!/system/bin/sh
# ============================================================
# Hr-Optimizer - common/game_tweaks.sh
# Game detection, manual game list, refresh rate control,
# touch tuning, cmd game mode, AOT compilation and reversible
# Overdrive game sessions (with whitelist protection).
# ============================================================

gt_rates_file() {
  printf '%s' "$HR_DATA/rates.txt"
}

gt_refresh_rates() {
  mkdir -p "$HR_DATA" 2>/dev/null
  _grr_out="$HR_DATA/rates.txt"
  : > "$_grr_out" 2>/dev/null
  {
    dumpsys display 2>/dev/null
    dumpsys SurfaceFlinger 2>/dev/null
  } | grep -oE 'fps=[0-9]+' 2>/dev/null | cut -d= -f2 | sort -nu > "$_grr_out" 2>/dev/null
  if [ ! -s "$_grr_out" ]; then
    # Fallback: refresh rate hints from settings or props
    _grr_p="$(settings get system peak_refresh_rate 2>/dev/null)"
    case "$_grr_p" in ''|null|*[!0-9.]*) ;; *) printf '%s\n' "${_grr_p%%.*}" >> "$_grr_out" ;; esac
  fi
}

gt_list_rates() {
  gt_refresh_rates
  tr '\n' ' ' < "$HR_DATA/rates.txt" 2>/dev/null | sed 's/ *$//'
}

gt_set_refresh() {
  _gsr_mode="$1"
  gt_refresh_rates
  _gsr_rates="$(tr '\n' ' ' < "$HR_DATA/rates.txt" 2>/dev/null)"
  backup_setting system peak_refresh_rate
  backup_setting system min_refresh_rate
  backup_setting system user_refresh_rate

  case "$_gsr_mode" in
    auto|off)
      clear_setting system peak_refresh_rate
      clear_setting system min_refresh_rate
      clear_setting system user_refresh_rate
      cfg_set refresh_mode auto
      hr_log INFO "refresh rate: modo automático restaurado"
      return 0 ;;
  esac

  _gsr_target=""
  if [ "$_gsr_mode" = "max" ]; then
    for _gsr_r in $_gsr_rates; do
      _gsr_target="$_gsr_r"
    done
    [ -n "$_gsr_target" ] || _gsr_target=120
  else
    case "$_gsr_mode" in
      ''|*[!0-9]*) hr_log WARN "gt_set_refresh: taxa inválida '$_gsr_mode'"; return 1 ;;
    esac
    _gsr_target="$_gsr_mode"
    if [ -n "$_gsr_rates" ]; then
      _gsr_found=0
      for _gsr_r in $_gsr_rates; do
        [ "$_gsr_r" = "$_gsr_target" ] && _gsr_found=1
      done
      if [ "$_gsr_found" = "0" ]; then
        hr_log WARN "refresh ${_gsr_target}Hz não listado pelo painel [$_gsr_rates]; aplicando via settings com fallback"
      fi
    else
      hr_log WARN "refresh: modos do painel não expostos (dumpsys restrito); aplicando via settings"
    fi
  fi

  set_setting system peak_refresh_rate "$_gsr_target"
  set_setting system min_refresh_rate "$_gsr_target"
  set_setting system user_refresh_rate "$_gsr_target"
  cfg_set refresh_mode "$_gsr_mode"
  hr_log INFO "refresh rate solicitado: ${_gsr_target}Hz (modo=$_gsr_mode)"
  return 0
}

gt_touch() {
  _gtt_on="$1"
  case "$_gtt_on" in
    on) _gtt_val=1 ;;
    off) _gtt_val=0 ;;
    *) hr_log WARN "gt_touch: argumento inválido $_gtt_on"; return 1 ;;
  esac
  _gtt_hits=0
  for _gtt_base in \
    /sys/class/touch \
    /sys/class/touchscreen \
    /sys/devices/virtual/touch \
    /sys/devices/platform/soc/*/touchscreen \
    /sys/devices/platform/soc/*/tp; do
    [ -d "$_gtt_base" ] || continue
    for _gtt_f in $(find "$_gtt_base" -maxdepth 4 -type f \( -name 'glove*' -o -name '*game_mode*' -o -name '*touch_boost*' -o -name 'edge_limit' \) 2>/dev/null); do
      [ -e "$_gtt_f" ] || continue
      if [ "$_gtt_val" = "1" ]; then
        [ -w "$_gtt_f" ] || continue
        backup_node "$_gtt_f" "$HR_IO_BACKUP/touch_$(printf '%s' "$_gtt_f" | tr '/' '_')"
        safe_write "$_gtt_f" "1" && _gtt_hits=$((_gtt_hits + 1))
      else
        _gtt_bf="$HR_IO_BACKUP/touch_$(printf '%s' "$_gtt_f" | tr '/' '_')"
        if [ -f "$_gtt_bf" ]; then
          _gtt_orig="$(cat "$_gtt_bf" 2>/dev/null | tr -d '\r\n')"
          [ -n "$_gtt_orig" ] && safe_write "$_gtt_f" "$_gtt_orig" && _gtt_hits=$((_gtt_hits + 1))
          rm -f "$_gtt_bf" 2>/dev/null
        else
          safe_write "$_gtt_f" "0" && _gtt_hits=$((_gtt_hits + 1))
        fi
      fi
    done
  done
  cfg_set touch_tweak "$_gtt_on"
  hr_log INFO "touch tweak=$_gtt_on (nós sysfs ajustados: $_gtt_hits)"
  return 0
}

gt_aot_compile() {
  _gac_p="$1"
  [ -n "$_gac_p" ] || return 1
  for _gac_mode in speed-profile speed quicken; do
    if [ "$DRY_RUN" = "1" ]; then
      hr_log DRY "cmd package compile -m $_gac_mode -f $_gac_p"
      continue
    fi
    if cmd package compile -m "$_gac_mode" -f "$_gac_p" >/dev/null 2>&1; then
      hr_log INFO "AOT $_gac_p concluído (mode=$_gac_mode)"
      return 0
    fi
  done
  hr_log WARN "AOT $_gac_p falhou em todos os modos"
  return 1
}

gt_game_mode() {
  _ggm_p="$1"
  _ggm_mode="$2"
  [ -n "$_ggm_p" ] || return 1
  if [ "$DRY_RUN" = "1" ]; then
    hr_log DRY "cmd game mode $_ggm_mode $_ggm_p"
    return 0
  fi
  if cmd game mode "$_ggm_mode" "$_ggm_p" >/dev/null 2>&1; then
    hr_log INFO "game mode $_ggm_mode $_ggm_p (ok)"
    return 0
  fi
  if cmd game mode --user 0 "$_ggm_mode" "$_ggm_p" >/dev/null 2>&1; then
    hr_log INFO "game mode $_ggm_mode $_ggm_p (ok, --user 0)"
    return 0
  fi
  hr_log WARN "cmd game mode indisponível ou bloqueado pela OEM para $_ggm_p"
  return 1
}

gt_detect_games() {
  pm_refresh_cache
  _gdg_f="$HR_DATA/games_detected.txt"
  : > "$_gdg_f" 2>/dev/null
  while IFS= read -r _gdg_p; do
    [ -n "$_gdg_p" ] || continue
    if dumpsys package "$_gdg_p" 2>/dev/null | grep -qiE "isGame=true|android\.intent\.category\.GAME|FLAG_IS_GAME"; then
      printf '%s\n' "$_gdg_p" >> "$_gdg_f"
    fi
  done < "$HR_DATA/pkgs_user.txt"
  sort -u -o "$_gdg_f" "$_gdg_f" 2>/dev/null
}

gt_valid_pkg_name() {
  case "$1" in
    ''|*[!A-Za-z0-9._]*) return 1 ;;
  esac
  printf '%s' "$1" | grep -qE '^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$'
}

gt_manual_add() {
  _gma_p="$1"
  if ! gt_valid_pkg_name "$_gma_p"; then
    hr_log WARN "gt_manual_add: nome de pacote inválido '$_gma_p'"
    return 1
  fi
  mkdir -p "$HR_DATA" 2>/dev/null
  grep -Fqx "$_gma_p" "$HR_DATA/games_manual.txt" 2>/dev/null || printf '%s\n' "$_gma_p" >> "$HR_DATA/games_manual.txt"
  hr_log INFO "jogo adicionado manualmente: $_gma_p"
  return 0
}

gt_manual_remove() {
  _gmr_p="$1"
  [ -n "$_gmr_p" ] || return 1
  if [ -f "$HR_DATA/games_manual.txt" ] && grep -Fqx "$_gmr_p" "$HR_DATA/games_manual.txt" 2>/dev/null; then
    grep -Fxv "$_gmr_p" "$HR_DATA/games_manual.txt" > "$HR_DATA/games_manual.tmp" 2>/dev/null
    mv "$HR_DATA/games_manual.tmp" "$HR_DATA/games_manual.txt" 2>/dev/null
    hr_log INFO "jogo removido da lista manual: $_gmr_p"
  fi
  return 0
}

gt_game_start() {
  _ggs_p="$1"
  if ! gt_valid_pkg_name "$_ggs_p"; then
    hr_log WARN "gt_game_start: pacote inválido '$_ggs_p'"
    return 1
  fi
  if [ "$DRY_RUN" != "1" ] && ! pkg_installed "$_ggs_p"; then
    hr_log WARN "gt_game_start: $_ggs_p não está instalado"
    return 1
  fi
  hr_log INFO "== sessão de jogo iniciada: $_ggs_p =="
  printf '%s\n' "$_ggs_p" > "$HR_DATA/active_game.txt" 2>/dev/null
  hr_whitelist_add "$_ggs_p"
  source_oem_profiles_if_needed
  apply_profile overdrive
  gt_game_mode "$_ggs_p" performance
  gt_set_refresh max
  gt_touch on
  cfg_set game_session "$_ggs_p"

  # AOT compile runs in the background so the game opens quickly.
  ( gt_aot_compile "$_ggs_p" >/dev/null 2>&1 ) &

  if [ "$DRY_RUN" = "1" ]; then
    hr_log DRY "monkey -p $_ggs_p -c android.intent.category.LAUNCHER 1"
  else
    if ! monkey -p "$_ggs_p" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; then
      _ggs_comp="$(cmd package resolve-activity --brief "$_ggs_p" 2>/dev/null | tail -n 1)"
      if [ -n "$_ggs_comp" ]; then
        am start -n "$_ggs_comp" >/dev/null 2>&1 || hr_log WARN "não foi possível abrir $_ggs_p"
      else
        hr_log WARN "não foi possível abrir $_ggs_p (launcher activity não resolvida)"
      fi
    fi
  fi
  return 0
}

gt_game_stop() {
  _ggt_p="$(cat "$HR_DATA/active_game.txt" 2>/dev/null)"
  [ -n "$_ggt_p" ] || _ggt_p="$(cfg_get game_session '')"
  if [ -n "$_ggt_p" ]; then
    gt_game_mode "$_ggt_p" standard
    hr_whitelist_remove "$_ggt_p"
    hr_log INFO "sessão de jogo encerrada: $_ggt_p"
  fi
  rm -f "$HR_DATA/active_game.txt" 2>/dev/null
  cfg_set game_session ''
  gt_set_refresh auto
  gt_touch off
  source_oem_profiles_if_needed
  _ggt_back="$(cfg_get boot_profile balanced)"
  case "$_ggt_back" in
    economy|balanced|performance) ;;
    *) _ggt_back="balanced" ;;
  esac
  apply_profile "$_ggt_back"
  return 0
}

source_oem_profiles_if_needed() {
  if ! command -v apply_profile >/dev/null 2>&1; then
    if [ -f "$HR_MODDIR/common/oem_profiles.sh" ]; then
      . "$HR_MODDIR/common/oem_profiles.sh"
    elif [ -f "$(dirname "$0")/oem_profiles.sh" ]; then
      . "$(dirname "$0")/oem_profiles.sh"
    fi
  fi
}
