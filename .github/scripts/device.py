"""Exercise the installed Flutter app and Rust server without a second APK."""
from http.client import HTTPResponse
import io
import json
from pathlib import Path
import re
import subprocess
import time
from urllib.parse import urlencode
from xml.etree import ElementTree

APP = "com.farfarfun.funread.debug"
OUT = Path("build/device")
OUT.mkdir(exist_ok=True, parents=True)
labels = json.loads(Path("assets/strings/en.json").read_text())


def adb(*args, data=None, timeout=20):
    return subprocess.run(["adb", *map(str, args)], input=data, check=True,
                          timeout=timeout, stdout=subprocess.PIPE).stdout


def shell(*args):
    return adb("shell", *args).decode().strip()


def screen(name):
    (OUT / f"{name}.png").write_bytes(adb("exec-out", "screencap", "-p"))


def locate(value, *, tap=False):
    until = time.monotonic() + 30
    pattern = re.compile(value, re.I)
    while time.monotonic() < until:
        shell("uiautomator", "dump", "/sdcard/window.xml")
        raw = adb("exec-out", "cat", "/sdcard/window.xml")
        (OUT / "last.xml").write_bytes(raw)
        for node in ElementTree.fromstring(raw).iter("node"):
            label = "\n".join(node.get(attr, "") for attr in ["content-desc", "text"])
            found = pattern.search(label.strip())
            if found:
                if tap:
                    x, y, right, bottom = map(int, re.findall(r"\d+", node.get("bounds")))
                    shell("input", "tap", (x + right) // 2, (y + bottom) // 2)
                    time.sleep(.5)
                return found
        time.sleep(.25)
    raise AssertionError(f"Missing accessibility label {value!r}")


def tab(key):
    locate(r"^" + re.escape(labels[key]) + r"(?:\b|$)", tap=True)
    screen(key)


def launch():
    shell("am", "start", "-W", "-a", "android.intent.action.MAIN",
          "-c", "android.intent.category.LAUNCHER", "-p", APP)
    assert "AudioServiceActivity" in shell("dumpsys", "activity", "activities")


def back():
    shell("input", "keyevent", "BACK")
    time.sleep(.5)


def web(address, path, token=None, payload=None, mime="application/json"):
    host, port = address.split(":")
    verb = "GET" if payload is None else "POST"
    headers = [f"{verb} /{path} HTTP/1.1", f"Host: {address}", "Connection: close"]
    if token:
        headers.append(f"Cookie: funread={token}")
    if payload is not None:
        headers.extend([f"Content-Length: {len(payload)}", f"Content-Type: {mime}"])
    message = ("\r\n".join(headers) + "\r\n\r\n").encode() + (payload or b"")
    # Run the client on the emulator itself. The service binds only to its private address.
    raw = adb("shell", "-T", "toybox", "nc", "-w", "10", host, port, data=message)

    class Buffer:
        def makefile(self, *args):
            return io.BytesIO(raw)

    resp = HTTPResponse(Buffer())
    resp.begin()
    return resp.status, resp.headers, resp.read()


def paired_session():
    locate("局域网 Web 服务", tap=True)
    locate("开启服务", tap=True)
    pair = locate(r"http://([\d.]+:\d+)/\s*连接码\s*([0-9a-f]{16})")
    address, token = pair.groups()
    assert web(address, "getBookshelf")[0] == 403
    status, headers, _ = web(address, "?pair=" + token)
    assert status == 303 and "HttpOnly" in headers["Set-Cookie"]
    status, _, html = web(address, "", token)
    assert status == 200 and b"flutter_bootstrap.js" in html
    book = Path("build/fixtures/ci.umd").read_bytes()
    upload = (b'--book\r\nContent-Disposition: form-data; name="fileName"\r\n\r\nci.umd\r\n'
              b'--book\r\nContent-Disposition: form-data; name="fileData"; filename="ci.umd"\r\n'
              b'Content-Type: application/octet-stream\r\n\r\n' + book + b'\r\n--book--\r\n')
    status, _, content = web(address, "addLocalBook", token, upload, "multipart/form-data; boundary=book")
    assert status == 200 and json.loads(content)["isSuccess"], content
    books = json.loads(web(address, "getBookshelf", token)[2])["data"]
    assert len(books) == 1 and "UMD" in books[0]["name"], books
    query = urlencode({"url": books[0]["bookUrl"]})
    rows = json.loads(web(address, "getChapterList?" + query, token)[2])["data"]
    assert len(rows) == 3 and "雪" in rows[0]["title"], rows
    page = json.loads(web(address, "getBookContent?" + query + "&index=0", token)[2])["data"]
    assert "甲😀乙" in page
    locate("关闭服务", tap=True)
    back()


def run():
    apk, = Path("build/app/outputs/apk/app/debug").glob("*.apk")
    adb("install", "-r", apk, timeout=120)
    shell("pm", "clear", APP)
    launch()
    locate(labels["privacy_policy"])
    screen("privacy")
    locate("^" + labels["agree"] + "$", tap=True)
    locate(labels["bookshelf"])
    screen("shelf")
    tab("discovery")
    locate("搜索网络书籍")
    tab("rss")
    locate("筛选")
    tab("my")
    locate("规则管理", tap=True)
    for title in ("替换规则", "TXT 目录", "词典", "辅助按键"):
        locate(title, tap=True)
        screen(title)
    back()
    paired_session()
    back()
    locate("UMD", tap=True)
    locate("第一章")
    screen("read")
    back()
    shell("am", "force-stop", APP)
    launch()
    locate("UMD")
    screen("reopened")
    assert "FATAL EXCEPTION" not in shell("logcat", "-d", "-b", "crash")


if __name__ == "__main__":
    try:
        run()
    finally:
        screen("last")
        (OUT / "logcat.txt").write_bytes(adb("logcat", "-d", "-t", "1000"))
