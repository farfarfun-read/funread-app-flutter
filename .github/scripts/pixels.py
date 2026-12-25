"""Report every changed pixel, with a second baseline capture to expose unstable regions."""
from pathlib import Path
import sys

from PIL import Image, ImageChops

root = Path(sys.argv[1])
failures = []
reader_panels = ("reader", "grid", "readerMenu", "readerBrowser", "readerChapter", "readerCloud", "readerCache", "readerSimulation", "auto", "pageAnimation", "imageStyle", "playback", "playbackTimer", "keys", "readerSearch", "readerStyle", "fontList", "systemFont", "readerIndent", "readerBackground", "readerStyleName", "readerSettings", "keepLight", "padding", "tips", "aloudConfig", "aloudEnabled", "aloudDisabled", "effective", "chapterEditor", "chapterTitle")
screens = ("records", "bookmarks", "bookmarkEditor", "bookmarkEditorLater", "favorites", "rssHistory", "subscriptions", "cache", "exportType", "exportName", "exportCharset", "exportSection", "exportSectionReopened", "dictionary", "dictionaryLater", "dictEdit", "about", "update", "markdown", "crashes", "plainText", "textList", "photo", "photoZoom", "waitProgress", "lookup", "tocRules", "tocRulesLater", "tocEdit", "tocPicker", "sourceList", "changeBook", "changeChapter", "changeToc", "changeCover", "sourceLogin", "webLogin", "sourceGroups", "sourceGroupName", "pickSource", "rssList", "rssReading", "rssShelfLink", "rssReopened", "rssFavoriteEdit", "replaceList", "replaceEdit", "sourceEdit", "rssEdit", "sourceVariable", "rssVariable", "bookVariable", "urlOption", "ttsEditor", "serverEditor", "servers", "checkSource", "restoreIgnore", "backupSettings", "webDavDevice", "uploadRule", "coverConfig", "coverRule", "themes", "themeSettings", "iconPicker", "fontScale", "backgroundActions", "backgroundBlur", "themeName", "welcomeConfig", "welcomeImage", "cleanCache", "otherSettings", "languagePicker", "clearWebViewData", "shrinkDatabase", "localFiles", "remoteFiles", "fileManager", "filePicker", "fileActions", "qrScan", "manualPath", "folderPicker", "speechEngines", "speechEnginesLater", "audio", "audioTimer", "importSources", "importGroup", "importCode", "shelfLink", "openUrl", "deleteSource", "verification", "browser", "scopeGroups", "scopeSources", "searchHistory", "shelfManage", "bookGroups", "bookGroupSelect", "bookGroupEdit", "mangaInk", "mangaColor", "mangaFooter", "info", "chapters", *reader_panels, "edit", "edited")
for screen in sys.argv[2:] or screens:
    # The reader's first launch includes the touch guide. Later launches resume on page two.
    # The editor alternates between the old and renamed title each time it saves.
    for phase in ("repeat", "warm", "upgrade"):
        resumed = screen in reader_panels or (screen in ("edit", "edited") and phase != "warm")
        baseline = "repeat" if resumed else "original"
        if phase == baseline:
            continue
        try:
            original = Image.open(root / f"{baseline}-{screen}.png").convert("RGB")
            other = Image.open(root / f"{phase}-{screen}.png").convert("RGB")
        except OSError as error:
            failures.append(f"{phase} missing or unreadable {screen}: {error}")
            continue
        if other.size != original.size:
            raise ValueError(f"{screen} size changed from {original.size} to {other.size}")
        diff = ImageChops.difference(original, other)
        diff.save(root / f"{phase}-{screen}-diff.png")
        r, g, b = diff.split()
        changed = ImageChops.lighter(r, ImageChops.lighter(g, b))
        total = original.width * original.height
        count = total - changed.histogram()[0]
        print(f"{phase} {screen} changed {count}/{total} pixels, bounds {diff.getbbox()}")
        if screen == "rssFavoriteEdit":
            # Sample the blank right side of both fields, away from text and buttons.
            def rules(frame):
                x = frame.width * 3 // 4
                return [y for y in range(frame.height * 2 // 5, frame.height * 3 // 5)
                        if frame.getpixel((x, y))[0] < 200]

            expected, actual = rules(original), rules(other)
            if len(expected) != 2 or actual != expected:
                failures.append(f"{phase} {screen} underline rows {actual}, original {expected}")
        if screen in ("photo", "photoZoom"):
            # A strip of the About activity is visible outside the dialog on every side.
            try:
                body, bounds = [
                    tuple(map(int, (root / f"{stage}-{screen}.txt").read_text().split()))
                    for stage in (baseline, phase)
                ]
                left, top, right, bottom = body
            except (OSError, ValueError) as error:
                failures.append(f"{phase} invalid {screen} bounds {error}")
                continue
            if bounds != body or not (0 <= left < right <= original.width and 0 <= top < bottom <= original.height):
                failures.append(f"{phase} {screen} bounds {bounds}, original {body}")
                continue
            print(f"{phase} {screen} comparing entire image view at {body}")
            colors = original.crop(body).getcolors(maxcolors=total)
            if not {(255, 255, 0), (0, 0, 255)}.issubset({rgb for n, rgb in colors if n > 100}):
                failures.append(f"{baseline} missing photo bands on {screen}")
            if diff.crop(body).getbbox():
                failures.append(f"{phase} changed image pixels on {screen}")
            continue
        if screen == "mangaMenu":
            center = (0, original.height // 3, original.width, original.height * 2 // 3)
            if diff.crop(center).getbbox():
                failures.append(f"{phase} changed comic behind controls")
            continue
        if screen in ("mangaView", "mangaTint"):
            # The clock and battery footer is dynamic. Require every comic pixel above it.
            body = (0, 0, original.width, original.height * 9 // 10)
            if diff.crop(body).getbbox():
                failures.append(f"{phase} changed image pixels on {screen}")
            continue
        # Semantics can expose a working button before the Android icon has been decoded.
        icon_centers = {
            "dictionary": [(258, 106), (294, 106)],
            "tocRules": [(250, 114)],
            "sourceList": [(250, 140)],
            "rssList": [(250, 114)],
            "replaceList": [(250, 106)],
            "auto": [(40, 548), (120, 548), (200, 548), (280, 548)],
            "playback": [(46, 549), (122, 549), (198, 549), (274, 549)],
            "speechEngines": [(242, 202), (278, 202)],
        }
        for x, y in icon_centers.get(screen.removesuffix("Later"), []):
            region = ((x - 12) * original.width // 320, (y - 12) * original.height // 640,
                      (x + 12) * original.width // 320, (y + 12) * original.height // 640)
            ink = [sum(frame.crop(region).convert("L").histogram()[:170]) for frame in (original, other)]
            print(f"{phase} {screen} icon {x} dark pixels {ink[1]}, original {ink[0]}")
            if not ink[0] or ink[1] < ink[0] / 2:
                failures.append(f"{phase} missing icon on {screen} at ({x}, {y})")
        if screen.removesuffix("Later") == "bookmarkEditor":
            # The dimmed activity alone has many dark pixels even if the dialog never appeared.
            region = (original.width // 4, original.height * 2 // 5,
                      original.width * 3 // 4, original.height * 3 // 5)
            light = [sum(frame.crop(region).convert("L").histogram()[220:]) for frame in (original, other)]
            print(f"{phase} {screen} light editor pixels {light[1]}, original {light[0]}")
            if not light[0] or light[1] < light[0] / 2:
                failures.append(f"{phase} missing bookmark editor on {screen}")
        if screen in ("edit", "edited", "bookGroupEdit"):
            if screen == "bookGroupEdit":
                # Top corners of the group artwork, excluding the toolbar and form fields.
                region = (original.width * 12 // 100, original.height * 39 // 100,
                          original.width * 39 // 100, original.height * 44 // 100)
            else:
                region = (original.width // 40, original.height * 14 // 100,
                          original.width * 28 // 100, original.height * 32 // 100)
            ink = [sum(frame.crop(region).convert("L").histogram()[:170]) for frame in (original, other)]
            print(f"{phase} {screen} dark cover pixels {ink[1]}, original {ink[0]}")
            if not ink[0] or ink[1] < ink[0] / 3:
                failures.append(f"{phase} missing default cover on {screen}")
        if screen in ("readerChapter", "readerBrowser", "readerCloud", "deleteSource"):
            # The modal is the only bright surface over the dimmed reader or link prompt.
            boxes = [frame.convert("L").point(lambda p: 255 if p > 215 else 0)
                     .crop((0, frame.height // 4, frame.width, frame.height * 3 // 4)).getbbox()
                     for frame in (original, other)]
            expected, actual = boxes
            print(f"{phase} {screen} alert bounds {actual}, original {expected}")
            if not expected or not actual or actual[0::2] != expected[0::2]:
                failures.append(f"{phase} wrong dialog width on {screen}")
            elif any(abs(a - b) > 2 for a, b in zip(actual[1::2], expected[1::2])):
                failures.append(f"{phase} changed dialog height or text wrapping on {screen}")
        if screen in ("shelfLink", "rssShelfLink"):
            # Sample the blank strip between the spinner and Cancel against the dimmed window.
            edges = []
            for frame in (original, other):
                x = frame.width * 3 // 5
                strip = frame.crop((x, 0, x + 1, frame.height)).convert("L")
                bright = [y for y in range(frame.height // 4, frame.height * 3 // 4)
                          if strip.getpixel((0, y)) > 210]
                edges.append((bright[0], bright[-1]) if bright else None)
            print(f"{phase} {screen} vertical bounds {edges[1]}, original {edges[0]}")
            if not edges[0] or edges[1] != edges[0]:
                failures.append(f"{phase} wrong loading window height on {screen}")
        if screen == "waitProgress":
            # Spinner phase varies. Check the message in the light dialog, not the dimmed activity.
            region = (original.width * 2 // 5, original.height * 46 // 100,
                      original.width * 3 // 4, original.height // 2)
            for frame in (original, other):
                low, high = frame.crop(region).convert("L").getextrema()
                if high < 220 or high - low < 50:
                    failures.append(f"{phase} missing progress label")
            continue
        if screen == "qrScan":
            # Camera frames vary independently of the static toolbar.
            toolbar = changed.crop((0, 24, original.width, 80))
            print(f"{phase} qrScan toolbar changed {toolbar.width * toolbar.height - toolbar.histogram()[0]} pixels")
            for left, right in [(8, 48), (72, 200), (238, 316)]:
                for frame in (original, other):
                    low, high = frame.crop((left, 36, right, 68)).convert("L").getextrema()
                    if high - low < 40:
                        failures.append(f"{phase} missing scanner toolbar content at {left}")
            continue
        if screen in ("rssHistory", "info", "chapters", "reader", "grid", "readerMenu", "readerBrowser", "readerChapter", "readerCloud", "readerCache", "readerSimulation", "auto", "playback", "playbackTimer", "keys", "readerSearch", "readerStyle", "fontList", "systemFont", "readerIndent", "readerBackground", "readerStyleName", "readerSettings", "keepLight", "padding", "tips", "aloudConfig", "aloudEnabled", "aloudDisabled", "effective", "chapterEditor", "edit", "edited"):
            continue
        # The fixture contains text on a light surface. A white-on-white regression
        # can pass the accessibility checks while leaving all labels unreadable.
        top = original.height // 5 if screen == "bookmarks" else original.height * 3 // 20
        region = (0, top, original.width, original.height // 2)
        def dark_pixels(frame):
            return sum(frame.crop(region).convert("L").histogram()[:170])
        reference = dark_pixels(original)
        actual = dark_pixels(other)
        print(f"{phase} {screen} dark body pixels {actual}, original {reference}")
        if not reference or actual < reference / 3:
            failures.append(f"{phase} missing visible body text on {screen}")
if failures:
    raise ValueError(", ".join(failures))
