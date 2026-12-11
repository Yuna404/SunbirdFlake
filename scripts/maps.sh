#!/usr/bin/env bash
# shellcheck source=common.sh
[[ -v state ]] || source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
set -uo pipefail

# Read from the parent namespace; a sibling bubblewrap cannot inspect these PIDs.
# Do not read process environments or application logs.
found=''
for proc in /proc/[0-9]*; do
  exe=$(readlink "$proc/exe" 2>/dev/null) || continue
  case $exe in
    "$legacy_app"/bin/* | "$legacy_app"/lib/discord-phoenix/* | \
      "$state"/pair.*/discord/bin/* | "$state"/pair.*/discord/lib/discord-phoenix/*) ;;
    *) continue ;;
  esac
  found=yes
  printf '\nPID %s (%s):\n' "${proc##*/}" "${exe##*/}"
  if ! awk '/^(Rss|Pss):/{print "  " $0}' "$proc/smaps_rollup" 2>/dev/null; then
    printf '  Memory counters unavailable for this PID.\n'
  fi
  if ! awk '$6 ~ /\/(lib(gst|pipewire|pulse|asound|EGL|GLX|GLdispatch|gbm|vulkan|nvidia|cuda|nvcuvid|wayland|phoenix|soup|avcodec|openh264)|legacy-[a-f0-9]+\.so)/ {n=split($6,path,"/"); print path[n]}' \
    "$proc/maps" 2>/dev/null | sort -u; then
    printf '  Library mappings unavailable for this PID.\n'
  fi
done
[[ $found ]] || printf '\nNo Phoenix process; run doctor during playback or sharing to inspect linked libraries.\n'
