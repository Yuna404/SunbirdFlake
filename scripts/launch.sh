#!/usr/bin/env bash
# shellcheck source=common.sh
[[ -v state ]] || source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
set -euo pipefail
umask 077

prepare_state
mkdir -p -- "${GST_REGISTRY_1_0%/*}"
exec 9>"$state/session.lock"
# Allow Phoenix's own second-instance handoff, but never start during an update.
flock -sn 9 || die 'Wait for the current install, update or rollback to finish.'

select_pair || die 'No complete pair. Run sunbird-install or the #install flake app.'
case $loader_dir$state in
  *[[:space:]:]*) die 'The Sunbird library directory cannot contain whitespace or colons.' ;;
esac
wayland=${WAYLAND_DISPLAY:-wayland-0}
[[ $wayland == /* ]] || wayland=${XDG_RUNTIME_DIR:-/run/user/$UID}/$wayland
[[ -S $wayland || -n ${DISPLAY:-} ]] || die 'No graphical session found.'

configure_vulkan /sys/class/drm /run/opengl-driver/share/vulkan/icd.d/nvidia_icd.json

# Sunbird reads the plugin catalog channel from its profile, not from selection.
sync_plugin_channel "$pair_channel" \
  "${LIBDISCORD_DATA_DIR:-$data/discord-phoenix}/sunbird/launcher.conf" ||
  die 'Cannot synchronize the plugin channel with the selected pair.'

# On the existing installation, use a separate inode and path. Sunbird will not
# treat this copy as the official launcher's managed loader or rewrite it.
loader=$loader_dir/libphoenix.so
if [[ $loader_dir == "$legacy_loader" ]]; then
  key=$(sha256sum < "$loader" | cut -d' ' -f1)
  copy=$state/legacy-$key.so
  if [[ ! -s $copy ]]; then
    tmp=$(mktemp "$state/.loader.XXXXXXXX")
    trap 'rm -f -- "$tmp"' EXIT
    install -m 600 -- "$loader" "$tmp"
    [[ $(sha256sum < "$tmp" | cut -d' ' -f1) == "$key" ]] ||
      die 'The existing loader changed while being copied; retry.'
    mv -fT -- "$tmp" "$copy"
    trap - EXIT
  fi
  loader=$copy
fi

# Close the lock in Phoenix and its helpers, but keep it in this parent.
LD_PRELOAD=$loader "$app" "$@" 9>&- &
child=$!
trap 'kill -TERM "$child" 2>/dev/null || true; wait "$child" || true; exit 143' TERM
trap 'kill -INT "$child" 2>/dev/null || true; wait "$child" || true; exit 130' INT
wait "$child"
