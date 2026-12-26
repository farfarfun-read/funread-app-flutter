#!/usr/bin/env bash
set -euo pipefail
[[ "$GITHUB_ACTIONS" == true ]]
# Build the compatibility site from source. The v1.3.1 static snapshot fails at startup.
(
  cd android/modules/web
  npx --yes --package=pnpm@9.15.9 -c 'pnpm install --frozen-lockfile && pnpm build'
)
cd browser
sudo apt-get update -qq
sudo apt-get install -y fonts-noto-cjk fonts-noto-color-emoji fonts-noto-core
python3 -m pip install fonttools
mkdir -p fonts textures schemas
for kind in book rss; do
  cp "../android/modules/web/src/config/${kind}SourceEditConfig.ts" fields.mjs
  node --input-type=module -e 'import fields from "./fields.mjs"; console.log(JSON.stringify(fields))' > "schemas/$kind.json"
done
cp ../android/modules/web/src/assets/imgs/themes/*.png textures/
python3 - <<'PY'
from fontTools.ttLib import TTCollection, TTFont
from shutil import copyfile
missing = set(map(ord, "⌃⌘⌥⇧"))
for family in ["NotoSansSymbols", "NotoSansSymbols2"]:
    name = f"{family}-Regular.ttf"
    path = f"/usr/share/fonts/truetype/noto/{name}"
    missing.difference_update(TTFont(path).getBestCmap())
    copyfile(path, f"fonts/{name}")
assert not missing, missing
icons = TTFont("../android/modules/web/src/assets/fonts/iconfont.woff")
assert {58905, 58971, 58892, 58914, 58915, 58920, 58913} <= icons.getBestCmap().keys()
icons.flavor = None
icons.save("fonts/ReaderIcons.ttf")
for family in ["Sans", "Serif"]:
    name = f"Noto{family}CJKsc-Regular"
    fonts = TTCollection(f"/usr/share/fonts/opentype/noto/Noto{family}CJK-Regular.ttc").fonts
    next(f for f in fonts if f["name"].getDebugName(6) == name).save(f"fonts/{name}.otf")
PY
cp /usr/share/fonts/truetype/noto/NotoColorEmoji.ttf fonts/
flutter pub get
flutter analyze --no-pub
flutter build web --release --no-pub --no-web-resources-cdn --base-href /flutter/
node build_help.cjs
cp /usr/share/doc/fonts-noto-cjk/copyright build/web/COPYRIGHT-CJK.txt
cp /usr/share/doc/fonts-noto-color-emoji/copyright build/web/COPYRIGHT-Emoji.txt
cp /usr/share/doc/fonts-noto-core/copyright build/web/COPYRIGHT-Symbols.txt
