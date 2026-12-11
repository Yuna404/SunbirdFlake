#!/usr/bin/env bash
set -euo pipefail
manage=$1
root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
export HOME=$root
export XDG_DATA_HOME=$root/data XDG_CONFIG_HOME=$root/config XDG_STATE_HOME=$root/state
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
icd=$root/nvidia_icd.json
drm=$root/drm
touch "$icd"
unset VK_DRIVER_FILES VK_ICD_FILENAMES VK_ADD_DRIVER_FILES VK_LOADER_DRIVERS_SELECT VK_LOADER_DRIVERS_DISABLE SUNBIRD_VULKAN
configure_vulkan "$drm" "$icd"
[[ ! -v VK_DRIVER_FILES ]]
mkdir -p "$drm/renderD128/device"
printf '0x10de\n' > "$drm/renderD128/device/vendor"
configure_vulkan "$drm" "$icd"
[[ $VK_DRIVER_FILES == "$icd" ]]
VK_DRIVER_FILES=custom
configure_vulkan "$drm" "$icd"
[[ $VK_DRIVER_FILES == custom ]]
unset VK_DRIVER_FILES
SUNBIRD_VULKAN=generic configure_vulkan "$drm" "$icd"
[[ ! -v VK_DRIVER_FILES ]]
mkdir -p "$drm/renderD129/device"
printf '0x1002\n' > "$drm/renderD129/device/vendor"
configure_vulkan "$drm" "$icd"
[[ ! -v VK_DRIVER_FILES ]]
printf '0x1002\n' > "$drm/renderD128/device/vendor"
configure_vulkan "$drm" "$icd"
[[ ! -v VK_DRIVER_FILES ]]
printf '0x8086\n' | tee "$drm/renderD128/device/vendor" > "$drm/renderD129/device/vendor"
configure_vulkan "$drm" "$icd"
[[ ! -v VK_DRIVER_FILES ]]

mkdir -p "$state/pair.Test/discord/bin"
conf=$root/profile/sunbird/launcher.conf
sync_plugin_channel stable "$conf"
printf 'auto_update=false\n channel = stable\n' >> "$conf"
sync_plugin_channel prerelease "$conf"
[[ $(< "$conf") == $'auto_update=false\nchannel=prerelease' ]]
sync_plugin_channel stable "$conf"
[[ $(< "$conf") == $'auto_update=false\nchannel=stable' ]]
if sync_plugin_channel latest "$conf"; then exit 1; fi
printf '#!/bin/sh\nexit 0\n' > "$state/pair.Test/discord/bin/discord-phoenix"
chmod +x "$state/pair.Test/discord/bin/discord-phoenix"
printf 'loader\n' > "$state/pair.Test/libphoenix.so"
printf 'version\n' > "$state/pair.Test/version"
printf 'legacy pair.Test\n' > "$state/selection"
"$manage" update --rollback
[[ $(< "$state/selection") == 'pair.Test legacy' ]]
if "$manage" update --rollback; then exit 1; fi
if "$manage" update --channel latest; then exit 1; fi
[[ $(< "$state/selection") == 'pair.Test legacy' ]]
exec 9>"$state/session.lock"
flock -sn 9
if "$manage" install --remove-desktop; then exit 1; fi
flock -u 9
exec 9>&-
"$manage" install --remove-desktop
[[ -x $state/pair.Test/discord/bin/discord-phoenix ]]
