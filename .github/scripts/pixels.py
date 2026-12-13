"""Report every changed pixel, with a second baseline capture to expose unstable regions."""
from pathlib import Path
import sys

from PIL import Image, ImageChops

root = Path(sys.argv[1])
for screen in ("records", "bookmarks", "favorites", "subscriptions", "info", "chapters", "reader", "grid", "auto", "keys", "padding", "edit", "edited"):
    # The reader's first launch includes the touch guide. Later launches resume on page two.
    # The editor alternates between the old and renamed title each time it saves.
    for phase in ("repeat", "warm", "upgrade"):
        resumed = screen in ("reader", "grid", "auto", "keys", "padding") or (screen in ("edit", "edited") and phase != "warm")
        baseline = "repeat" if resumed else "original"
        if phase == baseline:
            continue
        original = Image.open(root / f"{baseline}-{screen}.png").convert("RGB")
        other = Image.open(root / f"{phase}-{screen}.png").convert("RGB")
        if other.size != original.size:
            raise ValueError(f"{screen} size changed from {original.size} to {other.size}")
        diff = ImageChops.difference(original, other)
        diff.save(root / f"{phase}-{screen}-diff.png")
        r, g, b = diff.split()
        changed = ImageChops.lighter(r, ImageChops.lighter(g, b))
        total = original.width * original.height
        count = total - changed.histogram()[0]
        print(f"{phase} {screen} changed {count}/{total} pixels, bounds {diff.getbbox()}")
        if screen in ("info", "chapters", "reader", "grid", "auto", "keys", "padding", "edit", "edited"):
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
            raise ValueError(f"Missing visible body text on {screen}")
