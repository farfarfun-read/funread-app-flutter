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
art=../android/modules/web/node_modules/@element-plus/icons-svg
for kind in book rss; do
  cp "../android/modules/web/src/config/${kind}SourceEditConfig.ts" fields.mjs
  node --input-type=module -e 'import fields from "./fields.mjs"; console.log(JSON.stringify(fields))' > "schemas/$kind.json"
done
cp ../android/modules/web/src/assets/imgs/themes/*.png textures/
python3 - "$art" <<'PY'
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.svgLib.path import SVGPath
from fontTools.ttLib import TTCollection, TTFont
from pathlib import Path
import re
import sys
from shutil import copyfile

# Use the same SVG outlines as BookShelf.vue and the pinned Element Plus build.
shelf = Path("../android/modules/web/src/views/BookShelf.vue").read_text()
github, = re.findall(r'<svg viewBox="0 0 24 24".*?</svg>', shelf, re.S)
icons = Path("lib/web_icon.dart").read_text()
cmap = {int(code, 16): name for name, code in re.findall(r'static const (\w+) = IconData\((0x[0-9a-f]+),', icons)}
assert len(cmap) == icons.count("IconData(") and "github" in cmap.values()
glyphs = {".notdef": TTGlyphPen(None).glyph()}
for name in cmap.values():
    filename = re.sub(r"([A-Z])", r"-\1", name).lower() + ".svg"
    svg = SVGPath.fromstring(github) if name == "github" else SVGPath(Path(sys.argv[1]) / filename)
    x, y, width, height = map(int, svg.root.attrib["viewBox"].split())
    assert x == y == 0 and width == height
    scale = 1024 / width
    svg.transform = (scale, 0, 0, -scale, 0, 896)
    pen = TTGlyphPen(None)
    svg.draw(Cu2QuPen(pen, max_err=0.5))
    glyphs[name] = pen.glyph()
    assert glyphs[name].numberOfContours > 0, name
site = FontBuilder(1024)
site.setupGlyphOrder(list(glyphs))
site.setupCharacterMap(cmap)
site.setupGlyf(glyphs)
site.setupHorizontalMetrics({name: (1024, glyph.xMin) for name, glyph in glyphs.items()})
site.setupHorizontalHeader(ascent=896, descent=-128)
site.setupNameTable(dict(familyName="WebIcons", styleName="Regular", fullName="WebIcons Regular", psName="WebIcons-Regular"))
site.setupOS2(sTypoAscender=896, sTypoDescender=-128, usWinAscent=896, usWinDescent=128)
site.setupPost()
site.save("fonts/WebIcons.ttf")
assert TTFont("fonts/WebIcons.ttf").getBestCmap() == cmap

missing = set(map(ord, "⌃⌘⌥⇧"))
for family in ["NotoSansSymbols", "NotoSansSymbols2"]:
    name = f"{family}-Regular.ttf"
    path = f"/usr/share/fonts/truetype/noto/{name}"
    missing.difference_update(TTFont(path).getBestCmap())
    copyfile(path, f"fonts/{name}")
assert not missing, missing
icons = TTFont("../android/modules/web/src/assets/fonts/iconfont.woff")
assert {58905, 58971, 58892, 58914, 58915, 58920, 58913, 58965, 58975, 58966, 58976,
        58980, 0xe625, 0xe626, 0xe664, 0xe665} <= icons.getBestCmap().keys()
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
cp "$art/LICENSE" build/web/COPYRIGHT-ElementPlus-Icons.txt
cp /usr/share/doc/fonts-noto-cjk/copyright build/web/COPYRIGHT-CJK.txt
cp /usr/share/doc/fonts-noto-color-emoji/copyright build/web/COPYRIGHT-Emoji.txt
cp /usr/share/doc/fonts-noto-core/copyright build/web/COPYRIGHT-Symbols.txt
