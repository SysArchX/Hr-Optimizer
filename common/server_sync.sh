#!/system/bin/sh
# ============================================================
# Hr-Optimizer - common/server_sync.sh
# Optional, opt-in server helpers. Disabled by default, short
# timeouts, always falls back to the local behavior.
#   - debloat_db remote update (validated before use)
#   - lightweight version check (version.json)
#   - manual, sanitized diagnostic report upload
# ============================================================

server_enabled() {
  [ "$(cfg_get server_enabled 0)" = "1" ]
}

server_base_url() {
  _vbu="$(cfg_get server_url '')"
  printf '%s' "${_vbu%/}"
}

server_valid_url() {
  case "$1" in
    https://?*) return 0 ;;
    *) return 1 ;;
  esac
}

server_has_http() {
  command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1
}

server_http_get() {
  # server_http_get <url> <outfile> <timeout_s>
  _vhg_url="$1"
  _vhg_out="$2"
  _vhg_to="${3:-10}"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --connect-timeout 5 --max-time "$_vhg_to" -o "$_vhg_out" "$_vhg_url" 2>/dev/null
    return $?
  fi
  if command -v wget >/dev/null 2>&1; then
    wget -q -T "$_vhg_to" -O "$_vhg_out" "$_vhg_url" 2>/dev/null
    return $?
  fi
  return 127
}

server_http_post() {
  # server_http_post <url> <file> <timeout_s>
  _vhp_url="$1"
  _vhp_file="$2"
  _vhp_to="${3:-10}"
  if command -v curl >/dev/null 2>&1; then
    curl -fsS --connect-timeout 5 --max-time "$_vhp_to" -X POST \
      -H "Content-Type: text/plain; charset=utf-8" \
      --data-binary "@$_vhp_file" "$_vhp_url" 2>/dev/null
    return $?
  fi
  if command -v wget >/dev/null 2>&1; then
    wget -q -T "$_vhp_to" -O - --header="Content-Type: text/plain; charset=utf-8" \
      --post-file="$_vhp_file" "$_vhp_url" 2>/dev/null
    return $?
  fi
  return 127
}

server_check_version() {
  if ! server_enabled; then
    SERVER_MSG="Server integration disabled (opt-in required)"
    return 1
  fi
  _vcv_base="$(server_base_url)"
  if [ -z "$_vcv_base" ] || ! server_valid_url "$_vcv_base"; then
    SERVER_MSG="HTTPS server URL not configured"
    return 1
  fi
  if ! server_has_http; then
    SERVER_MSG="curl/wget indisponível no aparelho"
    return 1
  fi
  _vcv_tmp="$HR_DATA/server_version.tmp"
  if ! server_http_get "$_vcv_base/version.json" "$_vcv_tmp" 8; then
    rm -f "$_vcv_tmp" 2>/dev/null
    SERVER_MSG="Falha ao consultar version.json (offline ou timeout)"
    return 1
  fi
  if ! hr_json_valid "$_vcv_tmp"; then
    rm -f "$_vcv_tmp" 2>/dev/null
    SERVER_MSG="version.json remoto inválido; mantendo versão local"
    return 1
  fi
  SERVER_LATEST="$(tr -d '\r\n' < "$_vcv_tmp" | sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
  [ -n "$SERVER_LATEST" ] || SERVER_LATEST="desconhecida"
  rm -f "$_vcv_tmp" 2>/dev/null
  SERVER_CURRENT="$HR_VERSION"
  if [ "$SERVER_LATEST" = "$HR_VERSION" ] || [ "$SERVER_LATEST" = "v$HR_VERSION" ]; then
    SERVER_MSG="Você está na versão mais recente ($HR_VERSION)"
  else
    SERVER_MSG="Versão local $HR_VERSION; disponível no servidor: $SERVER_LATEST"
  fi
  hr_log INFO "server version check: $SERVER_MSG"
  return 0
}

server_update_db() {
  if ! server_enabled; then
    SERVER_MSG="Server integration disabled (opt-in required)"
    return 1
  fi
  _vud_base="$(server_base_url)"
  if [ -z "$_vud_base" ] || ! server_valid_url "$_vud_base"; then
    SERVER_MSG="HTTPS server URL not configured"
    return 1
  fi
  if ! server_has_http; then
    SERVER_MSG="curl/wget indisponível no aparelho"
    return 1
  fi
  _vud_tmp="$HR_DATA/server_db.tmp"
  if ! server_http_get "$_vud_base/debloat_db.json" "$_vud_tmp" 12; then
    rm -f "$_vud_tmp" 2>/dev/null
    SERVER_MSG="Falha ao baixar debloat_db.json (offline ou timeout); base local intacta"
    return 1
  fi
  if ! hr_json_valid "$_vud_tmp"; then
    rm -f "$_vud_tmp" 2>/dev/null
    SERVER_MSG="JSON remoto inválido; base local preservada"
    return 1
  fi
  _vud_size="$(wc -c < "$_vud_tmp" 2>/dev/null | tr -d ' ')"
  if [ -z "$_vud_size" ] || [ "$_vud_size" -lt 100 ]; then
    rm -f "$_vud_tmp" 2>/dev/null
    SERVER_MSG="JSON remoto suspeito (muito pequeno); base local preservada"
    return 1
  fi
  mv "$_vud_tmp" "$HR_DATA/debloat_db_remote.json" 2>/dev/null
  SERVER_MSG="Banco de debloat remoto atualizado e validado ($(hr_fmt_kb $((_vud_size / 1024)))) ; base embutida intacta"
  hr_log INFO "server debloat_db remote updated: $_vud_size bytes"
  return 0
}

server_report_build() {
  # Builds a sanitized plain-text report and echoes the file path.
  _vrb_out="$HR_DATA/server_report.txt"
  _vrb_ts="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)"
  {
    printf 'HR-OPTIMIZER DIAGNOSTIC REPORT\n'
    printf 'generated_at: %s\n' "$_vrb_ts"
    printf 'module_version: %s\n' "$HR_VERSION"
    printf 'device_model: %s\n' "$(prop_get ro.product.model)"
    printf 'brand: %s\n' "$(prop_get ro.product.brand)"
    printf 'android: %s (sdk %s)\n' "$(prop_get ro.build.version.release)" "$(prop_get ro.build.version.sdk)"
    printf 'oem_ui: %s\n' "$OEM_UI"
    printf 'oem_key: %s\n' "$OEM_KEY"
    printf 'profile: %s\n' "$(cfg_get profile balanced)"
    printf 'dry_run: %s\n' "$(cfg_get dry_run 0)"
    printf 'kernel: %s\n' "$(uname -r 2>/dev/null)"
    printf 'disabled_by_module: %s\n' "$(grep -c . "$HR_DATA/disabled_by_hr.txt" 2>/dev/null)"
    printf '\n--- LOG (sanitized, last 120 lines) ---\n'
    tail -n 120 "$HR_LOG" 2>/dev/null
  } | sanitize_text > "$_vrb_out" 2>/dev/null
  printf '%s' "$_vrb_out"
}

server_report_preview() {
  detect_oem
  _vrp_f="$(server_report_build)"
  if [ -s "$_vrp_f" ]; then
    cat "$_vrp_f"
    return 0
  fi
  return 1
}

server_report_send() {
  # Must only be called after the user reviewed the preview and confirmed.
  if ! server_enabled; then
    SERVER_MSG="Server integration disabled (opt-in required)"
    return 1
  fi
  _vrs_base="$(server_base_url)"
  if [ -z "$_vrs_base" ] || ! server_valid_url "$_vrs_base"; then
    SERVER_MSG="HTTPS server URL not configured"
    return 1
  fi
  if ! server_has_http; then
    SERVER_MSG="curl/wget indisponível no aparelho"
    return 1
  fi
  detect_oem
  _vrs_f="$(server_report_build)"
  if [ ! -s "$_vrs_f" ]; then
    SERVER_MSG="Falha ao montar relatório"
    return 1
  fi
  _vrs_resp="$(server_http_post "$_vrs_base/report" "$_vrs_f" 10)"
  _vrs_rc=$?
  if [ "$_vrs_rc" -ne 0 ]; then
    SERVER_MSG="Falha ao enviar relatório (offline, timeout ou recusado pelo servidor)"
    return 1
  fi
  SERVER_MSG="Relatório sanitizado enviado"
  hr_log INFO "relatório sanitizado enviado para o servidor"
  return 0
}
