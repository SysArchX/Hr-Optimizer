#!/system/bin/sh
# ============================================================
# Hr-Optimizer - common/oem_profiles.sh
# OEM/UI aware tuning: CPU governor/frequencies, VM profiles,
# I/O scheduler + read-ahead, OEM notes and global profiles.
# Every write is guarded by existence + permission checks and
# the originals are backed up for clean restore on uninstall.
# ============================================================

# ------------------------------------------------------------
# OEM hints (daemons/services that differ from pure AOSP)
# ------------------------------------------------------------
oem_game_daemons() {
  case "$OEM_FAMILY" in
    samsung)   printf '%s' "GOS (com.samsung.android.game.gos), Game Booster (com.samsung.android.game.gametools), Perf Z / thermal HAL" ;;
    xiaomi)    printf '%s' "Joyose (com.xiaomi.joyose), PowerKeeper (com.miui.powerkeeper), MiThermal/GameTurbo" ;;
    motorola)  printf '%s' "Moto GameTime (com.motorola.gamemode), Moto thermal service" ;;
    transsion) printf '%s' "Transsion Power/Game daemons (com.transsion.*), XOS/HiOS thermald" ;;
    oplus)     printf '%s' "OPlus Athena/DeepThinker, Game Space (com.oplus.games)" ;;
    vivo)      printf '%s' "vivo/BBK power & game services, Multi-Turbo" ;;
    honor)     printf '%s' "Honor PowerGenie (com.hihonor.powergenie), GPU Turbo" ;;
    huawei)    printf '%s' "Huawei PowerGenie, GPU Turbo" ;;
    nothing)   printf '%s' "Nothing power/thermal services" ;;
    asus)      printf '%s' "ROG Armoury Crate / Performance modes" ;;
    google)    printf '%s' "Pixel PowerHAL / Adaptive Battery" ;;
    *)         printf '%s' "PowerHAL/thermal genérico do fabricante" ;;
  esac
}

oem_safe_thermal_hint() {
  # Returns the first thermal zone type that looks like a CPU/SoC sensor.
  for _ost_z in /sys/class/thermal/thermal_zone*; do
    [ -d "$_ost_z" ] || continue
    _ost_t="$(safe_read "$_ost_z/type" 2>/dev/null)"
    case "$_ost_t" in
      *cpu*|*CPU*|*soc*|*SoC*|*tsens*|*cluster*|*big*|*little*|*ap*|*AP*)
        printf '%s' "${_ost_z##*/}"
        return 0 ;;
    esac
  done
  return 1
}

# ------------------------------------------------------------
# VM profile with clean restore
# ------------------------------------------------------------
backup_vm() {
  _bv_name="$1"
  _bv_node="/proc/sys/vm/$_bv_name"
  _bv_file="$HR_VM_BACKUP/$_bv_name"
  [ -f "$_bv_file" ] && return 0
  [ -r "$_bv_node" ] || return 1
  _bv_val="$(cat "$_bv_node" 2>/dev/null | tr -d '\r\n')"
  [ -n "$_bv_val" ] || return 1
  mkdir -p "$HR_VM_BACKUP" 2>/dev/null
  printf '%s' "$_bv_val" > "$_bv_file" 2>/dev/null
}

set_vm_value() {
  _sv_name="$1"
  _sv_val="$2"
  backup_vm "$_sv_name"
  safe_write "/proc/sys/vm/$_sv_name" "$_sv_val"
}

apply_vm_profile() {
  _avm_mode="$1"
  case "$_avm_mode" in
    economy)
      set_vm_value swappiness 60
      set_vm_value vfs_cache_pressure 200
      set_vm_value dirty_background_ratio 10
      set_vm_value dirty_ratio 20 ;;
    balanced)
      set_vm_value swappiness 100
      set_vm_value vfs_cache_pressure 100
      set_vm_value dirty_background_ratio 5
      set_vm_value dirty_ratio 10 ;;
    performance)
      set_vm_value swappiness 60
      set_vm_value vfs_cache_pressure 50
      set_vm_value dirty_background_ratio 5
      set_vm_value dirty_ratio 10 ;;
    overdrive)
      set_vm_value swappiness 20
      set_vm_value vfs_cache_pressure 30
      set_vm_value dirty_background_ratio 5
      set_vm_value dirty_ratio 10 ;;
    *)
      hr_log WARN "apply_vm_profile: modo inválido $_avm_mode"
      return 1 ;;
  esac
  hr_log INFO "VM profile aplicado: $_avm_mode"
}

restore_vm_profile() {
  for _rvp_f in "$HR_VM_BACKUP"/*; do
    [ -f "$_rvp_f" ] || continue
    _rvp_name="${_rvp_f##*/}"
    _rvp_val="$(cat "$_rvp_f" 2>/dev/null | tr -d '\r\n')"
    [ -n "$_rvp_val" ] || continue
    safe_write "/proc/sys/vm/$_rvp_name" "$_rvp_val"
  done
  rm -f "$HR_VM_BACKUP"/* 2>/dev/null
  hr_log INFO "valores vm.* originais restaurados"
}

# ------------------------------------------------------------
# CPU governor and frequency limits per policy
# ------------------------------------------------------------
cpu_pick_governor() {
  # cpu_pick_governor <mode> <available_governors_string>
  _cpg_mode="$1"
  _cpg_avail=" $2 "
  case "$_cpg_mode" in
    economy)     _cpg_pref="powersave conservative schedutil interactive ondemand" ;;
    balanced)    _cpg_pref="schedutil ondemand interactive conservative performance" ;;
    performance) _cpg_pref="performance schedutil interactive ondemand conservative" ;;
    overdrive)   _cpg_pref="performance schedutil interactive ondemand" ;;
    *)           return 1 ;;
  esac
  for _cpg_g in $_cpg_pref; do
    case "$_cpg_avail" in
      *" $_cpg_g "*) printf '%s' "$_cpg_g"; return 0 ;;
    esac
  done
  return 1
}

apply_cpu_governor() {
  _acg_mode="$1"
  _acg_has_policy=0
  for _acg_d in /sys/devices/system/cpu/cpufreq/policy*; do
    [ -d "$_acg_d" ] && _acg_has_policy=1
  done
  if [ "$_acg_has_policy" = "1" ]; then
    _acg_globs="/sys/devices/system/cpu/cpufreq/policy*"
  else
    _acg_globs="/sys/devices/system/cpu/cpu[0-9]*/cpufreq"
  fi
  mkdir -p "$HR_CPU_BACKUP" 2>/dev/null
  _acg_seen=0
  for _acg_dir in $_acg_globs; do
    [ -d "$_acg_dir" ] || continue
    _acg_seen=$((_acg_seen + 1))
    _acg_bn="${_acg_dir##*/}"
    case "$_acg_bn" in
      policy*) _acg_name="$_acg_bn" ;;
      *) _acg_parent="${_acg_dir%/*}"; _acg_name="${_acg_parent##*/}" ;;
    esac
    _acg_id="$(printf '%s' "$_acg_name" | tr -c 'A-Za-z0-9_' '_')"
    _acg_avail="$(safe_read "$_acg_dir/scaling_available_governors" 2>/dev/null)"
    _acg_cur="$(safe_read "$_acg_dir/scaling_governor" 2>/dev/null | tr -d '\r\n')"

    backup_node "$_acg_dir/scaling_governor" "$HR_CPU_BACKUP/${_acg_id}.governor"
    backup_node "$_acg_dir/scaling_min_freq" "$HR_CPU_BACKUP/${_acg_id}.min_freq"
    backup_node "$_acg_dir/scaling_max_freq" "$HR_CPU_BACKUP/${_acg_id}.max_freq"

    if [ -n "$_acg_avail" ]; then
      _acg_g="$(cpu_pick_governor "$_acg_mode" "$_acg_avail")"
      if [ -n "$_acg_g" ]; then
        if [ "$_acg_g" != "$_acg_cur" ]; then
          if safe_write "$_acg_dir/scaling_governor" "$_acg_g"; then
            hr_log INFO "CPU $_acg_name governor: $_acg_cur -> $_acg_g"
          fi
        fi
      else
        hr_log WARN "CPU $_acg_name: nenhum governor preferido ($_acg_mode) disponível em [$_acg_avail]"
      fi
    else
      hr_log WARN "CPU $_acg_name: scaling_available_governors indisponível (skip)"
    fi

    # Frequency limits (only values the kernel exposes)
    _acg_freqs="$(safe_read "$_acg_dir/scaling_available_frequencies" 2>/dev/null)"
    _acg_min_avail="$(safe_read "$_acg_dir/cpuinfo_min_freq" 2>/dev/null | tr -d '\r\n ')"
    _acg_max_avail="$(safe_read "$_acg_dir/cpuinfo_max_freq" 2>/dev/null | tr -d '\r\n ')"
    _acg_low="$_acg_min_avail"
    _acg_high="$_acg_max_avail"
    _acg_mid=""
    if [ -n "$_acg_freqs" ]; then
      _acg_cnt=0
      for _acg_f in $_acg_freqs; do
        _acg_cnt=$((_acg_cnt + 1))
      done
      if [ "$_acg_cnt" -ge 2 ]; then
        _acg_low="$(printf '%s\n' $_acg_freqs | sort -n | head -n 1)"
        _acg_high="$(printf '%s\n' $_acg_freqs | sort -n | tail -n 1)"
        _acg_idx=$(((_acg_cnt + 1) / 2))
        _acg_mid="$(printf '%s\n' $_acg_freqs | sort -n | sed -n "${_acg_idx}p")"
      fi
    fi
    case "$_acg_mode" in
      economy)
        [ -n "$_acg_low" ] && safe_write "$_acg_dir/scaling_min_freq" "$_acg_low" && true
        if [ -n "$_acg_mid" ]; then
          safe_write "$_acg_dir/scaling_max_freq" "$_acg_mid"
        fi ;;
      balanced)
        # Return to the original limits captured on the first apply.
        _acg_omin="$(safe_read "$HR_CPU_BACKUP/${_acg_id}.min_freq" 2>/dev/null | tr -d '\r\n ')"
        _acg_omax="$(safe_read "$HR_CPU_BACKUP/${_acg_id}.max_freq" 2>/dev/null | tr -d '\r\n ')"
        [ -n "$_acg_omin" ] && safe_write "$_acg_dir/scaling_min_freq" "$_acg_omin"
        [ -n "$_acg_omax" ] && safe_write "$_acg_dir/scaling_max_freq" "$_acg_omax" ;;
      performance)
        [ -n "$_acg_low" ] && safe_write "$_acg_dir/scaling_min_freq" "$_acg_low"
        [ -n "$_acg_high" ] && safe_write "$_acg_dir/scaling_max_freq" "$_acg_high" ;;
      overdrive)
        [ -n "$_acg_low" ] && safe_write "$_acg_dir/scaling_min_freq" "$_acg_low"
        [ -n "$_acg_high" ] && safe_write "$_acg_dir/scaling_max_freq" "$_acg_high" ;;
    esac
  done
  if [ "$_acg_seen" = "0" ]; then
    hr_log WARN "cpufreq não exposto em /sys/devices/system/cpu (skip)"
  fi
}

restore_cpu_backup() {
  for _rcb_g in "$HR_CPU_BACKUP"/*.governor; do
    [ -f "$_rcb_g" ] || continue
    _rcb_id="${_rcb_g##*/}"
    _rcb_id="${_rcb_id%.governor}"
    _rcb_val="$(cat "$_rcb_g" 2>/dev/null | tr -d '\r\n ')"
    [ -n "$_rcb_val" ] || continue
    for _rcb_dir in /sys/devices/system/cpu/cpufreq/policy* /sys/devices/system/cpu/cpu[0-9]*/cpufreq; do
      [ -d "$_rcb_dir" ] || continue
      _rcb_bn="${_rcb_dir##*/}"
      case "$_rcb_bn" in
        policy*) _rcb_name="$_rcb_bn" ;;
        *) _rcb_parent="${_rcb_dir%/*}"; _rcb_name="${_rcb_parent##*/}" ;;
      esac
      _rcb_nid="$(printf '%s' "$_rcb_name" | tr -c 'A-Za-z0-9_' '_')"
      [ "$_rcb_nid" = "$_rcb_id" ] || continue
      safe_write "$_rcb_dir/scaling_governor" "$_rcb_val"
      _rcb_max="$(cat "$HR_CPU_BACKUP/${_rcb_id}.max_freq" 2>/dev/null | tr -d '\r\n ')"
      _rcb_min="$(cat "$HR_CPU_BACKUP/${_rcb_id}.min_freq" 2>/dev/null | tr -d '\r\n ')"
      [ -n "$_rcb_max" ] && safe_write "$_rcb_dir/scaling_max_freq" "$_rcb_max"
      [ -n "$_rcb_min" ] && safe_write "$_rcb_dir/scaling_min_freq" "$_rcb_min"
    done
  done
  rm -f "$HR_CPU_BACKUP"/* 2>/dev/null
  hr_log INFO "backup de CPU (governor/frequências) restaurado"
}

# ------------------------------------------------------------
# I/O scheduler + read-ahead for real block devices
# ------------------------------------------------------------
io_pick_scheduler() {
  # io_pick_scheduler <mode> "<scheduler list>"
  _ips_mode="$1"
  _ips_avail=" $2 "
  case "$_ips_mode" in
    economy)     _ips_pref="bfq cfq mq-deadline deadline kyber none noop" ;;
    balanced)    _ips_pref="mq-deadline deadline bfq cfq kyber none noop" ;;
    performance) _ips_pref="none mq-deadline kyber deadline noop cfq bfq" ;;
    overdrive)   _ips_pref="none mq-deadline kyber deadline noop" ;;
    *)           return 1 ;;
  esac
  for _ips_s in $_ips_pref; do
    case "$_ips_avail" in
      *" $_ips_s "*) printf '%s' "$_ips_s"; return 0 ;;
    esac
  done
  return 1
}

apply_io_tweaks() {
  _aio_mode="$1"
  case "$_aio_mode" in
    economy)     _aio_ra=128 ;;
    balanced)    _aio_ra=256 ;;
    performance) _aio_ra=512 ;;
    overdrive)   _aio_ra=1024 ;;
    *)           return 1 ;;
  esac
  mkdir -p "$HR_IO_BACKUP" 2>/dev/null
  _aio_any=0
  for _aio_dev in /sys/block/mmcblk* /sys/block/sd* /sys/block/dm-*; do
    [ -d "$_aio_dev" ] || continue
    _aio_name="${_aio_dev##*/}"
    _aio_q="$_aio_dev/queue"
    [ -d "$_aio_q" ] || continue
    _aio_any=1

    # scheduler
    _aio_sched_file="$_aio_q/scheduler"
    if [ -r "$_aio_sched_file" ]; then
      backup_node "$_aio_sched_file" "$HR_IO_BACKUP/${_aio_name}.scheduler"
      _aio_raw="$(safe_read "$_aio_sched_file" 2>/dev/null | tr '\r\n' '  ')"
      _aio_list="$(printf '%s' "$_aio_raw" | tr '[]' '  ')"
      _aio_cur="$(printf '%s' "$_aio_raw" | sed -n 's/.*\[\([^]]*\)\].*/\1/p')"
      _aio_pick="$(io_pick_scheduler "$_aio_mode" "$_aio_list")"
      if [ -n "$_aio_pick" ]; then
        if [ "$_aio_pick" != "$_aio_cur" ]; then
          if safe_write "$_aio_sched_file" "$_aio_pick"; then
            hr_log INFO "I/O $_aio_name scheduler: $_aio_cur -> $_aio_pick"
          fi
        fi
      else
        hr_log WARN "I/O $_aio_name: scheduler preferido indisponível em [$_aio_list]"
      fi
    else
      hr_log WARN "I/O $_aio_name: queue/scheduler ausente ou somente leitura (skip)"
    fi

    # read_ahead_kb
    _aio_ra_file="$_aio_q/read_ahead_kb"
    if [ -e "$_aio_ra_file" ]; then
      backup_node "$_aio_ra_file" "$HR_IO_BACKUP/${_aio_name}.read_ahead_kb"
      safe_write "$_aio_ra_file" "$_aio_ra"
    else
      hr_log WARN "I/O $_aio_name: read_ahead_kb ausente (skip)"
    fi
  done
  if [ "$_aio_any" = "0" ]; then
    hr_log WARN "apply_io_tweaks: nenhum dispositivo de bloco elegível encontrado"
  fi
}

restore_io_backup() {
  for _rio_f in "$HR_IO_BACKUP"/*; do
    [ -f "$_rio_f" ] || continue
    _rio_base="${_rio_f##*/}"
    _rio_dev="${_rio_base%%.*}"
    _rio_kind="${_rio_base#*.}"
    _rio_val="$(cat "$_rio_f" 2>/dev/null | tr -d '\r\n')"
    [ -n "$_rio_val" ] || continue
    case "$_rio_kind" in
      scheduler)
        safe_write "/sys/block/$_rio_dev/queue/scheduler" "$_rio_val" ;;
      read_ahead_kb)
        safe_write "/sys/block/$_rio_dev/queue/read_ahead_kb" "$_rio_val" ;;
    esac
  done
  rm -f "$HR_IO_BACKUP"/* 2>/dev/null
  hr_log INFO "backup de I/O (scheduler/read_ahead) restaurado"
}

# ------------------------------------------------------------
# OEM level tuning (notes + UI specific keys)
# ------------------------------------------------------------
oem_tuning() {
  _ot_mode="$1"
  hr_log INFO "OEM detectada: $(oem_info_line); daemons de jogo/térmicos: $(oem_game_daemons); perfil=$_ot_mode"
  case "$OEM_FAMILY" in
    samsung)
      # One UI: GOS may override game mode; keep it documented only.
      hr_log INFO "OneUI: taxa de atualização via peak_refresh_rate/min_refresh_rate; GOS pode limitar jogos" ;;
    xiaomi)
      hr_log INFO "HyperOS/MIUI: MSA/analytics tratados no debloat; Joyose pode ajustar GPU/fps" ;;
    motorola)
      hr_log INFO "HelloUI: refresh controlado por settings system; Moto GameTime pode gerenciar jogo" ;;
    transsion)
      hr_log INFO "XOS/HiOS: SmartPanel/Magazine no debloat; refresh via settings system" ;;
    oplus)
      hr_log INFO "ColorOS/RealmeUI/OxygenOS: Athena/DeepThinker no debloat; OTA protegido" ;;
    vivo)
      hr_log INFO "FuntouchOS/OriginOS: ABE/GameWatch no debloat; Multi-Turbo pode sobrepor perfil" ;;
    honor|huawei)
      hr_log INFO "MagicOS/EMUI: PowerGenie pode gerenciar energia; refresh via settings system" ;;
    *)
      hr_log INFO "OEM genérica: usando apenas ajustes universais com fallback" ;;
  esac
}

# ------------------------------------------------------------
# Global profile apply
# ------------------------------------------------------------
apply_profile() {
  _ap_mode="$1"
  case "$_ap_mode" in
    economy|balanced|performance|overdrive) ;;
    *) hr_log WARN "apply_profile: perfil inválido '$_ap_mode'"; return 1 ;;
  esac
  detect_oem
  hr_log INFO "== aplicando perfil global: $_ap_mode ($(oem_info_line)) =="
  apply_cpu_governor "$_ap_mode"
  apply_vm_profile "$_ap_mode"
  apply_io_tweaks "$_ap_mode"
  oem_tuning "$_ap_mode"

  if [ "$_ap_mode" = "overdrive" ]; then
    hr_overdrive_flag 1
    hr_whitelist_self
    if command -v gt_set_refresh >/dev/null 2>&1; then
      gt_set_refresh max
    fi
    if command -v gt_touch >/dev/null 2>&1; then
      gt_touch on
    fi
  else
    if hr_overdrive_active; then
      if command -v gt_set_refresh >/dev/null 2>&1; then
        gt_set_refresh auto
      fi
      if command -v gt_touch >/dev/null 2>&1; then
        gt_touch off
      fi
    fi
    hr_overdrive_flag 0
  fi

  cfg_set profile "$_ap_mode"
  if [ "$_ap_mode" != "overdrive" ]; then
    cfg_set boot_profile "$_ap_mode"
  fi
  hr_log INFO "== perfil global $_ap_mode aplicado =="
  return 0
}

apply_boot_profile() {
  _abp_mode="$(cfg_get boot_profile balanced)"
  case "$_abp_mode" in
    none) hr_log INFO "perfil de boot desativado pelo usuário (none)"; return 0 ;;
    economy|balanced|performance|overdrive) ;;
    *) _abp_mode="balanced" ;;
  esac
  apply_profile "$_abp_mode"
}
