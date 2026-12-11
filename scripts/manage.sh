#!/usr/bin/env bash
# shellcheck source=common.sh
[[ -v state ]] || source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
set -euo pipefail
umask 077

client_data=${LIBDISCORD_DATA_DIR:-"$data/discord-phoenix"}
site=https://assets.sunbird.tools
platform=linux-x86_64
artifact=libphoenix-$platform.so
desktop_id=tools.sunbird.PhoenixNix
desktop_file=$data/applications/$desktop_id.desktop
icon_file=$data/icons/hicolor/scalable/apps/$desktop_id.svg

fetch() {
  curl -q --proto =https --fail --silent --show-error --connect-timeout 10 \
    --max-time "${3:-30}" --output "$2" "$1"
}

crc32() { gzip -c < "$1" | tail -c8 | od -An -N4 -tu4 | tr -d ' \n'; }
sha256() { sha256sum < "$1" | cut -d' ' -f1; }
elf64() {
  [[ $(od -An -N20 -tx1 "$1" | tr -d ' \n') == 7f454c460201*3e00 ]]
}

activate() {
  local tmp
  tmp=$(mktemp "$state/.selection.XXXXXXXX")
  printf '%s %s\n' "$1" "$2" > "$tmp"
  mv -fT -- "$tmp" "$state/selection"
}

get_pair() {
  local base=$site version url hash size loader_version loader_crc release loader_url package generation
  [[ $channel != prerelease ]] || base=$site/prerelease
  work=$(mktemp -d "$state/.download.XXXXXXXX")
  trap 'rm -rf -- "$work"' EXIT

  fetch "$base/discord.json" "$work/discord.json"
  fetch "$base/version.json" "$work/version.json"
  jq -er --arg p "$platform" '
    .distros[$p]
    | select((.version | type == "string" and test("^[0-9]+(\\.[0-9]+)+$"))
          and (.url | type == "string" and test("^https://[a-z0-9-]+\\.dl2\\.discordapp\\.net/distro/phoenix/[A-Za-z0-9._/-]+$"))
          and (.sha256 | type == "string" and test("^[a-f0-9]{64}$"))
          and (.size | type == "number" and . > 0 and . == floor))
    | [.version, .url, .sha256, .size] | @tsv
  ' "$work/discord.json" > "$work/pin" || die "No valid recommended Phoenix build for $channel."
  read -r version url hash size < "$work/pin"
  jq -er --arg p "$platform" --arg v "$version" --arg f "$artifact" '
    (.discord_loaders[$v] // null) as $mapped
    | (if $mapped then [$mapped.version, $mapped.crcs[$p], $mapped.release]
       else [.loader, .loader_crcs[$f], "-"] end)
    | select((.[0] | type == "string" and test("^[A-Za-z0-9][A-Za-z0-9.-]+$"))
          and (.[1] | type == "number" and . >= 0 and . <= 4294967295 and . == floor)
          and (.[2] | type == "string" and test("^(-|v[0-9]+\\.[0-9]+\\.[0-9]+)$")))
    | @tsv
  ' "$work/version.json" > "$work/loader" || die "No valid Sunbird loader for Phoenix $version."
  read -r loader_version loader_crc release < "$work/loader"
  loader_url=$base/plugins/$artifact
  [[ $release == - ]] || loader_url=$site/loaders/$release/$artifact

  if select_pair && [[ -f $loader_dir/channel && $(< "$loader_dir/channel") == "$channel" &&
        -f $loader_dir/phoenix.version && $(< "$loader_dir/phoenix.version") == "$version" &&
        $(< "$loader_dir/version") == "$loader_version" &&
        $(crc32 "$loader_dir/libphoenix.so") == "$loader_crc" ]]; then
    printf 'Already on compatible pair: Phoenix %s / Sunbird %s.\n' "$version" "$loader_version"
    return
  fi

  mkdir "$work/pair"
  fetch "$loader_url" "$work/pair/libphoenix.so" 90
  elf64 "$work/pair/libphoenix.so" && [[ $(crc32 "$work/pair/libphoenix.so") == "$loader_crc" ]] ||
    die 'Sunbird loader failed ELF/CRC-32 verification.'
  printf '%s\n' "$loader_version" > "$work/pair/version"
  printf '%s\n' "$channel" > "$work/pair/channel"

  if select_pair && [[ -f $loader_dir/phoenix.sha256 && $(< "$loader_dir/phoenix.sha256") == "$hash" ]]; then
    cp -a --reflink=auto -- "$app_dir" "$work/pair/discord"
  else
    package=$work/phoenix.distro
    printf 'Downloading recommended Phoenix %s (%s)…\n' "$version" "$channel"
    fetch "$url" "$package" 600
    [[ $(stat -c %s -- "$package") == "$size" && $(sha256 "$package") == "$hash" ]] ||
      die 'Phoenix download failed size/SHA-256 verification.'
    mkdir "$work/pair/discord"
    brotli -dc < "$package" |
      tar -x --no-same-owner --no-same-permissions -C "$work/pair/discord" --strip-components=1 files
  fi
  if ! app=$(app_in "$work/pair/discord") || ! elf64 "$app"; then
    die 'Phoenix archive does not contain the expected x86-64 executable.'
  fi
  # A retained pair is not an upstream-managed install. Do not stage upstream
  # launcher updates into it, even when reusing an older local copy.
  rm -f -- "$work/pair/discord/.install-discord"
  printf '%s\n' "$version" > "$work/pair/phoenix.version"
  printf '%s\n' "$hash" > "$work/pair/phoenix.sha256"

  generation=$(mktemp -d "$state/pair.XXXXXXXX")
  mv -T -- "$work/pair" "$generation"
  activate "${generation##*/}" "$current"
  printf 'Selected Phoenix %s / Sunbird %s.\n' "$version" "$loader_version"
}

register_desktop() {
  local target
  for target in "$desktop_file" "$icon_file"; do
    if [[ -e $target || -L $target ]]; then
      [[ $(readlink -- "$target" || true) == "$state/desktop-root/"* ]] ||
        die "Refusing to overwrite an unrelated file: $target"
    fi
  done
  # Register a GC root for the absolute Exec even without a Nix profile.
  nix-store --realise --add-root "$state/desktop-root" "$SUNBIRD_DESKTOP_PACKAGE" >/dev/null
  mkdir -p -- "${desktop_file%/*}" "${icon_file%/*}"
  ln -sfnT -- "$state/desktop-root/share/applications/$desktop_id.desktop" "$desktop_file"
  ln -sfnT -- "$state/desktop-root/share/icons/hicolor/scalable/apps/$desktop_id.svg" "$icon_file"
  printf 'Desktop entry: %s\n' "$desktop_file"
}

remove_integration() {
  local target
  for target in "$desktop_file" "$icon_file"; do
    if [[ $(readlink -- "$target" || true) == "$state/desktop-root/"* ]]; then rm -- "$target"; fi
  done
  [[ ! -L $state/desktop-root ]] || rm -- "$state/desktop-root"
  printf 'Local desktop entry removed. Installed pairs and client data were kept.\n'
}

mode=${1:-}
shift
case "$mode ${1:-}" in
  'install --help'|'update --help'|'rollback --help')
    printf '%s\n' \
      'nix run github:Yuna404/SunbirdFlake#install -- [--channel stable|prerelease]' \
      'nix run github:Yuna404/SunbirdFlake#install -- --remove-desktop' \
      'nix run github:Yuna404/SunbirdFlake#update -- [--channel stable|prerelease]' \
      'nix run github:Yuna404/SunbirdFlake#rollback'
    exit 0 ;;
esac
channel='' action=''
while (( $# )); do
  case "$mode $1" in
    'install --remove-desktop'|'update --rollback') action=$1 ;;
    'install --channel'|'update --channel')
      channel=${2:-}
      [[ $channel == stable || $channel == prerelease ]] || die 'Expected stable or prerelease.'
      shift ;;
    *) die 'Invalid argument. Use --help.' ;;
  esac
  shift
done
[[ -z $action || -z $channel ]] || die 'Use the action by itself.'

prepare_state
exec 9>"$state/session.lock"
flock -n 9 || die 'Quit Discord Phoenix before installing, updating or rolling back.'
current=legacy previous=-
if [[ -f $state/selection ]]; then
  read -r current previous < "$state/selection"
fi

case "$mode $action" in
  'install --remove-desktop') remove_integration ;;
  'update --rollback'|'rollback ')
    if [[ $previous == legacy ]]; then
      app_in "$legacy_app" >/dev/null && [[ -s $legacy_loader/libphoenix.so && -s $legacy_loader/version ]] ||
        die 'The original legacy pair is not available.'
    elif [[ $previous =~ ^pair\.[a-zA-Z0-9]+$ ]]; then
      app_in "$state/$previous/discord" >/dev/null &&
        [[ -s $state/$previous/libphoenix.so && -s $state/$previous/version ]] ||
        die 'The previous pair is incomplete.'
    else
      die 'No previous pair is recorded.'
    fi
    activate "$previous" "$current"
    printf 'Previous pair selected: %s.\n' "$previous" ;;
  'install '|'update ')
    if [[ $mode == update || -n $channel ]] || ! select_pair; then
      if [[ $current == legacy ]] && ! select_pair; then current=-; fi
      if [[ -z $channel ]] && select_pair && [[ -s $loader_dir/channel ]]; then
        read -r channel < "$loader_dir/channel"
      fi
      if [[ -z $channel ]]; then
        channel=$(awk -F= '/^[[:space:]]*channel[[:space:]]*=/{gsub(/[[:space:]]/, "", $2); c=$2} END{print c}' \
          "$client_data/sunbird/launcher.conf" 2>/dev/null || true)
      fi
      [[ $channel == prerelease ]] || channel=stable
      get_pair
    else
      printf 'Using existing pair without downloading or changing it.\n'
    fi
    if [[ $mode == install ]]; then
      register_desktop
    fi ;;
  *) die 'Invalid action.' ;;
esac
