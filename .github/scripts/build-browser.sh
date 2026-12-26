#!/usr/bin/env bash
set -euo pipefail
[[ "$GITHUB_ACTIONS" == true ]]
cd browser
sudo apt-get update -qq
sudo apt-get install -y fonts-noto-cjk fonts-noto-color-emoji fonts-noto-core
python3 -m pip install fonttools
mkdir -p fonts
npm ci --prefix art --no-fund --no-audit --ignore-scripts
art=art/node_modules/@element-plus/icons-svg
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

# The reader font, textures and GitHub path come from the v1.3.1 client.
icons = Path("lib/web_icon.dart").read_text()
cmap = {int(code, 16): name for name, code in re.findall(r'static const (\w+) = IconData\((0x[0-9a-f]+),', icons)}
assert len(cmap) == icons.count("IconData(") and "github" in cmap.values()
glyphs = {".notdef": TTGlyphPen(None).glyph()}
for name in cmap.values():
    filename = re.sub(r"([A-Z])", r"-\1", name).lower() + ".svg"
    svg = SVGPath(Path("art/github.svg")) if name == "github" else SVGPath(Path(sys.argv[1]) / filename)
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
icons = TTFont("art/iconfont.woff")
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
