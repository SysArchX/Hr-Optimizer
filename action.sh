#!/system/bin/sh
# Hr-Optimizer - action.sh
# Executado pelo botão "Ação" do KernelSU/Magisk.
# Mostra status rápido do módulo (não abre WebUI).

MODDIR="${0%/*}"
[ -d "$MODDIR" ] || MODDIR="/data/adb/modules/hr_optimizer"

# Carrega helpers se disponíveis (não falha se ausente)
if [ -f "$MODDIR/common/functions.sh" ]; then
  # shellcheck disable=SC1091
  . "$MODDIR/common/functions.sh"
  hr_init_dirs 2>/dev/null || true
else
  HR_DATA="/data/adb/hr-optimizer"
  mkdir -p "$HR_DATA" 2>/dev/null || true
fi

echo "Hr-Optimizer"
echo "============"
echo ""

# Versão
_ver=""
if [ -f "$MODDIR/module.prop" ]; then
  _ver="$(grep '^version=' "$MODDIR/module.prop" 2>/dev/null | head -n1 | cut -d= -f2-)"
fi
[ -n "$_ver" ] && echo "Versão: $_ver"

# Status
if [ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ]; then
  echo "Status: desativado"
elif [ -f "$HR_DATA/.booting" ]; then
  echo "Status: aguardando boot"
else
  echo "Status: ativo"
fi

# Perfil
_profile="balanced"
if [ -f "$HR_DATA/config.conf" ]; then
  _p="$(grep '^profile=' "$HR_DATA/config.conf" 2>/dev/null | tail -n1 | cut -d= -f2-)"
  [ -n "$_p" ] && _profile="$_p"
fi
echo "Perfil: $_profile"

# OEM rápido
_brand="$(getprop ro.product.brand 2>/dev/null)"
_model="$(getprop ro.product.model 2>/dev/null)"
_android="$(getprop ro.build.version.release 2>/dev/null)"
[ -n "$_brand" ] || _brand="unknown"
[ -n "$_model" ] || _model="unknown"
echo "Dispositivo: $_brand $_model (Android ${_android:-?})"

# Última aplicação
if [ -f "$HR_DATA/last_apply" ]; then
  _la="$(cat "$HR_DATA/last_apply" 2>/dev/null | tr -d '\r\n')"
  [ -n "$_la" ] && echo "Última aplicação: $_la"
fi

echo ""
echo "Abra a WebUI pelo botão WebUI do KernelSU."
exit 0
