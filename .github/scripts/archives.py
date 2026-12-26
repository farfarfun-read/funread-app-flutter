"""Package identical synthetic books in the shared instrumentation APK."""
import subprocess
import wave
from pathlib import Path
from struct import pack
from tempfile import TemporaryDirectory
from zipfile import ZipFile, ZipInfo
from zlib import compress, crc32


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
with ZipFile(assets / "escape.zip", "w") as archive:
    archive.writestr(entry, data)
    archive.writestr("../outside.txt", data)
with ZipFile(assets / "links.zip", "w") as archive:
    link = ZipInfo("link")
    link.create_system = 3
    link.external_attr = 0o120777 << 16
    archive.writestr(link, "../outside.txt")
(assets / "crc.zip").write_bytes((assets / "ci.zip").read_bytes().replace(data, b"x" + data[1:]))
with TemporaryDirectory() as folder:
    Path(folder, entry).write_bytes(data)
    subprocess.run(["7z", "a", assets / "ci.7z", entry], cwd=folder, check=True)


def umd(path, title, author, kind, rows):
    result = bytearray(pack("<I", 0xde9a9b89))

    def section(tag, payload):
        result.extend(pack("<cHBB", b"#", tag, 0, 5 + len(payload)) + payload)

    def block(key, payload):
        result.extend(pack("<cII", b"$", key, 9 + len(payload)) + payload)

    section(1, b"\1\0\0")
    for tag, field in [(2, title), (3, author), (7, kind)]:
        section(tag, field.encode("utf-16le"))
    body, titles, offsets = bytearray(), bytearray(), bytearray()
    for heading, text in rows:
        name = heading.encode("utf-16le")
        titles.extend(bytes([len(name)]) + name)
        offsets.extend(pack("<I", len(body)))
        body.extend(text.encode("utf-16le"))
    section(11, pack("<I", len(body)))
    for tag, payload in [(131, offsets), (132, titles)]:
        section(tag, pack("<I", tag))
        block(tag, payload)
    ids = []
    for i in range(0, len(body), 32768):
        ids.append(pack("<I", i))
        block(i, compress(body[i:i+32768]))
        section(241, bytes(16))
    section(129, bytes(4))
    block(0, b"".join(reversed(ids)))
    section(130, b"\1" + bytes(4))
    block(0, bytes.fromhex("ffd8ffe00002ffd9"))
    section(12, pack("<I", len(result) + 9))
    # v1.3.1 reads one byte beyond the end record.
    path.write_bytes(result + b"\0")


umd(assets / "ci.umd", "离线 UMD 😀", "作者 雪", "样本", [
    ("第一章 雪😀", "行\u2029" * 8191 + "甲😀乙"),
    ("第二章\u2029续", ""),
    ("终章", "雪\u2028行\u2029\u2029结束"),
])
umd(assets / "reverse.umd", "UMD", "author", "novel", [("A", "alpha"), ("B", "beta")])
