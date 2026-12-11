#!/usr/bin/env bash
# shellcheck source=common.sh
[[ -v state ]] || source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
set -uo pipefail

[[ $# == 0 ]] || die 'doctor takes no arguments.'
rc=0
check() {
  local label=$1
  shift
  if "$@" >/dev/null 2>&1; then
    printf 'OK   %s\n' "$label"
  else
    printf 'FAIL %s\n' "$label"
    rc=1
  fi
}

if select_pair; then
  printf 'Phoenix: %s\nSunbird: %s (%s)\n' "${app##*/}" "$(< "$loader_dir/version")" "$pair_channel"
  if [[ -s $loader_dir/phoenix.version ]]; then
    printf 'Build: %s\n' "$(< "$loader_dir/phoenix.version")"
  elif [[ -s $app_dir/.install-discord ]]; then
    printf 'Build: %s\n' "$(< "$app_dir/.install-discord")"
  fi
else
  printf 'FAIL no complete Phoenix/Sunbird pair\n'
  rc=1
fi
runtime=${XDG_RUNTIME_DIR:-/run/user/$UID}
wayland=${WAYLAND_DISPLAY:-wayland-0}
[[ $wayland == /* ]] || wayland=$runtime/$wayland
if [[ -S $wayland ]]; then
  printf 'OK   Wayland socket\n'
elif [[ -n ${DISPLAY:-} ]]; then
  printf 'OK   X11 display configured\n'
else
  printf 'FAIL no graphical session found\n'
  rc=1
fi
check 'PipeWire socket' test -S "$runtime/${PIPEWIRE_REMOTE:-pipewire-0}"
sources=$(dbus-send --session --print-reply --reply-timeout=2000 \
  --dest=org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop \
  org.freedesktop.DBus.Properties.Get string:org.freedesktop.portal.ScreenCast string:AvailableSourceTypes 2>/dev/null |
  awk '/uint32/ {print $NF}')
if [[ $sources =~ ^[0-9]+$ ]] && (( (sources & 3) != 0 )); then
  printf 'OK   ScreenCast sources (mask: %s; monitor=1, window=2)\n' "$sources"
else
  printf 'WARN ScreenCast exposes no monitor or window (%s)\n' "${sources:-unavailable}"
fi
check 'GTK 3 / GLib / AyatanaAppIndicator3 (Python -I)' python3 -I -c '
import gi
gi.require_version("Gtk", "3.0")
gi.require_version("AyatanaAppIndicator3", "0.1")
from gi.repository import Gtk, GLib, AyatanaAppIndicator3
'
watcher=$(dbus-send --session --print-reply --reply-timeout=2000 \
  --dest=org.kde.StatusNotifierWatcher /StatusNotifierWatcher org.freedesktop.DBus.Properties.Get \
  string:org.kde.StatusNotifierWatcher string:IsStatusNotifierHostRegistered 2>/dev/null)
if ! grep -q 'boolean true' <<< "$watcher"; then
  printf 'WARN no StatusNotifier host registered (tray integration)\n'
fi
mkdir -p -- "${GST_REGISTRY_1_0%/*}"
for plugin in qtdemux souphttpsrc pipewiresrc nvh264dec nvh265dec nvav1dec; do
  if gst-inspect-1.0 "$plugin" >/dev/null 2>&1; then
    printf 'OK   %s\n' "$plugin"
  elif [[ $plugin == nv* ]]; then
    printf 'WARN %s unavailable (NVDEC capability, not Vulkan Video)\n' "$plugin"
  else
    printf 'FAIL %s unavailable\n' "$plugin"
    rc=1
  fi
done
printf 'NVIDIA: '
nvidia-smi --query-gpu=name,driver_version --format=csv,noheader 2>/dev/null ||
  printf 'no GPU reported by nvidia-smi\n'
configure_vulkan /sys/class/drm /run/opengl-driver/share/vulkan/icd.d/nvidia_icd.json
printf 'Vulkan ICD selection: %s\n' "${VK_DRIVER_FILES:-loader defaults or external overrides}"
exit "$rc"
