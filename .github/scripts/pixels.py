"""Report every changed pixel, with a second baseline capture to expose unstable regions."""
from pathlib import Path
import sys

from PIL import Image, ImageChops

root = Path(sys.argv[1])
for screen in ("records", "bookmarks", "favorites"):
    original = Image.open(root / f"original-{screen}.png").convert("RGB")
    for phase in ("repeat", "upgrade"):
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
