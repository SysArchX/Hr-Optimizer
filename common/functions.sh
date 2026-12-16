#!/system/bin/sh
# ============================================================
# Hr-Optimizer - common/functions.sh
# Shared helpers: logging, safe sysfs/proc I/O, config, OEM/UI
# detection, settings backup/restore, package control, snapshots,
# whitelist helpers, JSON validation and log sanitizing.
# Compatible with Magisk v26+, KernelSU and APatch (POSIX sh).
# ============================================================

HR_VERSION="1.0.0"
HR_DATA="/data/adb/hr-optimizer"
HR_LOG="$HR_DATA/hr.log"
HR_CONF="$HR_DATA/config.conf"
HR_BACKUP="$HR_DATA/settings_backup"
HR_VM_BACKUP="$HR_DATA/vm_backup"
HR_CPU_BACKUP="$HR_DATA/cpu_backup"
HR_IO_BACKUP="$HR_DATA/io_backup"
HR_SNAPDIR="$HR_DATA/snapshots"
HR_MODDIR="${HR_MODDIR:-/data/adb/modules/hr_optimizer}"

# DRY_RUN can be forced with env DRY_RUN=1 or config key dry_run=1.
: "${DRY_RUN:=0}"
# Set HR_LOG_STDOUT=1 to also print log lines (used by interactive scripts).
: "${HR_LOG_STDOUT:=0}"

# ------------------------------------------------------------
# Directories and logging
# ------------------------------------------------------------
hr_init_dirs() {
  mkdir -p "$HR_DATA" "$HR_BACKUP" "$HR_VM_BACKUP" "$HR_CPU_BACKUP" "$HR_IO_BACKUP" "$HR_SNAPDIR" 2>/dev/null
  [ -f "$HR_LOG" ] || : > "$HR_LOG" 2>/dev/null
}

hr_log() {
  _hl_lvl="$1"
  shift
  _hl_msg="$*"
  _hl_ts="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)"
  [ -n "$_hl_ts" ] || _hl_ts="0000-00-00 00:00:00"
  _hl_line="[$_hl_ts] [$_hl_lvl] $_hl_msg"
  if [ -d "$HR_DATA" ] && [ -w "$HR_DATA" ]; then
    printf '%s\n' "$_hl_line" >> "$HR_LOG" 2>/dev/null
    _hl_sz="$(wc -c < "$HR_LOG" 2>/dev/null | tr -d ' ')"
    case "$_hl_sz" in
      ''|*[!0-9]*) ;;
      *)
        if [ "$_hl_sz" -gt 524288 ]; then
          tail -n 2000 "$HR_LOG" > "$HR_LOG.tmp" 2>/dev/null && mv "$HR_LOG.tmp" "$HR_LOG" 2>/dev/null
        fi
        ;;
    esac
  fi
  if [ "${HR_LOG_STDOUT:-0}" = "1" ]; then
    printf '%s\n' "$_hl_line"
  fi
}

hr_sleep() {
  _hs_sec="$1"
  case "$_hs_sec" in ''|*[!0-9]*) _hs_sec=1 ;; esac
  sleep "$_hs_sec" 2>/dev/null || sleep 1
}

# ------------------------------------------------------------
# Safe read / write and command runners
# ------------------------------------------------------------
safe_read() {
  [ -n "$1" ] || return 1
  [ -r "$1" ] || return 1
  cat "$1" 2>/dev/null
}

safe_write() {
  # safe_write <path> <value> : writes only if node exists and is writable
  _sw_path="$1"
  _sw_val="$2"
  [ -n "$_sw_path" ] || return 1
  if [ ! -e "$_sw_path" ]; then
    hr_log WARN "safe_write: $_sw_path não existe (skip)"
    return 1
  fi
  if [ ! -w "$_sw_path" ]; then
    hr_log WARN "safe_write: $_sw_path sem permissão de escrita (skip)"
    return 1
  fi
  if [ "$DRY_RUN" = "1" ]; then
    hr_log DRY "write $_sw_path <= $_sw_val"
    return 0
  fi
  if printf '%s\n' "$_sw_val" > "$_sw_path" 2>/dev/null; then
    return 0
  fi
  hr_log WARN "safe_write: falha ao gravar em $_sw_path (bloqueado pelo kernel/OEM)"
  return 1
}

run_cmd() {
  if [ "$DRY_RUN" = "1" ]; then
    hr_log DRY "CMD: $*"
    return 0
  fi
  hr_log INFO "CMD: $*"
  "$@" 2>>"$HR_LOG"
  _rc_rc=$?
  if [ "$_rc_rc" -ne 0 ]; then
    hr_log WARN "CMD rc=$_rc_rc: $*"
  fi
  return "$_rc_rc"
}

run_sh() {
  if [ "$DRY_RUN" = "1" ]; then
    hr_log DRY "CMD: $1"
    return 0
  fi
  hr_log INFO "CMD: $1"
  sh -c "$1" 2>>"$HR_LOG"
  _rsh_rc=$?
  if [ "$_rsh_rc" -ne 0 ]; then
    hr_log WARN "CMD rc=$_rsh_rc: $1"
  fi
  return "$_rsh_rc"
}

backup_node() {
  # backup_node <node_path> <backup_file> : saves original content once
  _bn_node="$1"
  _bn_file="$2"
  [ -f "$_bn_file" ] && return 0
  [ -r "$_bn_node" ] || return 1
  _bn_val="$(cat "$_bn_node" 2>/dev/null | tr -d '\r\n')"
  [ -n "$_bn_val" ] || return 1
  mkdir -p "$HR_DATA" 2>/dev/null
  printf '%s' "$_bn_val" > "$_bn_file" 2>/dev/null
}

# ------------------------------------------------------------
# Config file helpers
# ------------------------------------------------------------
cfg_get() {
  _cg_key="$1"
  _cg_def="${2:-}"
  if [ -f "$HR_CONF" ]; then
    _cg_val="$(grep -m1 "^${_cg_key}=" "$HR_CONF" 2>/dev/null | cut -d= -f2-)"
    if [ -n "$_cg_val" ]; then
      printf '%s' "$_cg_val"
      return 0
    fi
  fi
  printf '%s' "$_cg_def"
}

cfg_set() {
  _cs_key="$1"
  _cs_val="$2"
  mkdir -p "$HR_DATA" 2>/dev/null
  [ -f "$HR_CONF" ] || : > "$HR_CONF" 2>/dev/null
  if grep -q "^${_cs_key}=" "$HR_CONF" 2>/dev/null; then
    _cs_tmp="$HR_CONF.tmp.$$"
    sed "s|^${_cs_key}=.*|${_cs_key}=${_cs_val}|" "$HR_CONF" > "$_cs_tmp" 2>/dev/null && mv "$_cs_tmp" "$HR_CONF" 2>/dev/null
  else
    printf '%s=%s\n' "$_cs_key" "$_cs_val" >> "$HR_CONF" 2>/dev/null
  fi
}

hr_load_runtime() {
  hr_init_dirs
  if [ "$(cfg_get dry_run 0)" = "1" ]; then
    DRY_RUN=1
  fi
  return 0
}

prop_get() {
  getprop "$1" 2>/dev/null
}

# ------------------------------------------------------------
# OEM / UI detection
# Sets: OEM_BRAND OEM_MANUF OEM_MODEL ANDROID_VER SDK_VER
#       OEM_FAMILY OEM_KEY OEM_UI OEM_NAME OEM_TAGS
# ------------------------------------------------------------
detect_oem() {
  OEM_BRAND="$(prop_get ro.product.brand)"
  OEM_MANUF="$(prop_get ro.product.manufacturer)"
  OEM_MODEL="$(prop_get ro.product.model)"
  ANDROID_VER="$(prop_get ro.build.version.release)"
  SDK_VER="$(prop_get ro.build.version.sdk)"
  [ -n "$OEM_BRAND" ] || OEM_BRAND="$OEM_MANUF"
  [ -n "$OEM_BRAND" ] || OEM_BRAND="unknown"

  _do_b="$(printf '%s %s' "$OEM_BRAND" "$OEM_MANUF" | tr 'A-Z' 'a-z')"
  OEM_FAMILY="generic"
  OEM_KEY="generic"
  OEM_UI="Generic AOSP"
  OEM_NAME="Generic"

  case "$_do_b" in
    *motorola*|*moto*)
      OEM_FAMILY="motorola"; OEM_KEY="hello"; OEM_UI="HelloUI"; OEM_NAME="Motorola" ;;
    *samsung*)
      OEM_FAMILY="samsung"; OEM_KEY="oneui"; OEM_UI="One UI"; OEM_NAME="Samsung" ;;
    *xiaomi*|*redmi*|*poco*|*black\ shark*|*blackshark*)
      OEM_FAMILY="xiaomi"; OEM_NAME="Xiaomi"
      _do_h="$(prop_get ro.mi.os.version.name)$(prop_get ro.mi.os.version.incremental)"
      _do_m="$(prop_get ro.miui.ui.version.name)"
      if [ -n "$_do_h" ]; then
        OEM_KEY="hyperos"; OEM_UI="HyperOS"
      elif [ -n "$_do_m" ]; then
        OEM_KEY="miui"; OEM_UI="MIUI $_do_m"
      else
        OEM_KEY="hyperos"; OEM_UI="HyperOS"
      fi ;;
    *infinix*)
      OEM_FAMILY="transsion"; OEM_KEY="xos"; OEM_UI="XOS"; OEM_NAME="Infinix" ;;
    *tecno*)
      OEM_FAMILY="transsion"; OEM_KEY="hios"; OEM_UI="HiOS"; OEM_NAME="Tecno" ;;
    *itel*)
      OEM_FAMILY="transsion"; OEM_KEY="hios"; OEM_UI="HiOS"; OEM_NAME="itel" ;;
    *oneplus*)
      OEM_FAMILY="oplus"; OEM_KEY="oxygenos"; OEM_UI="OxygenOS"; OEM_NAME="OnePlus" ;;
    *realme*)
      OEM_FAMILY="oplus"; OEM_KEY="realmeui"; OEM_UI="Realme UI"; OEM_NAME="Realme" ;;
    *oppo*)
      OEM_FAMILY="oplus"; OEM_KEY="coloros"; OEM_UI="ColorOS"; OEM_NAME="OPPO" ;;
    *iqoo*)
      OEM_FAMILY="vivo"; OEM_NAME="iQOO"
      _do_v="$(prop_get ro.vivo.os.name)"
      case "$_do_v" in
        *Origin*|*origin*) OEM_KEY="originos"; OEM_UI="OriginOS" ;;
        *) OEM_KEY="funtouch"; OEM_UI="Funtouch OS" ;;
      esac ;;
    *vivo*)
      OEM_FAMILY="vivo"; OEM_NAME="vivo"
      _do_v="$(prop_get ro.vivo.os.name)"
      case "$_do_v" in
        *Origin*|*origin*) OEM_KEY="originos"; OEM_UI="OriginOS" ;;
        *) OEM_KEY="funtouch"; OEM_UI="Funtouch OS" ;;
      esac ;;
    *honor*)
      OEM_FAMILY="honor"; OEM_KEY="magicui"; OEM_UI="MagicOS"; OEM_NAME="Honor" ;;
    *huawei*)
      OEM_FAMILY="huawei"; OEM_KEY="emui"; OEM_UI="EMUI"; OEM_NAME="Huawei" ;;
    *nothing*)
      OEM_FAMILY="nothing"; OEM_KEY="nothing"; OEM_UI="Nothing OS"; OEM_NAME="Nothing" ;;
    *asus*|*rog*)
      OEM_FAMILY="asus"; OEM_KEY="rog"; OEM_UI="ROG UI / ZenUI"; OEM_NAME="ASUS" ;;
    *google*)
      OEM_FAMILY="google"; OEM_KEY="pixel"; OEM_UI="Pixel UI"; OEM_NAME="Google" ;;
    *lenovo*|*zuk*)
      OEM_FAMILY="lenovo"; OEM_KEY="zui"; OEM_UI="ZUI"; OEM_NAME="Lenovo" ;;
    *meizu*)
      OEM_FAMILY="meizu"; OEM_KEY="flyme"; OEM_UI="Flyme"; OEM_NAME="Meizu" ;;
    *nubia*|*redmagic*)
      OEM_FAMILY="nubia"; OEM_KEY="myos"; OEM_UI="MyOS / RedMagic OS"; OEM_NAME="Nubia" ;;
    *sony*)
      OEM_FAMILY="sony"; OEM_KEY="xperia"; OEM_UI="Xperia UI"; OEM_NAME="Sony" ;;
    *zte*)
      OEM_FAMILY="zte"; OEM_KEY="myos"; OEM_UI="MyOS"; OEM_NAME="ZTE" ;;
    *lava*)
      OEM_FAMILY="lava"; OEM_KEY="blaze"; OEM_UI="Blaze"; OEM_NAME="Lava" ;;
    *)
      OEM_FAMILY="generic"; OEM_KEY="generic"; OEM_UI="Generic AOSP"; OEM_NAME="Generic" ;;
  esac

  # Extra hints from vendor props when the brand alone is not enough.
  if [ "$OEM_FAMILY" = "xiaomi" ]; then
    _do_h="$(prop_get ro.mi.os.version.name)"
    [ -n "$_do_h" ] && OEM_UI="HyperOS $_do_h"
  fi
  if [ "$OEM_FAMILY" = "samsung" ]; then
    _do_h="$(prop_get ro.build.version.oneui)"
    [ -n "$_do_h" ] && OEM_UI="One UI $_do_h"
  fi
  if [ "$OEM_FAMILY" = "oplus" ]; then
    _do_h="$(prop_get ro.build.version.oplusrom)"
    [ -n "$_do_h" ] && OEM_UI="$OEM_UI $_do_h"
  fi

  OEM_TAGS="$OEM_FAMILY,$OEM_KEY,all,google,thirdparty"
}

oem_info_line() {
  printf '%s / %s (Android %s)' "$OEM_NAME" "$OEM_UI" "${ANDROID_VER:-?}"
}

# ------------------------------------------------------------
# settings namespace backup / restore
# ------------------------------------------------------------
backup_setting() {
  _bs_ns="$1"
  _bs_key="$2"
  mkdir -p "$HR_BACKUP" 2>/dev/null
  _bs_f="$HR_BACKUP/${_bs_ns}__${_bs_key}"
  [ -f "$_bs_f" ] && return 0
  _bs_cur="$(settings get "$_bs_ns" "$_bs_key" 2>/dev/null)"
  [ -n "$_bs_cur" ] || _bs_cur="null"
  printf '%s' "$_bs_cur" > "$_bs_f" 2>/dev/null
  hr_log INFO "backup settings $_bs_ns/$_bs_key = $_bs_cur"
}

set_setting() {
  _ss_ns="$1"
  _ss_key="$2"
  _ss_val="$3"
  backup_setting "$_ss_ns" "$_ss_key"
  if [ "$DRY_RUN" = "1" ]; then
    hr_log DRY "settings put $_ss_ns $_ss_key $_ss_val"
    return 0
  fi
  _ss_out="$(settings put "$_ss_ns" "$_ss_key" "$_ss_val" 2>&1)"
  _ss_rc=$?
  if [ "$_ss_rc" -ne 0 ]; then
    hr_log WARN "settings put $_ss_ns $_ss_key falhou: $_ss_out"
  else
    hr_log INFO "settings put $_ss_ns $_ss_key = $_ss_val"
  fi
  return "$_ss_rc"
}

clear_setting() {
  _cl_ns="$1"
  _cl_key="$2"
  backup_setting "$_cl_ns" "$_cl_key"
  if [ "$DRY_RUN" = "1" ]; then
    hr_log DRY "settings delete $_cl_ns $_cl_key"
    return 0
  fi
  settings delete "$_cl_ns" "$_cl_key" >/dev/null 2>&1
  hr_log INFO "settings delete $_cl_ns $_cl_key"
  return 0
}

get_setting() {
  _gs_v="$(settings get "$1" "$2" 2>/dev/null)"
  [ "$_gs_v" = "null" ] && _gs_v=""
  printf '%s' "$_gs_v"
}

restore_setting() {
  _rs_ns="$1"
  _rs_key="$2"
  _rs_f="$HR_BACKUP/${_rs_ns}__${_rs_key}"
  [ -f "$_rs_f" ] || return 1
  _rs_val="$(cat "$_rs_f" 2>/dev/null)"
  if [ -z "$_rs_val" ] || [ "$_rs_val" = "null" ]; then
    run_cmd settings delete "$_rs_ns" "$_rs_key"
  else
    run_cmd settings put "$_rs_ns" "$_rs_key" "$_rs_val"
  fi
  return 0
}

restore_all_settings() {
  for _ras_f in "$HR_BACKUP"/*; do
    [ -f "$_ras_f" ] || continue
    _ras_base="${_ras_f##*/}"
    _ras_ns="${_ras_base%%__*}"
    _ras_key="${_ras_base#*__}"
    [ "$_ras_ns" = "$_ras_key" ] && continue
    restore_setting "$_ras_ns" "$_ras_key"
  done
  rm -f "$HR_BACKUP"/* 2>/dev/null
  hr_log INFO "settings restaurados a partir do backup"
}

# ------------------------------------------------------------
# Package management (user 0) with cache
# ------------------------------------------------------------
pm_refresh_cache() {
  mkdir -p "$HR_DATA" 2>/dev/null
  pm list packages 2>/dev/null | sed 's/^package://' | sort -u > "$HR_DATA/pkgs_all.txt"
  pm list packages -d 2>/dev/null | sed 's/^package://' | sort -u > "$HR_DATA/pkgs_disabled.txt"
  pm list packages -e 2>/dev/null | sed 's/^package://' | sort -u > "$HR_DATA/pkgs_enabled.txt"
  pm list packages -s 2>/dev/null | sed 's/^package://' | sort -u > "$HR_DATA/pkgs_system.txt"
  pm list packages -3 2>/dev/null | sed 's/^package://' | sort -u > "$HR_DATA/pkgs_user.txt"
  [ -f "$HR_DATA/pkgs_all.txt" ] || : > "$HR_DATA/pkgs_all.txt"
  [ -f "$HR_DATA/pkgs_disabled.txt" ] || : > "$HR_DATA/pkgs_disabled.txt"
  [ -f "$HR_DATA/pkgs_enabled.txt" ] || : > "$HR_DATA/pkgs_enabled.txt"
  [ -f "$HR_DATA/pkgs_system.txt" ] || : > "$HR_DATA/pkgs_system.txt"
  [ -f "$HR_DATA/pkgs_user.txt" ] || : > "$HR_DATA/pkgs_user.txt"
}

pm_cache_mark() {
  # pm_cache_mark <pkg> <enabled|disabled>
  _pcm_p="$1"
  _pcm_s="$2"
  mkdir -p "$HR_DATA" 2>/dev/null
  for _pcm_f in pkgs_all pkgs_disabled pkgs_enabled; do
    [ -f "$HR_DATA/$_pcm_f.txt" ] || : > "$HR_DATA/$_pcm_f.txt"
  done
  grep -Fqx "$_pcm_p" "$HR_DATA/pkgs_all.txt" 2>/dev/null || printf '%s\n' "$_pcm_p" >> "$HR_DATA/pkgs_all.txt"
  if [ "$_pcm_s" = "disabled" ]; then
    grep -Fqx "$_pcm_p" "$HR_DATA/pkgs_disabled.txt" 2>/dev/null || printf '%s\n' "$_pcm_p" >> "$HR_DATA/pkgs_disabled.txt"
    if grep -Fqx "$_pcm_p" "$HR_DATA/pkgs_enabled.txt" 2>/dev/null; then
      grep -Fxv "$_pcm_p" "$HR_DATA/pkgs_enabled.txt" > "$HR_DATA/pkgs_enabled.tmp" 2>/dev/null
      mv "$HR_DATA/pkgs_enabled.tmp" "$HR_DATA/pkgs_enabled.txt" 2>/dev/null
    fi
  else
    grep -Fqx "$_pcm_p" "$HR_DATA/pkgs_enabled.txt" 2>/dev/null || printf '%s\n' "$_pcm_p" >> "$HR_DATA/pkgs_enabled.txt"
    if grep -Fqx "$_pcm_p" "$HR_DATA/pkgs_disabled.txt" 2>/dev/null; then
      grep -Fxv "$_pcm_p" "$HR_DATA/pkgs_disabled.txt" > "$HR_DATA/pkgs_disabled.tmp" 2>/dev/null
      mv "$HR_DATA/pkgs_disabled.tmp" "$HR_DATA/pkgs_disabled.txt" 2>/dev/null
    fi
  fi
}

pkg_installed() {
  [ -n "$1" ] || return 1
  if [ ! -s "$HR_DATA/pkgs_all.txt" ]; then
    pm_refresh_cache
  fi
  grep -Fqx "$1" "$HR_DATA/pkgs_all.txt" 2>/dev/null
}

pkg_disabled() {
  [ -n "$1" ] || return 1
  if [ ! -f "$HR_DATA/pkgs_disabled.txt" ]; then
    pm_refresh_cache
  fi
  grep -Fqx "$1" "$HR_DATA/pkgs_disabled.txt" 2>/dev/null
}

hr_track_disabled() {
  [ -n "$1" ] || return 0
  grep -Fqx "$1" "$HR_DATA/disabled_by_hr.txt" 2>/dev/null || printf '%s\n' "$1" >> "$HR_DATA/disabled_by_hr.txt"
}

hr_untrack_disabled() {
  [ -n "$1" ] || return 0
  if [ -f "$HR_DATA/disabled_by_hr.txt" ] && grep -Fqx "$1" "$HR_DATA/disabled_by_hr.txt" 2>/dev/null; then
    grep -Fxv "$1" "$HR_DATA/disabled_by_hr.txt" > "$HR_DATA/disabled_by_hr.tmp" 2>/dev/null
    mv "$HR_DATA/disabled_by_hr.tmp" "$HR_DATA/disabled_by_hr.txt" 2>/dev/null
  fi
}

pkg_disable() {
  _pd_p="$1"
  [ -n "$_pd_p" ] || return 1
  if [ "$DRY_RUN" = "1" ]; then
    hr_log DRY "pm disable-user --user 0 $_pd_p"
    pm_cache_mark "$_pd_p" disabled
    return 0
  fi
  _pd_out="$(pm disable-user --user 0 "$_pd_p" 2>&1)"
  _pd_rc=$?
  if [ "$_pd_rc" -ne 0 ] || printf '%s' "$_pd_out" | grep -qi "error\|exception\|unknown\|invalid"; then
    _pd_out="$(pm disable "$_pd_p" 2>&1)"
    _pd_rc=$?
  fi
  if [ "$_pd_rc" -eq 0 ]; then
    hr_log INFO "desativado: $_pd_p"
    pm_cache_mark "$_pd_p" disabled
    hr_track_disabled "$_pd_p"
    return 0
  fi
  hr_log WARN "falha ao desativar $_pd_p: $_pd_out"
  return 1
}

pkg_enable() {
  _pe_p="$1"
  [ -n "$_pe_p" ] || return 1
  if [ "$DRY_RUN" = "1" ]; then
    hr_log DRY "pm enable $_pe_p"
    pm_cache_mark "$_pe_p" enabled
    hr_untrack_disabled "$_pe_p"
    return 0
  fi
  for _pe_cmd in \
    "pm enable $_pe_p" \
    "pm enable --user 0 $_pe_p" \
    "cmd package install-existing --user 0 $_pe_p" \
    "cmd package install-existing $_pe_p" \
    "pm unblock $_pe_p" \
    "pm unsuspend $_pe_p"; do
    if sh -c "$_pe_cmd" >/dev/null 2>&1; then
      if ! pm list packages -d 2>/dev/null | grep -Fqx "package:$_pe_p"; then
        hr_log INFO "reativado: $_pe_p (via: $_pe_cmd)"
        pm_cache_mark "$_pe_p" enabled
        hr_untrack_disabled "$_pe_p"
        return 0
      fi
    fi
  done
  if pm list packages -e 2>/dev/null | grep -Fqx "package:$_pe_p"; then
    hr_log INFO "reativado: $_pe_p (já ativo)"
    pm_cache_mark "$_pe_p" enabled
    hr_untrack_disabled "$_pe_p"
    return 0
  fi
  hr_log WARN "falha ao reativar $_pe_p em todos os fallbacks"
  return 1
}

# ------------------------------------------------------------
# Critical package protection
# ------------------------------------------------------------
HR_CRITICAL_PKGS="android \
com.android.systemui com.android.phone com.android.providers.telephony \
com.android.providers.settings com.android.providers.contacts \
com.android.providers.media com.android.server.telecom com.android.incallui \
com.android.mms com.android.mms.service com.android.networkstack \
com.android.networkstack.tethering com.android.bluetooth com.android.settings \
com.android.keyguard com.android.launcher com.android.launcher3 \
com.android.packageinstaller com.android.permissioncontroller \
com.android.externalstorage com.android.documentsui com.android.shell \
com.android.stk com.android.phone.overlay \
com.google.android.gms com.google.android.gsf com.android.vending \
com.google.android.setupwizard com.google.android.ext.services \
com.google.android.ext.shared com.google.android.inputmethod.latin \
com.samsung.android.ims com.sec.ims com.sec.imsservice \
com.samsung.android.dialer com.samsung.android.messaging \
com.samsung.android.app.telephonyui com.samsung.android.incallui \
com.samsung.android.honeyboard com.samsung.android.fmm \
com.miui.home com.mi.android.globallauncher com.miui.securitycenter \
com.lbe.security.miui com.miui.powerkeeper \
com.bbk.launcher2 com.vivo.abe \
com.oplus.ota com.coloros.safecenter com.coloros.phonemanager \
com.heytap.usercenter com.oplus.usercenter \
com.hihonor.android.hms com.hihonor.hwid com.huawei.hwid \
com.huawei.android.hsf com.huawei.hms \
com.transsion.hilauncher com.transsion.xlauncher \
com.android.contacts com.android.dialer com.android.messaging \
com.android.camera2 com.android.camera"

is_critical_pkg() {
  _icp_p="$1"
  [ -n "$_icp_p" ] || return 1
  for _icp_root in $HR_CRITICAL_PKGS; do
    [ "$_icp_p" = "$_icp_root" ] && return 0
    case "$_icp_p" in
      "$_icp_root".*) return 0 ;;
    esac
  done
  return 1
}

# ------------------------------------------------------------
# Snapshots (revert last batch)
# ------------------------------------------------------------
snapshot_new() {
  # snapshot_new <tag> <pkg> [<pkg>...] ; echoes snapshot path
  _sn_tag="$1"
  shift
  mkdir -p "$HR_SNAPDIR" 2>/dev/null
  _sn_ts="$(date '+%Y%m%d-%H%M%S' 2>/dev/null)"
  [ -n "$_sn_ts" ] || _sn_ts="snap"
  _sn_file="$HR_SNAPDIR/${_sn_ts}_${_sn_tag}.snap"
  : > "$_sn_file"
  for _sn_p in "$@"; do
    [ -n "$_sn_p" ] || continue
    _sn_st="enabled"
    if pkg_disabled "$_sn_p"; then
      _sn_st="disabled"
    elif ! pkg_installed "$_sn_p"; then
      _sn_st="missing"
    fi
    _sn_tab="$(printf '\t')"
    printf '%s%s%s\n' "$_sn_p" "$_sn_tab" "$_sn_st" >> "$_sn_file"
  done
  cp "$_sn_file" "$HR_SNAPDIR/last.snap" 2>/dev/null
  hr_log INFO "snapshot criado: $_sn_file"
  printf '%s' "$_sn_file"
}

snapshot_restore_last() {
  _srl_f="$HR_SNAPDIR/last.snap"
  if [ ! -f "$_srl_f" ]; then
    hr_log WARN "snapshot_restore_last: nenhum snapshot disponível"
    return 1
  fi
  _srl_ok=0
  _srl_fail=0
  _srl_tab="$(printf '\t')"
  while IFS="$_srl_tab" read -r _srl_p _srl_st; do
    [ -n "$_srl_p" ] || continue
    case "$_srl_st" in
      disabled)
        if pkg_disable "$_srl_p"; then _srl_ok=$((_srl_ok + 1)); else _srl_fail=$((_srl_fail + 1)); fi ;;
      enabled)
        if pkg_enable "$_srl_p"; then _srl_ok=$((_srl_ok + 1)); else _srl_fail=$((_srl_fail + 1)); fi ;;
      *)
        : ;;
    esac
  done < "$_srl_f"
  pm_refresh_cache
  rm -f "$_srl_f" 2>/dev/null
  hr_log INFO "snapshot restaurado: ok=$_srl_ok falhas=$_srl_fail"
  SNAPSHOT_OK="$_srl_ok"
  SNAPSHOT_FAIL="$_srl_fail"
  return 0
}

# ------------------------------------------------------------
# Whitelist / Overdrive flag
# ------------------------------------------------------------
hr_overdrive_flag() {
  if [ "$1" = "1" ]; then
    : > "$HR_DATA/overdrive.on" 2>/dev/null
  else
    rm -f "$HR_DATA/overdrive.on" 2>/dev/null
  fi
}

hr_overdrive_active() {
  [ -f "$HR_DATA/overdrive.on" ]
}

hr_whitelist_add() {
  _hwa_p="$1"
  [ -n "$_hwa_p" ] || return 1
  if [ "$DRY_RUN" = "1" ]; then
    hr_log DRY "cmd deviceidle whitelist +$_hwa_p"
  else
    if ! cmd deviceidle whitelist "+$_hwa_p" >/dev/null 2>&1; then
      dumpsys deviceidle whitelist "+$_hwa_p" >/dev/null 2>&1 || hr_log WARN "whitelist: não foi possível adicionar $_hwa_p (OEM bloqueou ou cmd ausente)"
    fi
  fi
  grep -Fqx "$_hwa_p" "$HR_DATA/whitelist.txt" 2>/dev/null || printf '%s\n' "$_hwa_p" >> "$HR_DATA/whitelist.txt"
}

hr_whitelist_remove() {
  _hwr_p="$1"
  [ -n "$_hwr_p" ] || return 1
  if [ "$DRY_RUN" = "1" ]; then
    hr_log DRY "cmd deviceidle whitelist -$_hwr_p"
  else
    cmd deviceidle whitelist "-$_hwr_p" >/dev/null 2>&1 || dumpsys deviceidle whitelist "-$_hwr_p" >/dev/null 2>&1 || true
  fi
  if [ -f "$HR_DATA/whitelist.txt" ]; then
    grep -Fxv "$_hwr_p" "$HR_DATA/whitelist.txt" > "$HR_DATA/whitelist.tmp" 2>/dev/null
    mv "$HR_DATA/whitelist.tmp" "$HR_DATA/whitelist.txt" 2>/dev/null
  fi
}

hr_whitelist_self() {
  # The Overdrive mode is always on the protection whitelist: the flag
  # below blocks invasive cache trims / cleaning while it is active, and
  # every package in protect_pkgs is added to the deviceidle whitelist.
  _hws_list="$(cfg_get protect_pkgs '')"
  _hws_old_ifs="$IFS"
  IFS=','
  for _hws_p in $_hws_list; do
    [ -n "$_hws_p" ] && hr_whitelist_add "$_hws_p"
  done
  IFS="$_hws_old_ifs"
  hr_log INFO "Overdrive na whitelist de proteção (flag ativo; higienização invasiva bloqueada)"
}

# ------------------------------------------------------------
# Root / boot waiting (supports temporary root devices)
# ------------------------------------------------------------
wait_for_root() {
  # wait_for_root [timeout_seconds]
  _wfr_to="${1:-180}"
  case "$_wfr_to" in ''|*[!0-9]*) _wfr_to=180 ;; esac
  _wfr_i=0
  while [ "$_wfr_i" -lt "$_wfr_to" ]; do
    if [ "$(id -u 2>/dev/null)" = "0" ] && [ -d /data/adb ]; then
      mkdir -p "$HR_DATA" 2>/dev/null
      if [ -w "$HR_DATA" ]; then
        [ "$_wfr_i" -gt 0 ] && hr_log INFO "root disponível após ${_wfr_i}s de espera"
        return 0
      fi
    fi
    hr_sleep 1
    _wfr_i=$((_wfr_i + 1))
  done
  return 1
}

# ------------------------------------------------------------
# JSON helpers
# ------------------------------------------------------------
hr_json_escape() {
  # reads stdin, writes a single-line JSON-safe string (no quotes)
  sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' 2>/dev/null | tr '\r\n\t' '   ' | tr -d '\000-\010\013\014\016-\037'
}

hr_json_valid() {
  # lightweight validation without jq/python: braces/brackets balanced
  # outside strings, requires "version" and "packages" members.
  _jv_f="$1"
  [ -s "$_jv_f" ] || return 1
  grep -q '"version"' "$_jv_f" 2>/dev/null || return 1
  grep -q '"packages"' "$_jv_f" 2>/dev/null || return 1
  awk '
    BEGIN { ob = 0; cb = 0; os = 0; cs = 0; in_str = 0 }
    {
      n = length($0)
      for (i = 1; i <= n; i++) {
        c = substr($0, i, 1)
        if (in_str == 1) {
          if (c == "\\") { i++ }
          else if (c == "\"") { in_str = 0 }
        } else {
          if (c == "\"") { in_str = 1 }
          else if (c == "{") { ob++ }
          else if (c == "}") { cb++ }
          else if (c == "[") { os++ }
          else if (c == "]") { cs++ }
        }
      }
    }
    END {
      if (in_str != 0) exit 1
      if (ob < 1) exit 1
      if (ob != cb) exit 1
      if (os != cs) exit 1
      exit 0
    }
  ' "$_jv_f" 2>/dev/null
}

# ------------------------------------------------------------
# Log sanitizing (for optional server report)
# ------------------------------------------------------------
sanitize_text() {
  sed -E \
    -e 's/([0-9]{1,3}\.){3}[0-9]{1,3}/[IP]/g' \
    -e 's/([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/[MAC]/g' \
    -e 's/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/[EMAIL]/g' \
    -e 's#/storage/emulated/[0-9]+#/storage/emulated/[USER]#g' \
    -e 's#/data/user/[0-9]+#/data/user/[USER]#g' \
    -e 's/(serialno|boot\.serialno|imei|meid|iccid)[=: ]+[^ ]+/\1=[REDACTED]/Ig' \
    -e 's/[0-9]{14,16}/[ID]/g' 2>/dev/null
}

hr_fmt_kb() {
  # hr_fmt_kb <value_in_kb> ; prints human readable
  awk -v kb="${1:-0}" 'BEGIN {
    if (kb >= 1048576) printf "%.2f GB", kb / 1048576
    else if (kb >= 1024) printf "%.1f MB", kb / 1024
    else printf "%d KB", kb
  }'
}

hr_temp_c() {
  # normalizes raw temperature readings to Celsius with 1 decimal
  awk -v v="${1:-0}" 'BEGIN {
    if (v > 10000) v = v / 1000
    else if (v > 200) v = v / 10
    printf "%.1f", v
  }'
}
