#!/usr/bin/env bash
# Offline integration test. The synthetic ELF headers are never executed.
set -euo pipefail
root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
export HOME=$root/home XDG_DATA_HOME=$root/data XDG_STATE_HOME=$root/state
export LIBDISCORD_DATA_DIR=$root/client FIXTURE=$root SUNBIRD_DESKTOP_PACKAGE=$root/desktop
export PATH=$root/tools:$PATH
mkdir -p "$HOME" "$root/tools" "$root/archive/files/bin" \
  "$SUNBIRD_DESKTOP_PACKAGE/share/"{applications,icons/hicolor/scalable/apps}
touch "$SUNBIRD_DESKTOP_PACKAGE/share/applications/tools.sunbird.PhoenixNix.desktop" \
  "$SUNBIRD_DESKTOP_PACKAGE/share/icons/hicolor/scalable/apps/tools.sunbird.PhoenixNix.svg"

printf '#!%s\n' "$BASH" >"$root/tools/nix-store"
cat >>"$root/tools/nix-store" <<'EOF'
set -eu
[[ $1 == --realise && $2 == --add-root ]]
ln -sT -- "$4" "$3"
EOF
printf '#!%s\n' "$BASH" >"$root/tools/curl"
cat >>"$root/tools/curl" <<'EOF'
set -eu
while (( $# > 1 )); do
  if [[ $1 == --output ]]; then out=$2; shift; fi
  shift
done
case $1 in
  https://assets.sunbird.tools/prerelease/*) path=prerelease/${1##*/} ;;
  https://assets.sunbird.tools/*) path=stable/${1##*/} ;;
  https://fixture.dl2.discordapp.net/distro/phoenix/*) path=${1##*/}/package ;;
  *) exit 1 ;;
esac
cp -- "$FIXTURE/$path" "$out"
EOF
chmod +x "$root/tools/"*
for channel in stable prerelease; do
  mkdir "$root/$channel"
  version=2.0.2 loader=1.0.0
  if [[ $channel == prerelease ]]; then version=2.0.3 loader=1.1.0-pre.1; fi
  artifact=libphoenix-linux-x86_64.so
  printf '\177ELF\002\001\001\000\000\000\000\000\000\000\000\000\000\000\076\000%s' "$version" >"$root/archive/files/bin/discord-phoenix"
  chmod +x "$root/archive/files/bin/discord-phoenix"
  tar -c -C "$root/archive" files | brotli >"$root/$channel/package"
  hash=$(sha256sum <"$root/$channel/package" | cut -d' ' -f1)
  size=$(stat -c %s "$root/$channel/package")
  jq -n --arg channel "$channel" --arg version "$version" --arg hash "$hash" --argjson size "$size" \
    '{distros: {"linux-x86_64": {version: $version, size: $size, sha256: $hash, url: ("https://fixture.dl2.discordapp.net/distro/phoenix/" + $channel)}}}' \
    >"$root/$channel/discord.json"
  cp "$root/archive/files/bin/discord-phoenix" "$root/$channel/$artifact"
  crc=$(gzip -c <"$root/$channel/$artifact" | tail -c8 | od -An -N4 -tu4 | tr -d ' \n')
  jq -n --arg version "$loader" --arg file "$artifact" --argjson crc "$crc" \
    '{loader: $version, loader_crcs: {($file): $crc}}' >"$root/$channel/version.json"
done

manage=$(dirname "${BASH_SOURCE[0]}")/manage.sh
state=$XDG_STATE_HOME/sunbird-flake
selection=$state/selection
bash "$manage" install
[[ -f $XDG_DATA_HOME/applications/tools.sunbird.PhoenixNix.desktop ]]
initial=$(<"$selection")
read -r stable previous <<<"$initial"
[[ $previous == - && $(<"$state/$stable/channel") == stable ]]
[[ $(<"$state/$stable/phoenix.version") == 2.0.2 && ! -e $state/$stable/discord/.install-discord ]]
bash "$manage" update
[[ $(<"$selection") == "$initial" ]]

for artifact in libphoenix-linux-x86_64.so package; do
  file=$root/prerelease/$artifact
  # Same-length corruption tests the checksum rather than only the size.
  cp "$file" "$file.good"
  printf '\001' | dd status=none of="$file" bs=1 seek=20 conv=notrunc
  if bash "$manage" update --channel prerelease; then exit 1; fi
  [[ $(<"$selection") == "$initial" ]]
  mv "$file.good" "$file"
done

bash "$manage" update --channel prerelease
read -r beta previous <"$selection"
[[ $previous == "$stable" && $(<"$state/$beta/channel") == prerelease ]]
bash "$manage" rollback
[[ $(<"$selection") == "$stable $beta" ]]
bash "$manage" update --rollback
[[ $(<"$selection") == "$beta $stable" ]]
bash "$manage" install --remove-desktop
[[ ! -e $XDG_DATA_HOME/applications/tools.sunbird.PhoenixNix.desktop && -d $state/$beta ]]
