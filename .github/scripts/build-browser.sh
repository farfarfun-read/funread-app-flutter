#!/usr/bin/env bash
set -euo pipefail
[[ "$GITHUB_ACTIONS" == true ]]
cd browser
python3 -m pip install fonttools
mkdir -p fonts
npm ci --prefix art --no-fund --no-audit --ignore-scripts
art=art/node_modules/@element-plus/icons-svg
python3 - "$art" "$NOTO_SHARE" <<'PY'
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
templates = []
for code, name in cmap.items():
    filename = re.sub(r"([A-Z])", r"-\1", name).lower() + ".svg"
    svg = SVGPath(Path("art/github.svg")) if name == "github" else SVGPath(Path(sys.argv[1]) / filename)
    x, y, width, height = map(int, svg.root.attrib["viewBox"].split())
    assert x == y == 0 and width == height
    # Preserve the paths for the browser's native SVG rasterizer.
    # Emit only geometry, never scripts, URLs or style from an asset.
    paths = []
    for node in svg.root:
        assert node.tag.rsplit("}", 1)[-1] == "path" and not len(node)
        data = node.attrib["d"]
        assert re.fullmatch(r"[MmZzLlHhVvCcSsQqTtAaEe0-9+.,\s-]+", data)
        paths.append(f'<path d="{data}"/>')
    templates.append(f'<svg id="web-icon-{code}" viewBox="0 0 {width} {height}" fill="currentColor">{"".join(paths)}</svg>')
    scale = 1024 / width
    svg.transform = (scale, 0, 0, -scale, 0, 896)
    pen = TTGlyphPen(None)
    svg.draw(Cu2QuPen(pen, max_err=0.5))
    glyphs[name] = pen.glyph()
    assert glyphs[name].numberOfContours > 0, name
Path("fonts/WebIcons.html").write_text("".join(templates))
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
    path = f"{sys.argv[2]}/fonts/truetype/noto/{name}"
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
    fonts = TTCollection(f"{sys.argv[2]}/fonts/opentype/noto/Noto{family}CJK-Regular.ttc").fonts
    next(f for f in fonts if f["name"].getDebugName(6) == name).save(f"fonts/{name}.otf")
PY
cp "$NOTO_SHARE"/fonts/truetype/noto/NotoColorEmoji.ttf fonts/
cp "$NOTO_SHARE"/fonts/truetype/noto/NotoMono-Regular.ttf fonts/
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter build web --release --no-pub --no-web-resources-cdn --base-href /flutter/
python3 - <<'PY'
import json
from pathlib import Path

# Keep a single copy of the SVG paths alongside the matching Flutter font.
web = Path("build/web")
index = web / "index.html"
html = index.read_text()
assert html.count("<body>") == 1
icons = Path("fonts/WebIcons.html").read_text()
index.write_text(html.replace("<body>", '<body>\n<div hidden aria-hidden="true">' + icons + '</div>'))

# Flutter copies every web renderer, even for a Dart2JS-only build. Check the
# generated targets and loader options before dropping any offline variant.
bootstrap = (web / "flutter_bootstrap.js").read_text()
settings = bootstrap.split("_flutter.buildConfig = ", 1)[1]
config, end = json.JSONDecoder().raw_decode(settings)
builds = [build for build in config["builds"] if build]
if (config.get("useLocalCanvasKit") is not True or not builds or
        any(build.get("compileTarget") != "dart2js" or build.get("renderer") != "canvaskit"
            for build in builds) or "preferWebParagraph" in settings[end:]):
    raise SystemExit("Review the offline renderer list for the new Flutter web configuration")

kit = web / "canvaskit"
for name in ("canvaskit", "chromium/canvaskit"):
    for ext in ("js", "wasm"):
        if not (kit / f"{name}.{ext}").stat().st_size:
            raise SystemExit(f"Empty offline renderer file: {name}.{ext}")
    (kit / f"{name}.js.symbols").unlink(missing_ok=True)
for name in ("skwasm", "skwasm_heavy", "wimp", "webparagraph/canvaskit"):
    for ext in ("js", "wasm", "js.symbols"):
        (kit / f"{name}.{ext}").unlink(missing_ok=True)
PY
node build_help.cjs
cp "$art/LICENSE" build/web/COPYRIGHT-ElementPlus-Icons.txt
cp "$NOTO_SHARE"/doc/fonts-noto-cjk/copyright build/web/COPYRIGHT-CJK.txt
cp "$NOTO_SHARE"/doc/fonts-noto-color-emoji/copyright build/web/COPYRIGHT-Emoji.txt
cp "$NOTO_SHARE"/doc/fonts-noto-core/copyright build/web/COPYRIGHT-Symbols.txt
cp "$NOTO_SHARE"/doc/fonts-noto-mono/copyright build/web/COPYRIGHT-Mono.txt
