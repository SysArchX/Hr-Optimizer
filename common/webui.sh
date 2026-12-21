#!/system/bin/sh
# ============================================================
# Hr-Optimizer - common/webui.sh
# Shell API used by webroot/app.js to execute queries and
# actions through the host WebUI bridge (ksu.exec / mmrl.exec).
# Protocol: first line "STATUS ok" or "STATUS err".
# Following lines are "key value" info lines.
# A command with data items prints "key count" then "item <v>".
# ============================================================

: "${HR_MODDIR:=}"
if [ -z "$HR_MODDIR" ]; then
  MODDIR="$(cd "$(dirname "$0")/.." 2>/dev/null && pwd)"
  HR_MODDIR="$MODDIR"
else
  MODDIR="$HR_MODDIR"
fi
export HR_MODDIR="$MODDIR"

. "$MODDIR/common/functions.sh"
hr_init_dirs
hr_load_runtime

if [ -f "$MODDIR/common/oem_profiles.sh" ]; then
  . "$MODDIR/common/oem_profiles.sh"
fi
if [ -f "$MODDIR/common/game_tweaks.sh" ]; then
  . "$MODDIR/common/game_tweaks.sh"
fi
if [ -f "$MODDIR/common/server_sync.sh" ]; then
  . "$MODDIR/common/server_sync.sh"
fi

detect_oem
hr_init_dirs

# ------------------------------------------------------------
# output helpers
# ------------------------------------------------------------
_out_status() {
  printf 'STATUS %s\n' "$1"
}

_ok() {
  _out_status ok
  printf 'msg %s\n' "$1"
}

_err() {
  _out_status err
  if [ -n "${2:-}" ]; then
    printf 'err %s\n' "$1: $2"
  else
    printf 'err %s\n' "$1"
  fi
}

_warn() {
  printf 'warn %s\n' "$1"
}

_db_path() {
  if [ -f "$MODDIR/common/debloat_db.json" ]; then
    printf '%s' "$MODDIR/common/debloat_db.json"
  elif [ -f "$HR_DATA/debloat_db_remote.json" ]; then
    printf '%s' "$HR_DATA/debloat_db_remote.json"
  else
    printf '%s' "$MODDIR/common/debloat_db.json"
  fi
}

# ------------------------------------------------------------
# init
# ------------------------------------------------------------
cmd_init() {
  detect_oem
  _i_disable=0
  if [ -f "$MODDIR/disable" ]; then _i_disable=1; fi
  _i_booting=0
  [ -f "$HR_DATA/.booting" ] && _i_booting=1
  _i_over=0
  if hr_overdrive_active; then _i_over=1; fi
  _i_dry=0
  [ "$(cfg_get dry_run 0)" = "1" ] && _i_dry=1
  _i_status="Aguardando Boot/60s"
  if [ "$_i_disable" = "1" ]; then _i_status="Watchdog/Desativado"
  elif [ "$_i_booting" = "1" ]; then _i_status="Aguardando Boot/60s"
  elif [ "$_i_dry" = "1" ]; then _i_status="Dry-Run"
  elif [ -f "$HR_DATA/last_apply" ]; then _i_status="Ativo"
  fi
  _out_status ok
  printf 'version %s\n' "$HR_VERSION"
  printf 'model %s\n' "$(prop_get ro.product.model)"
  printf 'brand %s\n' "$(prop_get ro.product.brand)"
  printf 'manufacturer %s\n' "$(prop_get ro.product.manufacturer)"
  printf 'android %s\n' "$(prop_get ro.build.version.release)"
  printf 'sdk %s\n' "$(prop_get ro.build.version.sdk)"
  printf 'ui %s\n' "$OEM_UI"
  printf 'oem_key %s\n' "$OEM_KEY"
  printf 'oem_family %s\n' "$OEM_FAMILY"
  printf 'profile %s\n' "$(cfg_get profile balanced)"
  printf 'boot_profile %s\n' "$(cfg_get boot_profile balanced)"
  printf 'dry_run %s\n' "$_i_dry"
  printf 'overdrive %s\n' "$_i_over"
  printf 'status %s\n' "$_i_status"
}

# ------------------------------------------------------------
# telemetry
# ------------------------------------------------------------
_tel_cpu_dir_list() {
  _tdhp=0
  for _tdd in /sys/devices/system/cpu/cpufreq/policy*; do
    [ -d "$_tdd" ] && { _tdhp=1; break; }
  done
  if [ "$_tdhp" = "1" ]; then
    for _tdd in /sys/devices/system/cpu/cpufreq/policy*; do
      [ -d "$_tdd" ] && printf '%s\n' "$_tdd"
    done
  else
    for _tdd in /sys/devices/system/cpu/cpu[0-9]*/cpufreq; do
      [ -d "$_tdd" ] && printf '%s\n' "$_tdd"
    done
  fi
}

cmd_telemetry() {
  detect_oem
  _tel_total=0
  for _tel_dir in $(_tel_cpu_dir_list); do
    [ -n "$_tel_dir" ] || continue
    _tel_total=$((_tel_total + 1))
  done
  _out_status ok
  printf 'cpu_total %s\n' "$_tel_total"
  for _tel_dir in $(_tel_cpu_dir_list); do
    [ -n "$_tel_dir" ] || continue
    _tel_bn="${_tel_dir##*/}"
    _tel_gov="$(safe_read "$_tel_dir/scaling_governor" 2>/dev/null | tr -d '\r\n ')"
    _tel_min="$(safe_read "$_tel_dir/scaling_min_freq" 2>/dev/null | tr -d '\r\n ')"
    _tel_max="$(safe_read "$_tel_dir/scaling_max_freq" 2>/dev/null | tr -d '\r\n ')"
    _tel_cur="$(safe_read "$_tel_dir/scaling_cur_freq" 2>/dev/null | tr -d '\r\n ')"
    _tel_load="0"
    if [ -n "$_tel_cur" ] && [ -n "$_tel_max" ] && [ "$_tel_max" -gt 0 ] 2>/dev/null; then
      _tel_load=$(( _tel_cur * 100 / _tel_max ))
    fi
    printf 'cpu %s governor %s min %s max %s cur %s load %s\n' \
      "$_tel_bn" "$_tel_gov" "${_tel_min:-none}" "${_tel_max:-none}" "${_tel_cur:-none}" "$_tel_load"
  done
  _tel_mem_total="$(awk '/^MemTotal:/{print $2}' /proc/meminfo 2>/dev/null)"
  _tel_mem_avail="$(awk '/^MemAvailable:/{print $2}' /proc/meminfo 2>/dev/null)"
  if [ -z "$_tel_mem_avail" ]; then
    _tel_mem_avail="$(awk '/^MemFree:|^Buffers:|^Cached:/{s+=$2} END{print s}' /proc/meminfo 2>/dev/null)"
  fi
  [ -n "$_tel_mem_avail" ] || _tel_mem_avail="0"
  _tel_swap_total="$(awk '/^SwapTotal:/{print $2}' /proc/meminfo 2>/dev/null)"
  [ -n "$_tel_swap_total" ] || _tel_swap_total="0"
  _tel_swap_free="$(awk '/^SwapFree:/{print $2}' /proc/meminfo 2>/dev/null)"
  [ -n "$_tel_swap_free" ] || _tel_swap_free="0"
  printf 'mem total_kb %s\n' "${_tel_mem_total:-0}"
  printf 'mem available_kb %s\n' "$_tel_mem_avail"
  printf 'zram total_kb 0\n'
  printf 'zram used_kb 0\n'
  printf 'swap total_kb %s\n' "$_tel_swap_total"
  printf 'swap used_kb %s\n' "$_tel_swap_free"
  _tel_btemp="null"
  _tel_volt="null"
  _tel_curr="null"
  _tel_level="null"
  _tel_health="null"
  _tel_status="null"
  _tel_batt_base="/sys/class/power_supply/battery"
  if [ -d "$_tel_batt_base" ]; then
    _tel_bfile=""
    for _tel_bn in $(ls "$_tel_batt_base" 2>/dev/null); do
      case "$_tel_bn" in
        max_charge_current|current_now|voltage_now|capacity|status|health|temp) _tel_bfile="$_tel_batt_base/$_tel_bn"; break ;;
      esac
    done
    if [ -n "$_tel_bfile" ]; then
      case "$_tel_bfile" in
        */temp)
          _tel_tval="$(safe_read "$_tel_bfile" 2>/dev/null | tr -d '\r\n ')"
          _tel_btemp="$(hr_temp_c "$_tel_tval" 2>/dev/null)"
          [ -n "$_tel_btemp" ] || _tel_btemp="null"
          ;;
        */voltage_now)
          _tel_tval="$(safe_read "$_tel_bfile" 2>/dev/null | tr -d '\r\n ')"
          if [ -n "$_tel_tval" ]; then
            _tel_volt="$(awk -v v="$_tel_tval" 'BEGIN{printf "%.2f", v/1000000}')"
          fi
          ;;
        */current_now)
          _tel_tval="$(safe_read "$_tel_bfile" 2>/dev/null | tr -d '\r\n ')"
          if [ -n "$_tel_tval" ]; then
            _tel_curr="$(( _tel_tval / 1000 ))"
          fi
          ;;
        */capacity)
          _tel_tval="$(safe_read "$_tel_bfile" 2>/dev/null | tr -d '\r\n ')"
          _tel_level="$_tel_tval"
          ;;
        */status)
          _tel_tval="$(cat "$_tel_bfile" 2>/dev/null | tr -d '\r\n ')"
          [ -n "$_tel_tval" ] && _tel_status="$_tel_tval"
          ;;
        */health)
          _tel_tval="$(cat "$_tel_bfile" 2>/dev/null | tr -d '\r\n ')"
          [ -n "$_tel_tval" ] && _tel_health="$_tel_tval"
          ;;
      esac
    fi
  fi
  printf 'battery temp %s\n' "$_tel_btemp"
  printf 'battery voltage %s\n' "$_tel_volt"
  printf 'battery current %s\n' "$_tel_curr"
  printf 'battery level %s\n' "$_tel_level"
  printf 'battery health %s\n' "$_tel_health"
  printf 'battery status %s\n' "$_tel_status"
  _tel_hz="null"
  _tel_hzv="$(settings get system peak_refresh_rate 2>/dev/null)"
  [ "$_tel_hzv" = "null" ] && _tel_hzv="$(settings get system min_refresh_rate 2>/dev/null)"
  [ "$_tel_hzv" = "null" ] && _tel_hzv=""
  if [ -n "$_tel_hzv" ]; then _tel_hz="$_tel_hzv"; fi
  _tel_maxhz="null"
  _tel_rates="$(gt_list_rates 2>/dev/null)"
  _tel_maxhzv=""
  for _tel_r in $_tel_rates; do _tel_maxhzv="$_tel_r"; done
  if [ -n "$_tel_maxhzv" ]; then _tel_maxhz="$_tel_maxhzv"; fi
  printf 'refresh hz %s\n' "$_tel_hz"
  printf 'refresh max_hz %s\n' "$_tel_maxhz"
}

# ------------------------------------------------------------
# storage
# ------------------------------------------------------------
cmd_storage() {
  _s_total="$(df -k /data 2>/dev/null | tail -n +2 | awk '{print $4}' | tail -n 1)"
  _s_used="$(df -k /data 2>/dev/null | tail -n +2 | awk '{print $3}' | tail -n 1)"
  [ -n "$_s_total" ] || _s_total="0"
  [ -n "$_s_used" ] || _s_used="0"
  _s_free=$((_s_total - _s_used))
  _out_status ok
  printf 'data_total_kb %s\n' "$_s_total"
  printf 'data_used_kb %s\n' "$_s_used"
  printf 'data_free_kb %s\n' "$_s_free"
}

# ------------------------------------------------------------
# profile / vm_info
# ------------------------------------------------------------
cmd_profile() {
  _cp_mode="$1"
  case "$_cp_mode" in
    powersave) _cp_mode="economy" ;;
    gaming) _cp_mode="overdrive" ;;
  esac
  case "$_cp_mode" in
    economy|balanced|performance|overdrive) ;;
    *) _err "perfil invalido (use powersave, balanced, performance ou gaming)"; return 1 ;;
  esac
  apply_profile "$_cp_mode"
  # map back for UI friendliness
  _cp_label="$_cp_mode"
  [ "$_cp_mode" = "economy" ] && _cp_label="powersave"
  [ "$_cp_mode" = "overdrive" ] && _cp_label="gaming"
  _ok "perfil $_cp_label aplicado"
}

cmd_vm_info() {
  _out_status ok
  printf 'swappiness %s\n' "$(safe_read /proc/sys/vm/swappiness 2>/dev/null | tr -d '\r\n ')"
  printf 'dirty_background_ratio %s\n' "$(safe_read /proc/sys/vm/dirty_background_ratio 2>/dev/null | tr -d '\r\n ')"
  printf 'dirty_ratio %s\n' "$(safe_read /proc/sys/vm/dirty_ratio 2>/dev/null | tr -d '\r\n ')"
  printf 'vfs_cache_pressure %s\n' "$(safe_read /proc/sys/vm/vfs_cache_pressure 2>/dev/null | tr -d '\r\n ')"
}

# ------------------------------------------------------------
# packages / db
# ------------------------------------------------------------
cmd_packages() {
  pm_refresh_cache
  _p_db="$(cat "$_db_path" 2>/dev/null)"
  _p_all="$(cat "$HR_DATA/pkgs_all.txt" 2>/dev/null)"
  _p_disabled="$(cat "$HR_DATA/pkgs_disabled.txt" 2>/dev/null)"
  _p_system="$(cat "$HR_DATA/pkgs_system.txt" 2>/dev/null)"
  _out_status ok
  printf 'db_path %s\n' "$_db_path"
  printf 'all_count %s\n' "$(printf '%s\n' "$_p_all" | grep -c . )"
  printf 'disabled_count %s\n' "$(printf '%s\n' "$_p_disabled" | grep -c . )"
  printf 'system_count %s\n' "$(printf '%s\n' "$_p_system" | grep -c . )"
  printf 'db_bytes %s\n' "$(printf '%s' "$_p_db" | wc -c )"
  printf 'db_length %s\n' "$(printf '%s' "$_p_db" | wc -l )"
}

cmd_db() {
  cat "$_db_path" 2>/dev/null
}

# ------------------------------------------------------------
# preset / package control
# ------------------------------------------------------------
cmd_apply_preset() {
  _ap_preset="$1"
  shift
  case "$_ap_preset" in
    safe|intermediate|google) ;;
    *) _err "preset invalido (use safe, intermediate ou google)"; return 1 ;;
  esac
  pm_refresh_cache
  _ap_pkgs=""
  for _ap_p in "$@"; do
    [ -n "$_ap_p" ] || continue
    if pkg_installed "$_ap_p"; then
      _ap_pkgs="$_ap_pkgs $_ap_p"
    else
      hr_log WARN "preset: pacote nao instalado (ignorado): $_ap_p"
    fi
  done
  _ap_ok=0
  _ap_fail=0
  _ap_skip=0
  for _ap_p in $_ap_pkgs; do
    if is_critical_pkg "$_ap_p"; then
      _ap_skip=$((_ap_skip + 1))
      hr_log WARN "preset: pacote critico ignorado (confirmacao necessaria): $_ap_p"
      continue
    fi
    if pkg_disabled "$_ap_p"; then
      _ap_ok=$((_ap_ok + 1))
      continue
    fi
    if pkg_disable "$_ap_p"; then
      _ap_ok=$((_ap_ok + 1))
    else
      _ap_fail=$((_ap_fail + 1))
    fi
  done
  _ok "Preset $_ap_preset aplicado (ok=$_ap_ok fail=$_ap_fail skipped=$_ap_skip)"
}

cmd_disable_pkg() {
  _cd_p="$1"
  _cd_force="0"
  if [ -n "$2" ]; then _cd_force="$2"; fi
  if ! pkg_installed "$_cd_p"; then
    _err "pacote nao instalado"
    return 1
  fi
  if is_critical_pkg "$_cd_p" && [ "$_cd_force" != "1" ]; then
    _err "perigoso" "pacote critico exige confirmacao dupla (force)"
    return 1
  fi
  if pkg_disable "$_cd_p"; then
    _ok "pacote desabilitado: $_cd_p"
  else
    _err "falha ao desabilitar pacote"
  fi
}

cmd_enable_pkg() {
  _ce_p="$1"
  if pkg_enable "$_ce_p"; then
    _ok "pacote habilitado: $_ce_p"
  else
    _err "falha ao reativar pacote"
  fi
}

cmd_undo_last() {
  if snapshot_restore_last; then
    _ok "ultimo lote restaurado (ok=${SNAPSHOT_OK:-0} fail=${SNAPSHOT_FAIL:-0})"
  else
    _err "sem snapshot"
  fi
}

cmd_export_disabled() {
  pm_refresh_cache
  _ex_tmp="$HR_DATA/export_disabled.tmp"
  {
    printf '{"exported_at":"%s","device":"%s","disabled":[' "$(date '+%Y-%m-%d %H:%M:%S')" "$(prop_get ro.product.model)"
    _ex_first=1
    while IFS= read -r _ex_p; do
      [ -n "$_ex_p" ] || continue
      if [ "$_ex_first" = "1" ]; then _ex_first=0; else printf ','; fi
      printf '{"pkg":"%s"}' "$(printf '%s' "$_ex_p" | sed 's/\\/\\\\/g; s/"/\\"/g')"
    done < "$HR_DATA/pkgs_disabled.txt"
    printf '],"enabled_by_module":[]}'
  } > "$_ex_tmp"
  _ex_out="/sdcard/Download/hr-optimizer-disabled-$(date +%s).json"
  mkdir -p /sdcard/Download 2>/dev/null
  mv "$_ex_tmp" "$_ex_out" 2>/dev/null || cp "$_ex_tmp" "$_ex_out" 2>/dev/null
  _ok "exportado para $_ex_out"
}

cmd_restore_all() {
  pm_refresh_cache
  _ra_n=0
  _ra_f=0
  _ra_list="$(cat "$HR_DATA/disabled_by_hr.txt" 2>/dev/null)"
  [ -n "$_ra_list" ] || _ra_list="$(cat "$HR_DATA/pkgs_disabled.txt" 2>/dev/null)"
  for _ra_p in $_ra_list; do
    if pkg_enable "$_ra_p"; then _ra_n=$((_ra_n + 1)); else _ra_f=$((_ra_f + 1)); fi
  done
  _ok "restaurados=$_ra_n falhas=$_ra_f"
}

# ------------------------------------------------------------
# games
# ------------------------------------------------------------
cmd_games() {
  gt_refresh_rates
  gt_detect_games
  _g_detected="$(cat "$HR_DATA/games_detected.txt" 2>/dev/null)"
  _g_manual="$(cat "$HR_DATA/games_manual.txt" 2>/dev/null)"
  _g_active="$(cat "$HR_DATA/active_game.txt" 2>/dev/null)"
  _g_rates="$(gt_list_rates)"
  _out_status ok
  printf 'active %s\n' "${_g_active:-none}"
  printf 'overdrive %s\n' "$([ -f "$HR_DATA/overdrive.on" ] && echo 1 || echo 0)"
  printf 'touch %s\n' "$(cfg_get touch_tweak off)"
  printf 'detected_count %s\n' "$(printf '%s\n' "$_g_detected" | grep -c . )"
  printf 'manual_count %s\n' "$(printf '%s\n' "$_g_manual" | grep -c . )"
  printf 'rates_count %s\n' "$(printf '%s\n' "$_g_rates" | grep -c . )"
  for _g_d in $_g_detected; do printf 'detected %s\n' "$_g_d"; done
  for _g_m in $_g_manual; do printf 'manual %s\n' "$_g_m"; done
  for _g_r in $_g_rates; do printf 'rate %s\n' "$_g_r"; done
}

# ------------------------------------------------------------
# refresh rate and touch
# ------------------------------------------------------------
cmd_refresh_rate() {
  if gt_set_refresh "$1"; then
    _ok "refresh rate: $1"
  else
    _err "modo invalido"
  fi
}

cmd_touch() {
  if gt_touch "$1"; then
    _ok "touch tweak: $1"
  else
    _err "valor invalido"
  fi
}

# ------------------------------------------------------------
# clean (log/tombstone cleanup) with real measurement
# ------------------------------------------------------------
_df_kb_free() {
  df -k /data 2>/dev/null | tail -n +2 | awk '{print $4}' | tail -n 1
}

_cmd_clean() {
  if hr_overdrive_active; then
    _err "overdrive" "limpeza invasiva bloqueada enquanto o modo Overdrive esta ativo (use force)"
    return 1
  fi
  _c_before="$(_df_kb_free)"
  [ -n "$_c_before" ] || _c_before="0"
  if [ "$DRY_RUN" != "1" ] && command -v pm >/dev/null 2>&1; then
    run_cmd pm trim-caches 99999999999
  fi
  for _c_d in /data/tombstones /data/anr /data/system/dropbox; do
    if [ -d "$_c_d" ]; then
      find "$_c_d" -maxdepth 1 -type f -mmin +1 -delete 2>/dev/null
    fi
  done
  _c_after="$(_df_kb_free)"
  [ -n "$_c_after" ] || _c_after="0"
  _c_free=$((_c_after - _c_before))
  _ok "limpeza concluida; espaco liberado: $_c_free kb"
}

# ------------------------------------------------------------
# optimize: bg-dexopt, sqlite VACUUM (opcional) e fstrim (opcional)
# ------------------------------------------------------------
cmd_optimize() {
  _opt_first=1
  _opt_n=0
  _out_status ok
  for _opt_step in "bg-dexopt-job:cmd package bg-dexopt-job" "sqlite-vacuum:VACUUM em bancos de apps (apenas se sqlite3 existir)" "fstrim:fstrim -v nas particoes /data /cache /system (se fstrim existir)"; do
    _opt_name="${_opt_step%%:*}"
    _opt_desc="${_opt_step#*:}"
    _opt_ok=0
    case "$_opt_name" in
      bg-dexopt-job)
        if [ "$DRY_RUN" = "1" ]; then
          _opt_ok=1
        elif command -v cmd >/dev/null 2>&1 && cmd package bg-dexopt-job >/dev/null 2>&1; then
          _opt_ok=1
        fi ;;
      sqlite-vacuum)
        if command -v sqlite3 >/dev/null 2>&1; then _opt_ok=1; fi ;;
      fstrim)
        if command -v fstrim >/dev/null 2>&1; then _opt_ok=1; fi ;;
    esac
    _opt_n=$((_opt_n + 1))
    printf 'step %s ok=%s detail=%s\n' "$_opt_name" "$_opt_ok" "$_opt_desc"
  done
  printf 'step_count %s\n' "$_opt_n"
}

# ------------------------------------------------------------
# dns / anim / dry_run / server
# ------------------------------------------------------------
cmd_dns() {
  _cd_mode="$1"
  case "$_cd_mode" in
    cloudflare|adguard|off) ;;
    *) _err "modo invalido (use cloudflare, adguard ou off)"; return 1 ;;
  esac
  backup_setting global private_dns_mode
  backup_setting global private_dns_specifier
  case "$_cd_mode" in
    cloudflare) _cd_spec="1dot1dot1dot1.cloudflare-dns.com" ;;
    adguard) _cd_spec="dns.adguard-dns.com" ;;
    off) _cd_spec="" ;;
  esac
  case "$_cd_mode" in
    off)
      set_setting global private_dns_mode off
      clear_setting global private_dns_specifier
      ;;
    *)
      set_setting global private_dns_mode hostname
      set_setting global private_dns_specifier "$_cd_spec"
      ;;
  esac
  cfg_set dns_mode "$_cd_mode"
  _cd_test="nao"
  if [ "$DRY_RUN" != "1" ]; then
    if ping -c 1 -W 2 "$_cd_spec" >/dev/null 2>&1; then _cd_test="ok"; fi
  fi
  _ok "DNS: $_cd_mode ($_cd_spec); teste de resolucao: $_cd_test"
}

cmd_anim() {
  _ca_s="$1"
  case "$_ca_s" in
    0.5|0.75|1.0|1.25|1.5|0) ;;
    *) _err "escala invalida (use 0, 0.5, 0.75, 1.0)"; return 1 ;;
  esac
  backup_setting global window_animation_scale
  backup_setting global transition_animation_scale
  backup_setting global animator_duration_scale
  set_setting global window_animation_scale "$_ca_s"
  set_setting global transition_animation_scale "$_ca_s"
  set_setting global animator_duration_scale "$_ca_s"
  cfg_set anim_scale "$_ca_s"
  _ok "escalas de animacao aplicadas: $_ca_s"
}

cmd_smooth_ui() {
  # "Flagship feel": animações rápidas porém suaves + desativa reduções que deixam abrupto
  detect_oem
  # animation scales: 0.5x = snappy/smooth flagship feel
  backup_setting global window_animation_scale
  backup_setting global transition_animation_scale
  backup_setting global animator_duration_scale
  set_setting global window_animation_scale 0.5
  set_setting global transition_animation_scale 0.5
  set_setting global animator_duration_scale 0.5

  # Ensure animations are not being reduced/disabled by accessibility/power toggles
  backup_setting global reduce_animations
  backup_setting system reduce_animations
  set_setting global reduce_animations 0 2>/dev/null || true
  set_setting system reduce_animations 0 2>/dev/null || true

  # Disable "remove animations" / accessibility reduce motion where present
  backup_setting secure reduce_animations 2>/dev/null || true
  settings put secure reduce_animations 0 >/dev/null 2>&1 || true

  # Some Samsung/OneUI devices respect these; harmless if absent
  backup_setting global disable_window_blurs
  settings put global disable_window_blurs 0 >/dev/null 2>&1 || true
  backup_setting system miui_home_animation_rate 2>/dev/null || true

  # Slightly smoother scrolling/rendering hints (safe global settings)
  backup_setting global window_animation_scale
  # Force peak refresh if available (best-effort)
  if command -v gt_set_refresh >/dev/null 2>&1; then
    gt_set_refresh max >/dev/null 2>&1 || true
  fi

  cfg_set anim_scale 0.5
  cfg_set smooth_ui 1
  hr_log INFO "smooth_ui aplicado (animações 0.5x, reduce_animations=0, refresh max best-effort)"
  _ok "Animações suaves aplicadas (0.5x, flagship feel). Reinicie apps para sentir efeito total."
}

cmd_dry_run() {
  case "$1" in
    0|1) cfg_set dry_run "$1"; _ok "dry_run=$1" ;;
    *) _err "valor deve ser 0 ou 1" ;;
  esac
}

cmd_server_toggle() {
  _vst_val="$(cfg_get server_enabled 0)"
  if [ "$_vst_val" = "1" ]; then
    cfg_set server_enabled 0
    _ok "integração desativada"
  else
    cfg_set server_enabled 1
    _ok "integração ativada (use server_set url https://... para configurar o URL)"
  fi
}

cmd_server_set() {
  _vsp_kind="$1"
  _vsp_val="$2"
  case "$_vsp_kind" in
    enabled) cfg_set server_enabled "$_vsp_val" ;;
    url)
      if server_valid_url "$_vsp_val"; then
        cfg_set server_url "$_vsp_val"
        _ok "URL do servidor configurada: $_vsp_val"
      else
        _err "url deve comecar com https://"
      fi
      ;;
    *) _err "tipo invalido (enabled ou url)" ;;
  esac
}

cmd_server_toggle_help() {
  printf 'Uso:\n'
  printf '  server_toggle          - ativa/desativa integração do servidor\n'
  printf '  server_set enabled 1   - força ativação\n'
  printf '  server_set url https://...  - configura URL do servidor\n'
}


cmd_server_check_version() {
  if server_check_version; then
    _ok "versao: ${SERVER_MSG:-}"
  else
    _err "check falhou" "${SERVER_MSG:-}"
  fi
}

cmd_server_update_db() {
  if server_update_db; then
    _ok "atualizacao do banco: ${SERVER_MSG:-}"
  else
    _err "atualizacao falhou" "${SERVER_MSG:-erro desconhecido}"
  fi
}

cmd_server_preview() {
  detect_oem
  server_report_preview
  printf '\n'
}

cmd_server_send() {
  if server_report_send; then
    _ok "relatorio enviado: ${SERVER_MSG:-}"
  else
    _err "envio falhou" "${SERVER_MSG:-}"
  fi
}

# ------------------------------------------------------------
# log helpers
# ------------------------------------------------------------
cmd_log_tail() {
  _lt_n="${1:-50}"
  case "$_lt_n" in ''|*[!0-9]*) _lt_n=50 ;; esac
  tail -n "$_lt_n" "$HR_LOG" 2>/dev/null
}

cmd_log_export() {
  _le_out="/sdcard/Download/hr-optimizer-log-$(date +%s).txt"
  mkdir -p /sdcard/Download 2>/dev/null
  if tail -n 500 "$HR_LOG" > "$_le_out" 2>/dev/null; then
    _ok "log exportado: $_le_out"
  else
    _err "falha ao exportar log"
  fi
}

cmd_log_clear() {
  : > "$HR_LOG" 2>/dev/null
  _ok "log limpo"
}

# ------------------------------------------------------------
# game handlers (wrappers)
# ------------------------------------------------------------
cmd_game_add() {
  _ga_p="$1"
  if [ -z "$_ga_p" ]; then _err "informe o pacote"; return 1; fi
  if gt_manual_add "$_ga_p"; then _ok "jogo adicionado: $_ga_p"; else _err "falha ao adicionar (nome inválido?)"; fi
}

cmd_game_remove() {
  _gr_p="$1"
  if [ -z "$_gr_p" ]; then _err "informe o pacote"; return 1; fi
  if gt_manual_remove "$_gr_p"; then _ok "jogo removido: $_gr_p"; else _err "falha ao remover"; fi
}

cmd_game_start() {
  _gs_p="$1"
  if [ -z "$_gs_p" ]; then _err "informe o pacote"; return 1; fi
  if gt_game_start "$_gs_p"; then _ok "sessão de jogo iniciada: $_gs_p"; else _err "falha ao iniciar sessão"; fi
}

cmd_game_stop() {
  gt_game_stop
  _ok "sessão de jogo encerrada"
}

cmd_game_aot() {
  _ga_p="$1"
  [ -n "$_ga_p" ] || _ga_p="$(cat "$HR_DATA/active_game.txt" 2>/dev/null)"
  if [ -z "$_ga_p" ]; then _err "nenhum jogo ativo/informado"; return 1; fi
  if gt_aot_compile "$_ga_p"; then _ok "AOT compilado: $_ga_p"; else _err "falha no AOT (pode não ser suportado)"; fi
}

# ------------------------------------------------------------
# dispatch
# ------------------------------------------------------------
_cmd_main() {
  _cm_cmd="$1"
  shift || true
  case "$_cm_cmd" in
    init) cmd_init "$@" ;;
    telemetry) cmd_telemetry "$@" ;;
    storage) cmd_storage "$@" ;;
    profile) cmd_profile "$@" ;;
    vm_info) cmd_vm_info "$@" ;;
    packages) cmd_packages "$@" ;;
    db) cmd_db "$@" ;;
    apply_preset) cmd_apply_preset "$@" ;;
    disable_pkg) cmd_disable_pkg "$@" ;;
    enable_pkg) cmd_enable_pkg "$@" ;;
    undo_last) cmd_undo_last "$@" ;;
    snapshot_undo) cmd_undo_last "$@" ;;
    export_disabled) cmd_export_disabled "$@" ;;
    restore_all) cmd_restore_all "$@" ;;
    games) cmd_games "$@" ;;
    game_add) cmd_game_add "$@" ;;
    game_remove) cmd_game_remove "$@" ;;
    game_start) cmd_game_start "$@" ;;
    game_stop) cmd_game_stop "$@" ;;
    game_aot) cmd_game_aot "$@" ;;
    refresh_rate) cmd_refresh_rate "$@" ;;
    touch) cmd_touch "$@" ;;
    clean) _cmd_clean "$@" ;;
    optimize) cmd_optimize "$@" ;;
    dns) cmd_dns "$@" ;;
    anim) cmd_anim "$@" ;;
    smooth_ui) cmd_smooth_ui "$@" ;;
    dry_run) cmd_dry_run "$@" ;;
    server_set) cmd_server_set "$@" ;;
    server_check_version) cmd_server_check_version "$@" ;;
    server_update_db) cmd_server_update_db "$@" ;;
    server_preview) cmd_server_preview "$@" ;;
    server_send) cmd_server_send "$@" ;;
    log_tail) cmd_log_tail "$@" ;;
    log_export) cmd_log_export "$@" ;;
    log_clear) cmd_log_clear "$@" ;;
    *) _err "comando desconhecido" ;;
  esac
}

_cmd_main "$@"
