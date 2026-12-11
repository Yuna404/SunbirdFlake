#!/usr/bin/env bash

data=${XDG_DATA_HOME:-"$HOME/.local/share"}
state=${XDG_STATE_HOME:-"$HOME/.local/state"}/sunbird-flake
legacy_app=$HOME/.local/opt/discord-phoenix
legacy_loader=$data/sunbird

die() { printf 'Sunbird: %s\n' "$*" >&2; exit 1; }

app_in() {
  local app
  for app in discord-phoenix DiscordDevelopment; do
    if [[ -x $1/bin/$app ]]; then
      printf '%s\n' "$1/bin/$app"
      return
    fi
  done
  return 1
}

select_pair() {
  local name=legacy
  if [[ -e $state/selection ]]; then
    read -r name _ < "$state/selection" || return 1
  fi
  if [[ $name == legacy ]]; then
    app_dir=$legacy_app
    loader_dir=$legacy_loader
  elif [[ $name =~ ^pair\.[a-zA-Z0-9]+$ ]]; then
    app_dir=$state/$name/discord
    loader_dir=$state/$name
  else
    return 1
  fi
  app=$(app_in "$app_dir") && [[ -s $loader_dir/libphoenix.so && -s $loader_dir/version ]] || return 1
  if [[ -f $loader_dir/channel && $name != legacy ]]; then
    read -r pair_channel < "$loader_dir/channel" || return 1
  else
    case $(< "$loader_dir/version") in
      *-pre.*) pair_channel=prerelease ;;
      *) pair_channel=stable ;;
    esac
  fi
  [[ $pair_channel == stable || $pair_channel == prerelease ]]
}

prepare_state() {
  [[ $EUID != 0 ]] || die 'Run as your regular user.'
  # Only the state directory needs to be private, not the XDG parent.
  # shellcheck disable=SC2174
  mkdir -p -m 700 -- "$state"
  [[ -O $state && ! -L $state ]] || die "Unsafe state directory: $state"
}

sync_plugin_channel() {
  local channel=$1 conf=$2 current tmp
  case $channel in stable|prerelease) ;; *) return 1 ;; esac
  if [[ -f $conf ]]; then
    current=$(awk -F= '/^[[:space:]]*channel[[:space:]]*=/{gsub(/[[:space:]]/, "", $2); c=$2} END{print c}' "$conf") || return
    [[ $current != "$channel" ]] || return 0
    # Do not replace a configuration managed by another tool.
    [[ ! -L $conf ]] || return 1
  elif [[ -e $conf || -L $conf ]]; then
    return 1
  fi
  mkdir -p -- "${conf%/*}" || return
  tmp=$(mktemp "$conf.XXXXXXXX") || return
  if { if [[ -f $conf ]]; then awk '!/^[[:space:]]*channel[[:space:]]*=/' "$conf"; fi &&
       printf 'channel=%s\n' "$channel"; } > "$tmp" && mv -fT -- "$tmp" "$conf"; then
    return 0
  fi
  rm -f -- "$tmp"
  return 1
}

configure_vulkan() {
  local drm=$1 icd=$2 vendor found=''
  # Never replace an explicit loader selection or restrict hybrid GPUs.
  if [[ ${SUNBIRD_VULKAN:-auto} != auto ||
        -v VK_DRIVER_FILES || -v VK_ICD_FILENAMES || -v VK_ADD_DRIVER_FILES ||
        -v VK_LOADER_DRIVERS_SELECT || -v VK_LOADER_DRIVERS_DISABLE || ! -r $icd ]]; then
    return 0
  fi
  for vendor in "$drm"/renderD*/device/vendor; do
    [[ -r $vendor && $(< "$vendor") == 0x10de ]] || return 0
    found=yes
  done
  [[ $found ]] || return 0
  export VK_DRIVER_FILES=$icd
}
