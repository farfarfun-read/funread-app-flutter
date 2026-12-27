#!/usr/bin/env bash
set -euo pipefail
root="$HOME/.cache/funread-noto"
share="$root/usr/share"
if [[ "$1" != true ]]; then
  mkdir -p "$root"
  cd "$(mktemp -d)"
  packages=(fonts-noto-cjk fonts-noto-color-emoji fonts-noto-core fonts-noto-mono)
  if ! timeout 60s apt-get download "${packages[@]}"; then
    sudo timeout 60s apt-get -o Acquire::Retries=1 update -qq
    timeout 60s apt-get download "${packages[@]}"
  fi
  for deb in *.deb; do dpkg-deb -x "$deb" "$root"; done
fi
for pkg in cjk color-emoji core mono; do test -s "$share/doc/fonts-noto-$pkg/copyright"; done
test -s "$share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"
test -s "$share/fonts/truetype/noto/NotoColorEmoji.ttf"
test -s "$share/fonts/truetype/noto/NotoSansSymbols2-Regular.ttf"
mkdir -p "$HOME/.local/share/fonts"
ln -s "$share/fonts" "$HOME/.local/share/fonts/funread"
fc-cache "$HOME/.local/share/fonts/funread"
echo "NOTO_SHARE=$share" >> "$GITHUB_ENV"
