"""Package identical synthetic books in the shared instrumentation APK."""
import subprocess
import wave
from pathlib import Path
from struct import pack
from tempfile import TemporaryDirectory
from zipfile import ZipFile
from zlib import crc32


def header(kind, flags=0, fields=b""):
    body = pack("<BHH", kind, flags, len(fields) + 7) + fields
    return pack("<H", crc32(body) & 0xFFFF) + body


assets = Path("android/app/src/androidTest/assets").resolve()
assets.mkdir(parents=True, exist_ok=True)
with wave.open(str(assets / "ci.wav"), "wb") as sound:
    sound.setparams((1, 2, 8000, 0, "NONE", "not compressed"))
    sound.writeframes(bytes(120 * 8000 * 2))
entry = "book.txt"
data = "offline book 雪😀\nsecond".encode()

# RAR 4 store method, one file with DOS attributes.
fields = pack("<IIBII BBHI", len(data), len(data), 2, crc32(data), 0x58210000,
              20, 0x30, len(entry), 0x20) + entry.encode()
(assets / "ci.rar").write_bytes(
    b"Rar!\x1a\x07\x00" + header(0x73, fields=bytes(6)) +
    header(0x74, 0x8000, fields) + data + header(0x7B)
)
with ZipFile(assets / "ci.zip", "w") as archive:
    archive.writestr(entry, data)
with TemporaryDirectory() as folder:
    Path(folder, entry).write_bytes(data)
    subprocess.run(["7z", "a", assets / "ci.7z", entry], cwd=folder, check=True)
