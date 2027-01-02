"""Build synthetic books for the installed Flutter application."""
import json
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


assets = Path("build/fixtures").resolve()
assets.mkdir(parents=True, exist_ok=True)
with ZipFile(assets / "backup.zip", "w") as archive:
    archive.writestr("bookshelf.json", json.dumps([dict(
        bookUrl="content://original/42", origin="loc_book", name="LegacyBook", author="",
        durChapterIndex=1, durChapterPos=0, durChapterTitle="第二章", type=264,
    )]))
    archive.writestr("config.xml", "<map/>")
    archive.writestr("bookSource.json", json.dumps([{
        "bookSourceName": "旧版回放527", "bookSourceUrl": "https://legacy.example.invalid",
        "enable": False, "ruleSearchUrl": "/q?k=searchKey&p=searchPage",
        "ruleSearchList": "li|article", "ruleSearchName": "a@text#旧#新", "ruleBookContent": "$p@text",
    }], ensure_ascii=False))
    archive.writestr("coverRule.json", json.dumps(dict(
        enable=False, searchUrl="https://example.invalid/cover?q={{key}}", coverRule="img@data-src",
    )))
    archive.writestr("servers.json", subprocess.check_output(["node", "-e", """
        const crypto = require('node:crypto');
        const salt = crypto.randomBytes(16), iv = crypto.randomBytes(12);
        const key = crypto.pbkdf2Sync('ciPass', salt, 100000, 32, 'sha256');
        const cipher = crypto.createCipheriv('aes-256-gcm', key, iv);
        const config = JSON.stringify({url:'https://example.invalid/', username:'ci', password:'ciSecret'});
        const data = JSON.stringify([{name:'CIWebDAV', type:'WEBDAV', config}]);
        const bytes = Buffer.concat([salt, iv, cipher.update(data), cipher.final(), cipher.getAuthTag()]);
        process.stdout.write('v2:' + bytes.toString('base64'));
    """]))
(assets / "legacy.txt").write_text("第一章\nBefore\n第二章\nLegacy resumed", encoding="utf-8")

with wave.open(str(assets / "ci.wav"), "wb") as sound:
    sound.setparams((1, 2, 8000, 0, "NONE", "not compressed"))
    sound.writeframes(bytes(120 * 8000 * 2))
entry = "rarbook.txt"
data = "offline book 雪😀\nsecond".encode()

# RAR 4 store method, one file with DOS attributes.
fields = pack("<IIBII BBHI", len(data), len(data), 2, crc32(data), 0x58210000,
              20, 0x30, len(entry), 0x20) + entry.encode()
(assets / "ci.rar").write_bytes(
    b"Rar!\x1a\x07\x00" + header(0x73, fields=bytes(6)) +
    header(0x74, 0x8000, fields) + data + header(0x7B)
)
with ZipFile(assets / "ci.zip", "w") as archive:
    archive.writestr("zipbook.txt", data)
with ZipFile(assets / "escape.zip", "w") as archive:
    archive.writestr("partial.txt", data)
    archive.writestr("../outside.txt", data)
with ZipFile(assets / "shared.zip", "w") as archive:
    # Reuse the first name from the rejected ZIP to expose a partially committed book.
    archive.writestr("books/partial.txt", "Shared archive 雪😀\n恢复成功")
    archive.writestr("books/info.bin", b"ignored")
with ZipFile(assets / "links.zip", "w") as archive:
    link = ZipInfo("link")
    link.create_system = 3
    link.external_attr = 0o120777 << 16
    archive.writestr(link, "../outside.txt")
(assets / "crc.zip").write_bytes((assets / "ci.zip").read_bytes().replace(data, b"x" + data[1:]))
with TemporaryDirectory() as folder:
    Path(folder, "sevenbook.txt").write_bytes(data)
    subprocess.run(["7z", "a", assets / "ci.7z", "sevenbook.txt"], cwd=folder, check=True)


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


# Exercise both spine navigation and a byte-for-byte cover download.
def png_chunk(tag, body):
    return pack(">I", len(body)) + tag + body + pack(">I", crc32(tag + body))


cover = (b"\x89PNG\r\n\x1a\n" + png_chunk(b"IHDR", pack(">IIBBBBB", 1, 1, 8, 2, 0, 0, 0)) +
         png_chunk(b"IDAT", compress(b"\0\x12\x34\x56")) + png_chunk(b"IEND", b""))
(assets / "cover.png").write_bytes(cover)
with ZipFile(assets / "ci.epub", "w") as archive:
    archive.writestr("mimetype", "application/epub+zip")
    archive.writestr("META-INF/container.xml", """<container><rootfiles>
        <rootfile full-path="OPS/book.opf" media-type="application/oebps-package+xml"/>
        </rootfiles></container>""")
    archive.writestr("OPS/book.opf", """<package version="3.0" xmlns:dc="http://purl.org/dc/elements/1.1/">
        <metadata><dc:title>雪 &amp; 书</dc:title><dc:creator>作者</dc:creator></metadata>
        <manifest>
          <item id="a" href="one.xhtml" media-type="application/xhtml+xml"/>
          <item id="b" href="two.xhtml" media-type="application/xhtml+xml"/>
          <item id="n" href="nav.xhtml" properties="nav" media-type="application/xhtml+xml"/>
          <item id="c" href="cover.png" properties="cover-image" media-type="image/png"/>
        </manifest><spine><itemref idref="a"/><itemref idref="b"/></spine></package>""")
    archive.writestr("OPS/nav.xhtml", """<html xmlns:epub="http://www.idpf.org/2007/ops"><body>
        <nav epub:type="toc"><ol><li><a href="one.xhtml">初雪</a></li>
        <li><a href="two.xhtml">晴天</a></li></ol></nav></body></html>""")
    archive.writestr("OPS/one.xhtml", """<html><head><title>hidden-title</title></head><body>
        <script>hidden-script</script><style>hidden-css</style><span style="display:none">hidden-ad</span>
        <h2>冬日小记</h2><p>落雪😀</p><p><ruby>山<rp>（</rp><rt>shān</rt><rp>）</rp></ruby>路</p>
        <img src="cover.png"/><p>雪后初晴</p></body></html>""")
    archive.writestr("OPS/two.xhtml", "<html><body><p>春光明媚</p></body></html>")
    archive.writestr("OPS/cover.png", cover)


def kindle_index(tags, label, values):
    # A KF8 INDX with one control byte and one row. All offsets fit in one VWI byte.
    root = b"INDX" + pack(">I16xI28x", 56, 1)
    root += b"TAGX" + pack(">II", 12 + len(tags), 1) + tags
    row = bytes([len(label)]) + label + bytes([(1 << (len(tags) // 4)) - 1])
    row += bytes(value | 128 for value in values)
    record = b"INDX" + pack(">16xII", 28 + len(row), 1) + row + b"IDXT" + pack(">H", 28)
    return [root, record]


def kindle(kf8):
    header = bytearray(264 if kf8 else 248)
    header[16:20] = b"MOBI"
    header[20:40] = pack(">IIIII", len(header) - 16, 2, 65001, 1, 8 if kf8 else 6)
    header[244:248] = pack(">i", -1)  # No NCX. Chapters come from the sections.
    if kf8:
        skeleton = b"<p></p>"
        text = "插入的片段😀".encode()
        pages = [skeleton + text]
        header[248:256] = pack(">II", 4, 2)  # Fragment and skeleton index roots.
        indices = kindle_index(bytes([1, 1, 1, 0, 6, 2, 2, 0]), b"0", [1, 0, len(skeleton)])
        # Fragment ID, byte range and selector offset (tag 2) are all required.
        indices += kindle_index(bytes([4, 1, 1, 0, 6, 2, 2, 0, 2, 1, 4, 0]), b"3", [0, 0, len(text), 0])
    else:
        # Split a page break across PalmDOC records.
        pages = ["<p>起点😀</p><mbp:pa".encode(), "gebreak/><p>终点</p>".encode()]
        indices = []
    header[:12] = pack(">H2xIHH", 1, sum(map(len, pages)), len(pages), 4096)
    records = [header, *pages, *indices]
    result = bytearray(80 + len(records) * 8)
    result[60:68] = b"BOOKMOBI"
    result[76:78] = pack(">H", len(records))
    for i, record in enumerate(records):
        offset = 78 + i * 8
        result[offset:offset+8] = pack(">II", len(result), i + 1)
        result.extend(record)
    return result


(assets / "ci.mobi").write_bytes(kindle(False))
(assets / "ci.azw3").write_bytes(kindle(True))


def pdf():
    count = 23
    kids = b" ".join(b"%d 0 R" % number for number in range(3, count + 3))
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [%s] /Count %d /MediaBox [0 0 300 420] >>" % (kids, count),
    ]
    # Alternate the first pages of the three chapters and distinguish the last page.
    for page in range(1, count + 1):
        stream_id = count + 3 + (page in (2, 11, 23))
        objects.append(b"<< /Type /Page /Parent 2 0 R /Resources << >> /Contents %d 0 R >>" % stream_id)
    for color in (b"1 0 0", b"0 0 1"):
        stream = color + b" rg 50 50 200 320 re f\n"
        objects.append(b"<< /Length %d >>\nstream\n" % len(stream) + stream + b"endstream")
    result = bytearray(b"%PDF-1.4\n")
    table = bytearray(b"xref\n0 %d\n0000000000 65535 f \n" % (len(objects) + 1))
    for i, obj in enumerate(objects, 1):
        table.extend(b"%010d 00000 n \n" % len(result))
        result.extend(b"%d 0 obj\n" % i + obj + b"\nendobj\n")
    table.extend(b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objects) + 1, len(result)))
    return result + table


(assets / "pages.pdf").write_bytes(pdf())
