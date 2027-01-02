"""Exercise the installed Flutter app and Rust server alongside v1.3.1."""
from hashlib import md5, sha256
from http.client import HTTPResponse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import sqlite3
import sys
import shlex
from io import BytesIO
import subprocess
from threading import Thread, Timer
import time
import traceback
from zipfile import ZipFile
from urllib.parse import urlencode, unquote
from urllib.request import urlopen
from xml.etree import ElementTree

APK, = Path("build/device-apk").glob("*.apk")
MIN_SDK = APK.name == "app-x86_64-app-release.apk"
APP = {
    "app-arm64-v8a-app-debug.apk": "com.farfarfun.funread.flutter.debug",
    "app-arm64-v8a-app-release.apk": "com.farfarfun.funread.flutter",
    "app-x86_64-app-release.apk": "com.farfarfun.funread.flutter",
}[APK.name]
OUT = Path("build/device")
OUT.mkdir(exist_ok=True, parents=True)
labels = json.loads(Path("assets/strings/zh.json").read_text())
FIXTURES = Path("build/fixtures")
# Digits commit immediately under the zh-CN Pinyin IME, unlike unconfirmed Latin candidates.
FLUTTER_GROUP = "731592"
ORIGINAL_GROUP = "846203"


def adb(*args, data=None, timeout=20):
    result = subprocess.run(["adb", *map(str, args)], input=data, timeout=timeout,
                            stdout=subprocess.PIPE)
    if result.returncode:
        print(result.stdout.decode(errors="replace"), flush=True)
        result.check_returncode()
    return result.stdout


def shell(*args):
    return adb("shell", *args).decode().strip()


def screen(name):
    (OUT / f"{name}.png").write_bytes(adb("exec-out", "screencap", "-p"))


def read_window():
    # A splash window can hold focus before Android exposes an accessibility root.
    # A failed dump leaves either no XML or the previous screen on disk.
    try:
        report = shell("uiautomator", "dump", "/sdcard/window.xml")
    except subprocess.CalledProcessError as error:
        if error.returncode != 137:
            raise
        print("Retrying killed UIAutomator dump", flush=True)
        time.sleep(1)
        return None
    if "dumped to" not in report:
        time.sleep(.5)
        return None
    raw = adb("exec-out", "cat", "/sdcard/window.xml")
    (OUT / "last.xml").write_bytes(raw)
    tree = ElementTree.fromstring(raw)
    # API 35 can still show the system tutorial after switching into immersive mode.
    if tree.find(".//node[@package='android'][@resource-id='android:id/immersive_cling_title']") is not None:
        ok = tree.find(".//node[@package='android'][@resource-id='android:id/ok'][@clickable='true']")
        if ok is not None:
            left, top, right, bottom = map(int, re.findall(r"\d+", ok.get("bounds")))
            print("Dismissing Android's immersive mode tutorial", flush=True)
            shell("input", "tap", (left + right) // 2, (top + bottom) // 2)
            time.sleep(.5)
            return None
    return tree, raw


def locate(value, *, resource=None, focused=False, tap=False, trailing=False, hold=False, scroll=False, slide=False, timeout=30):
    until = time.monotonic() + timeout
    pattern = re.compile(value, re.I)
    previous = None
    reverse = False
    while time.monotonic() < until:
        screen_data = read_window()
        if screen_data is None:
            continue
        tree, raw = screen_data
        # The launcher ANR can appear after the app has already gained focus.
        if value != "^等待$" and any(n.get("package") == "android" and
                                     ("Pixel" in n.get("text", "") and "响应" in n.get("text", "")) for n in tree.iter("node")):
            print("Waiting for Pixel Launcher", flush=True)
            locate("^等待$", tap=True, timeout=6)
            continue
        for node in tree.iter("node"):
            if resource and node.get("resource-id") != resource:
                continue
            if focused and (node.get("class") != "android.widget.EditText" or node.get("focused") != "true"):
                continue
            label = "\n".join(node.get(attr, "") for attr in ["content-desc", "text"])
            found = pattern.search(label.strip())
            if found:
                # Flutter can expose offscreen buttons at zero height before a scroll settles.
                x, y, right, bottom = map(int, re.findall(r"\d+", node.get("bounds")))
                # Flutter exposes the whole preference row, v1.3.1 exposes its short title TextView.
                full_row = trailing or (node.get("package") == APP and
                                        (hold or (tap and labels["backup_restore"] in label)))
                if scroll and bottom - y < (48 if full_row else 12):
                    continue
                if tap or hold:
                    center = ((x + 5 * right) // 6 if trailing else (x + right) // 2), (y + bottom) // 2
                    if hold:
                        shell("input", "swipe", *center, *center, 1200)
                    else:
                        shell("input", "tap", *center)
                    time.sleep(.5)
                return found
        if scroll or slide:
            width, height = map(int, re.findall(r"\d+", shell("wm", "size"))[-2:])
            if scroll:
                # Returning to a tab restores its scroll offset. Search back up at the end.
                if raw == previous:
                    reverse = True
                previous = raw
                top, bottom = height // 3, height * 2 // 3
                start, end = (top, bottom) if reverse else (bottom, top)
                shell("input", "swipe", width // 2, start, width // 2, end, 400)
            elif slide:
                for node in tree.iter("node"):
                    if "词典" in node.get("content-desc", ""):
                        _, top, _, bottom = map(int, re.findall(r"\d+", node.get("bounds")))
                        y = (top + bottom) // 2
                        shell("input", "swipe", width * 4 // 5, y, width // 5, y, 400)
                        break
        time.sleep(.25)
    raise AssertionError(f"Missing accessibility label {value!r}")


def tab(key):
    locate(r"^" + re.escape(labels[key]) + r"(?:\b|$)", tap=True)
    screen(key)


def launch(*, retry_home=True, fresh=False):
    # The launcher alias uses the manifest namespace for both build modes.
    alias = "com.farfarfun.funread.flutter.DEFAULT"
    result = adb("shell", "am", "start", "-W", "-a", "android.intent.action.MAIN",
                 "-c", "android.intent.category.LAUNCHER", "-n", f"{APP}/{alias}", timeout=60)
    print(result.decode(), flush=True)
    assert b"Status: ok" in result or b"Status: timeout" in result, result
    # am start can return while the emulator is still drawing the system launcher.
    deadline = time.monotonic() + 45
    while time.monotonic() < deadline:
        focus = shell("dumpsys", "window", "windows" if MIN_SDK else "displays")
        if any("mCurrentFocus=" in line and "Application Not Responding: com.google.android.apps.nexuslauncher" in line
               for line in focus.splitlines()):
            locate("^等待$", tap=True, timeout=6)
            continue
        if any("mCurrentFocus=" in line and f"{APP}/" in line and
               ("AudioServiceActivity" in line or alias in line) for line in focus.splitlines()):
            break
        time.sleep(1)
    else:
        current = [line for line in focus.splitlines() if "mCurrentFocus=" in line]
        if retry_home and any(re.search(r"nexuslauncher/(?:com\.google\.android\.apps\.nexuslauncher)?\.NexusLauncherActivity", line) for line in current):
            assert not shell("logcat", "-d", "-b", "crash")
            print("System launcher took focus during startup, retrying once", flush=True)
            return launch(retry_home=False, fresh=fresh)
        raise AssertionError(f"Launcher never gained focus for {APP}: {current}")
    if fresh and b"Status: timeout" in result:
        # The ARM bridge can take longer than am start -W. Avoid starting UIAutomator
        # while Android is still dispatching focus to the first Flutter frame.
        while time.monotonic() < deadline:
            log = shell("logcat", "-d", "-s", "ActivityManager:I" if MIN_SDK else "ActivityTaskManager:I")
            if log.rfind(f"Displayed {APP}/") > log.rfind(f"cmp={APP}/{alias}"):
                break
            time.sleep(1)
        else:
            raise AssertionError(f"No first frame for {APP}")
    activity = shell("dumpsys", "activity", "activities")
    assert any(APP in line and ("AudioServiceActivity" in line or alias in line)
               for line in activity.splitlines()), activity[:1800]


def back():
    shell("input", "keyevent", "BACK")
    time.sleep(.5)


def read_imported_text(value):
    # An earlier failed import can leave the first-reader guide pending.
    guide = labels["click_regional_config"]
    if locate(f"{re.escape(value)}|^{re.escape(guide)}$").group() == guide:
        locate("^" + labels["close"] + "$", tap=True)
        locate(re.escape(value))


def web(address, path, token=None, payload=None, mime="application/json", *, origin=None):
    host, port = address.split(":")
    verb = "GET" if payload is None else "POST"
    headers = [f"{verb} /{path} HTTP/1.1", f"Host: {address}", "Connection: close"]
    if token:
        headers.append(f"Cookie: funread={token}")
    if origin:
        headers.append(f"Origin: {origin}")
    if payload is not None:
        headers.extend([f"Content-Length: {len(payload)}", f"Content-Type: {mime}"])
    message = ("\r\n".join(headers) + "\r\n\r\n").encode() + (payload or b"")
    # Run the client on the emulator itself. The service binds only to its private address.
    # Keep stdin open through the response. Toybox nc half-closes the socket on EOF,
    # which can cancel an in-flight HTTP request before the server writes its reply.
    with subprocess.Popen(["adb", "shell", "-T", "toybox", "nc", "-w", "10", host, port],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as client:
        class Socket:
            def makefile(self, *args):
                return client.stdout

        deadline = Timer(30, client.kill)
        deadline.start()
        try:
            client.stdin.write(message)
            client.stdin.flush()
            with HTTPResponse(Socket()) as response:
                response.begin()
                result = response.status, response.headers, response.read()
                print(verb, path.split("?")[0] or "/", response.status, flush=True)
                return result
        finally:
            deadline.cancel()
            client.kill()


def browser_settings(api):
    config = {"fontSize": 23, "font": "雪😀"}
    api("saveReadConfig", config)
    api("saveReadConfig", ["invalid"], reject=True)
    assert json.loads(api("getReadConfig")) == config
    api("saveReadConfig", None)
    api("getReadConfig", reject=True)


def web_sources(api, kind):
    url = f"https://{kind.lower()}.example.invalid/feed"
    key, label = ("sourceUrl", "sourceName") if kind == "Rss" else ("bookSourceUrl", "bookSourceName")
    source = kind + "Source"
    lookup = "get" + source + "?" + urlencode({"url": url})
    row = {key: url, label: "测试来源", "enabled": False, "lastUpdateTime": 42}
    if kind == "Book":
        row["ruleSearch"] = {"name": "h2@text"}
    else:
        row["ruleTitle"] = "h2@text"
    api("save" + source, row)
    saved = api(lookup)
    assert all(saved.get(field) == value for field, value in row.items()), saved
    changed = {**row, label: "修改后的来源"}
    api("save" + source + "s", [changed, {key: "", label: "无效"}], reject=True)
    assert api(lookup)[label] == row[label]
    api("save" + source + "s", [changed])
    latest = api(lookup)
    assert latest[label] == changed[label]
    assert latest["lastUpdateTime"] == saved["lastUpdateTime"] == 42
    api("delete" + source + "s", [saved], reject=True)
    api("delete" + source + "s", [{**latest, "lastUpdateTime": -1}], reject=True)
    assert any(r[key] == url and r == latest for r in api("get" + source + "s"))
    api("delete" + source + "s", [latest])
    assert not any(r[key] == url for r in api("get" + source + "s"))


def replacement_rules(api, book, query):
    draft = {"id": 9712, "name": "测试替换", "pattern": "(雪)", "replacement": "$1花",
             "scope": book["name"], "isRegex": True, "isEnabled": True, "scopeTitle": True,
             "scopeContent": True, "timeoutMillisecond": 1000, "order": 0}
    assert api("testReplaceRule", {"rule": draft, "text": "雪😀"}) == "雪花😀"
    api("saveReplaceRule", draft)
    try:
        api("saveReplaceRule", {**draft, "pattern": "("}, reject=True)
        # Android BookController exposes the stored title but filters the chapter body.
        assert api("getChapterList?" + query)[0]["title"] == "第一章 雪😀"
        assert "雪花" in api("getBookContent?" + query + "&index=2")
    finally:
        rules = json.loads(api("getReplaceRules"))
        api("deleteReplaceRule", next(r for r in rules if r["id"] == draft["id"]))
    assert api("getChapterList?" + query)[0]["title"] == "第一章 雪😀"
    original = api("getBookContent?" + query + "&index=2")
    assert "雪" in original and "雪花" not in original, original
    assert not any(r["id"] == draft["id"] for r in json.loads(api("getReplaceRules")))


def progress(api, book, query, first):
    rows = api("refreshToc?" + query)
    assert [r["title"] for r in rows] == [first, "第二章 雪"], rows
    change = {"name": book["name"], "author": book["author"], "durChapterIndex": 1,
              "durChapterTitle": rows[1]["title"], "durChapterPos": 4,
              "durChapterTime": book["durChapterTime"] + 1}
    api("saveBookProgress", change)
    api("saveBookProgress", {**change, "durChapterTitle": "旧章名", "durChapterPos": 0}, reject=True)
    api("saveBookProgress", {**change, "durChapterTime": change["durChapterTime"] + 3600000}, reject=True)
    saved = next(b for b in api("getBookshelf") if b["bookUrl"] == book["bookUrl"])
    assert all(saved.get(key) == value for key, value in change.items()), saved


def transfer_notification(active):
    for _ in range(20):
        services = shell("dumpsys", "activity", "services", APP)
        blocks = services.split("* ServiceRecord{")
        running = any("flutter_foreground_task.service.ForegroundService" in b and "isForeground=true" in b for b in blocks)
        if running == active:
            return
        time.sleep(.5)
    raise AssertionError(f"Expected foreground transfer service active={active}")


def tcp_listeners(report):
    # Android toybox includes TIME_WAIT even with -l. Match the local endpoint and state.
    return {fields[3] for line in report.splitlines()
            if len(fields := line.split()) >= 6 and fields[0] in ("tcp", "tcp6") and fields[5] == "LISTEN"}


def transfer_timeout():
    assert tcp_listeners("tcp 0 0 a:1 b:2 TIME_WAIT\ntcp 0 0 a:10 b:1 LISTEN") == {"a:10"}
    shell("pm", "grant", APP, "android.permission.POST_NOTIFICATIONS")
    tab("my")
    locate(labels["web_service"], tap=True, scroll=True)
    locate("开启服务", tap=True)
    address, token = locate(r"http://([\d.]+:\d+)/\s*连接码\s*([0-9a-f]{16})", scroll=True).groups()
    assert web(address, "getBookshelf", token)[0] == 200
    host, port = address.split(":")
    ports = (int(port), int(port) + 1)
    endpoints = {f"{host}:{number}" for number in ports}
    assert endpoints <= tcp_listeners(shell("toybox", "netstat", "-lnt"))
    key = "data_sync_fgs_timeout_duration"
    previous = shell("device_config", "get", "activity_manager", key)
    try:
        shell("device_config", "put", "activity_manager", key, "8000")
        locate("离开此页后继续运行", tap=True, scroll=True)
        transfer_notification(True)
        locate("后台传输已开启")
        shell("input", "keyevent", "HOME")
        time.sleep(1)
        transfer_notification(True)
        time.sleep(9)
        transfer_notification(False)
        for _ in range(15):
            listening = tcp_listeners(shell("toybox", "netstat", "-lnt"))
            if endpoints.isdisjoint(listening):
                break
            time.sleep(1)
        else:
            raise AssertionError(f"Still listening after dataSync timeout: {endpoints & listening}")
        for number in ports:
            probe = subprocess.run(["adb", "shell", "toybox", "nc", "-w", "2", host, str(number)],
                                   stdin=subprocess.DEVNULL, capture_output=True, timeout=10)
            assert probe.returncode != 0 and b"refused" in (probe.stdout + probe.stderr).lower(), probe
        launch()
        locate("后台传输超时", scroll=True)
        locate("^开启服务$", scroll=True)
        screen("data-sync-timeout")
    finally:
        if previous == "null":
            shell("device_config", "delete", "activity_manager", key)
        else:
            shell("device_config", "put", "activity_manager", key, previous)
    back()
    back()


def transfer_tile():
    tab("my")
    locate(labels["web_service"], tap=True, scroll=True)
    locate("添加传书快捷入口", tap=True)
    locate("^(添加功能块|添加图块|添加快捷设置图块|添加磁贴|添加)$", tap=True)
    tile = f"{APP}/io.apparence.quick_settings.QuickSettingsService"
    assert tile in shell("settings", "get", "secure", "sysui_qs_tiles")
    back()
    locate(labels["web_service"], scroll=True)
    shell("cmd", "statusbar", "click-tile", tile)
    locate("添加传书快捷入口")
    locate("^开启服务$")
    transfer_notification(False)
    back()
    back()


def paired_session(check):
    shell("pm", "grant", APP, "android.permission.POST_NOTIFICATIONS")
    locate(labels["web_service"], tap=True, scroll=True)
    locate("开启服务", tap=True)
    code = r"http://([\d.]+:\d+)/\s*连接码\s*([0-9a-f]{16})"
    address, token = locate(code, scroll=True).groups()
    locate("离开此页后继续运行", tap=True, scroll=True)
    transfer_notification(True)
    locate("后台传输已开启")
    shell("input", "keyevent", "HOME")
    time.sleep(1)
    transfer_notification(True)
    assert web(address, "getBookshelf", token)[0] == 200
    launch()
    locate("后台传输已开启", scroll=True)
    back()
    service = f"{labels['web_service']}\nhttp://{address}/"
    locate("^" + re.escape(service) + "$", scroll=True)
    assert any(n.get("content-desc") == service and n.get("checked") == "true"
               for n in ElementTree.parse(OUT / "last.xml").iter("node"))
    assert web(address, "getBookshelf", token)[0] == 200
    shell("am", "start", "-W", "-a", "android.intent.action.MAIN", "--es", "route", "/lan-transfer",
          "-n", f"{APP}/com.farfarfun.funread.flutter.DEFAULT")
    locate("添加传书快捷入口")
    assert locate(code, scroll=True).groups() == (address, token)
    assert web(address, "getBookshelf")[0] == 403
    assert web(address, "saveReadConfig", payload=b"{}")[0] == 403
    assert web(address, "getBookshelf", "invalid")[0] == 403
    status, headers, html = web(address, "?pair=invalid")
    assert status == 200 and b'name="pair"' in html and not headers.get("Set-Cookie")
    status, headers, _ = web(address, "?pair=" + token)
    assert status == 303 and headers["Location"] == "/"
    assert headers["Set-Cookie"] == f"funread={token}; Path=/; HttpOnly; SameSite=Strict"
    assert headers["Cache-Control"] == "no-store" and headers["Referrer-Policy"] == "no-referrer"
    assert web(address, "getBookshelf", token, origin="https://other.example.invalid")[0] == 403
    status, _, html = web(address, "", token)
    assert status == 200 and b"flutter_bootstrap.js" in html

    def api(path, body=..., *, reject=False, mime="application/json"):
        if body is ...:
            payload = None
        elif isinstance(body, bytes):
            payload = body
        else:
            payload = json.dumps(body, ensure_ascii=False).encode()
        status, _, raw = web(address, path, token, payload, mime)
        assert status == 200, (path, status)
        result = json.loads(raw)
        if reject:
            assert result["isSuccess"] is False and result["errorMsg"], (path, raw[:150])
            return
        assert result["isSuccess"] is True, (path, raw[:150])
        return result["data"]

    def upload(name, data, *, reject=False):
        print("Uploading", name, "expect rejection" if reject else "", flush=True)
        parts = (b'--book\r\nContent-Disposition: form-data; name="fileName"\r\n\r\n' + name.encode() +
                 b'\r\n--book\r\nContent-Disposition: form-data; name="fileData"; filename="upload"\r\n'
                 b'Content-Type: application/octet-stream\r\n\r\n' + data + b'\r\n--book--\r\n')
        result = api("addLocalBook", parts, mime="multipart/form-data; boundary=book", reject=reject)
        if not reject:
            assert result is True

    umd = (FIXTURES / "ci.umd").read_bytes()
    upload("ci.umd", umd)
    books = api("getBookshelf")
    assert len(books) == 1 and "UMD" in books[0]["name"], books
    query = urlencode({"url": books[0]["bookUrl"]})
    rows = api("getChapterList?" + query)
    assert len(rows) == 3 and "雪" in rows[0]["title"], rows
    assert "甲😀乙" in api("getBookContent?" + query + "&index=0")

    def invalid_uploads():
        api("getBookContent?" + query + "&index=3", reject=True)
        for name, data in [("../escape.txt", b"book"), ("bad.bin", b"bad"), ("empty.txt", b""),
                           ("bad.epub", b"broken"), ("bad.mobi", b"broken"), ("bad.umd", umd[:10]),
                           ("ci.umd", umd)]:
            upload(name, data, reject=True)
        assert [b["bookUrl"] for b in api("getBookshelf")] == [books[0]["bookUrl"]]
        assert "结束" in api("getBookContent?" + query + "&index=2")

    def local_book(name, data, expected):
        upload(name, data)
        book, = [b for b in api("getBookshelf") if b["originName"] == name]
        key = urlencode({"url": book["bookUrl"]})
        try:
            chapters = api("getChapterList?" + key)
            assert len(chapters) == len(expected), chapters
            for i, marker in enumerate(expected):
                page = api(f"getBookContent?{key}&index={i}")
                assert marker in page and "hidden-" not in page, (marker, page[:150])
                assert not any(s in page for s in expected if s != marker), page[:150]
            if name == "ci.epub":
                assert book["name"] == "雪 & 书"
                assert [c["title"] for c in chapters] == ["初雪", "晴天"]
                status, _, image = web(address, "cover?" + key, token)
                assert status == 200 and image == (FIXTURES / "cover.png").read_bytes()
            # The first matching default rule requires whitespace before 第. A BOM is not whitespace.
            if name in ("utf8.txt", "prefixed.txt"):
                first = "前言" if name == "utf8.txt" else "第一章 开篇"
                assert chapters[0]["title"] == first, chapters
                progress(api, book, key, first)
        finally:
            latest = next(b for b in api("getBookshelf") if b["bookUrl"] == book["bookUrl"])
            api("deleteBook", latest)
            api("getChapterList?" + key, reject=True)

    def pdf():
        from PIL import Image

        upload("pages.pdf", (FIXTURES / "pages.pdf").read_bytes())
        book, = [b for b in api("getBookshelf") if b["originName"] == "pages.pdf"]
        key = urlencode({"url": book["bookUrl"]})
        assert (book["totalChapterNum"], book["latestChapterTitle"]) == (3, "分段_2"), book
        for route in ("getChapterList", "refreshToc"):
            rows = api(route + "?" + key)
            assert [r["pdfHeadingLength"] for r in rows] == [5, 5, 5], rows
            assert [(r["url"], r["title"], r["index"]) for r in rows] == [
                (f"pdf_{i}", f"分段_{i}", i) for i in range(3)
            ], rows
        for i, pages in enumerate((range(10), range(10, 20), range(20, 23))):
            body = api(f"getBookContent?{key}&index={i}")
            assert body.splitlines() == [f'　　<img src="{page}" >' for page in pages], body
        api(f"getBookContent?{key}&index=3", reject=True)

        red, blue = (255, 0, 0), (0, 0, 255)
        for page, expected in ((0, red), (1, blue), (10, blue), (20, red), (22, blue)):
            status, _, data = web(address, f"image?{key}&path={page}&width=150", token)
            assert status == 200, (page, status)
            with Image.open(BytesIO(data)) as image:
                (OUT / f"pdf-web-{page + 1}.{image.format.lower()}").write_bytes(data)
                assert image.size == (150, 210), (page, image.size)
                center = image.convert("RGB").getpixel((75, 105))
                assert all(abs(a - b) < 20 for a, b in zip(center, expected)), (page, center)
        api(f"image?{key}&path=23", reject=True)

        # Android writes a placeholder and a paragraph break for each image after the heading.
        change = {"name": book["name"], "author": book["author"], "durChapterIndex": 2,
                  "durChapterTitle": "分段_2", "durChapterPos": len("分段_2\n") + 4,
                  "durChapterTime": book["durChapterTime"] + 1}
        api("saveBookProgress", {**change, "durChapterPos": 11}, reject=True)
        api("saveBookProgress", change)
        saved = next(b for b in api("getBookshelf") if b["bookUrl"] == book["bookUrl"])
        assert all(saved.get(k) == v for k, v in change.items()), saved

    # Network failures are independent. Collect all results before leaving the paired session.
    check("settings", browser_settings, api)
    for kind in ("Book", "Rss"):
        check(kind + "-sources", web_sources, api, kind)
    check("bad-uploads", invalid_uploads)
    check("replacement-rules", replacement_rules, api, books[0], query)
    text = "第一章 开篇\r\n起点😀\r\n第二章 雪\r\n终点"
    for name, encoding in (("utf8.txt", "utf-8"), ("little.txt", "utf-16le"), ("big.md", "utf-16be")):
        check(name, local_book, name, ("\ufeff" + text).encode(encoding), ["起点😀", "终点"])
    check("prefixed.txt", local_book, "prefixed.txt", ("\n" + text).encode(), ["起点😀", "终点"])
    for name, fixture, expected in (
        ("ci.epub", "ci.epub", ["落雪😀", "春光明媚"]),
        ("ci.mobi", "ci.mobi", ["起点😀", "终点"]),
        ("ci.azw", "ci.mobi", ["起点😀", "终点"]),
        ("ci.azw3", "ci.azw3", ["插入的片段😀"]),
    ):
        check(name, local_book, name, (FIXTURES / fixture).read_bytes(), expected)
    check("pages.pdf", pdf)
    locate("^关闭服务$", tap=True, scroll=True)
    transfer_notification(False)
    locate("开启服务", tap=True)
    new_address, new_token = locate(code, scroll=True).groups()
    assert new_token != token
    assert web(new_address, "getBookshelf", token)[0] == 403
    assert web(new_address, "getBookshelf", new_token)[0] == 200
    locate("^关闭服务$", tap=True, scroll=True)
    back()


def painted(name, color, minimum=5000):
    from PIL import Image

    # The label can appear before the renderer finishes. Check the captured frame itself.
    until = time.monotonic() + 20
    while time.monotonic() < until:
        frame = adb("exec-out", "screencap", "-p")
        with Image.open(BytesIO(frame)) as image:
            colors = image.convert("RGB").getcolors(image.width * image.height)
            if sum(n for n, rgb in colors if all(abs(a - b) < 20 for a, b in zip(rgb, color))) >= minimum:
                (OUT / f"{name}.png").write_bytes(frame)
                return
        if "-manga-" in name:
            # The tutorial may cover the very first frame, before any label is queried.
            read_window()
        time.sleep(.5)
    raise AssertionError(f"Image was not painted: {name}")


def pdf_page(index):
    # The first image in a segment can share its accessibility node with the heading.
    locate(fr"^(?:分段_{(index - 1) // 10}\n)?第 {index} 页$")


def pdf_reader():
    width, height = map(int, re.findall(r"\d+", shell("wm", "size"))[-2:])

    def rendered(index, color, name):
        pdf_page(index)
        painted(f"pdf-{name}", color)

    red, blue = (255, 0, 0), (0, 0, 255)
    locate(r"\bpages\b")
    painted("pdf-cover", red, 300)
    locate(r"\bpages\b", tap=True)
    locate(labels["click_regional_config"])
    back()
    rendered(23, blue, "web-progress")
    shell("input", "tap", width // 2, height // 2)
    locate("^" + labels["help"] + "$")
    back()
    locate("^章节操作$", tap=True)
    locate(labels["bookmark_add"], tap=True)
    locate("^第 23 页$")
    locate("^确认$", tap=True)
    for chapter, page, color in ((0, 1, red), (1, 11, blue), (2, 21, red)):
        locate("^目录", tap=True)
        locate(fr"^分段_{chapter}(?:\n|$)", tap=True)
        rendered(page, color, page)
        shell("input", "tap", width // 2, height // 2)
    locate("^目录", tap=True)
    locate("^书签", tap=True)
    locate("第 23 页", tap=True)
    rendered(23, blue, "bookmark")
    back()
    locate(r"\bpages\b", tap=True)
    rendered(23, blue, "reopened")
    back()


def export_cached_umd():
    name = f"FunReadExport{time.time_ns()}"
    folder = f"/sdcard/Documents/{name}"
    shell("mkdir", "-p", "/sdcard/Documents")
    shell("mkdir", folder)
    try:
        shell("mkdir", "-p", f"{folder}/Asset/Text")
        templates = {
            "Text/chapter.xhtml": "<html><body><h2>自选 {title}</h2>{content}</body></html>",
            "Text/intro.html": "<html><body>模板 {name} {author}</body></html>",
            "style.css": "body { color: #123456 }",
        }
        for path, data in templates.items():
            adb("shell", "-T", f"cat > {folder}/Asset/{path}", data=data.encode())
        locate(labels["more_options"], tap=True)
        locate(labels["parallel_export_book"], tap=True, scroll=True)
        locate(labels["more_options"], tap=True)
        locate(labels["export_type"], tap=True, scroll=True)
        locate("^epub$", tap=True)
        locate(labels["more_options"], tap=True)
        locate(labels["export_folder"], tap=True, scroll=True)
        locate("^" + labels["sys_folder_picker"] + "$", tap=True)
        locate("^Documents$", tap=True, scroll=True)
        locate("^" + name + "$", tap=True, scroll=True)
        locate("使用[此该]文件夹", tap=True)
        locate("^允许$", tap=True)
        locate("UMD")
        # Several books can be visible. Tap the export button aligned with the UMD.
        rows = []
        for node in ElementTree.parse(OUT / "last.xml").iter("node"):
            text = (node.get("content-desc", "") or node.get("text", "")).strip()
            left, top, right, bottom = map(int, re.findall(r"\d+", node.get("bounds")))
            if bottom > top and right > left:
                rows.append((text, (left + right) // 2, (top + bottom) // 2))
        row = next(y for text, x, y in rows if "UMD" in text)
        _, x, y = min((abs(row - y), x, y) for text, x, y in rows if text == labels["export"])
        shell("input", "tap", x, y)
        locate("已生成 EPUB")
        screen("offline-epub-system-folder")
        path, = shell("find", folder, "-maxdepth", 1, "-type", "f").splitlines()
        assert "UMD" in path and path.endswith(".epub"), path
        with ZipFile(BytesIO(adb("shell", "-T", f"cat {shlex.quote(path)}"))) as book:
            assert book.testzip() is None
            assert book.read("OEBPS/style.css") == templates["style.css"].encode()
            assert "模板 离线 UMD" in book.read("OEBPS/Text/intro.html").decode()
            for index, expected in enumerate(("甲😀乙", "第二章", "结束")):
                html = book.read(f"OEBPS/Text/chapter_{index}.html")
                text = "".join(ElementTree.fromstring(html).itertext())
                assert "自选" in text and expected in text, text[:100]
        print("Verified SAF folder access, EPUB templates, parallel chapters and direct export", flush=True)
    finally:
        shell("rm", "-rf", folder)


def epub_scope_field(tree):
    # UIAutomator can omit both the hint and floating label of an empty Flutter field.
    checks = {n.get("content-desc"): n.get("checked") for n in tree.iter("node")
              if n.get("class") == "android.widget.CheckBox"}
    assert checks[labels["export_all"]] == "false" and checks[labels["custom_export"]] == "true", checks
    # The filename, chapters per volume and chapter range appear in that order.
    _, size, scope = [n for n in tree.iter("node") if n.get("class") == "android.widget.EditText"
                      and n.get("enabled") == "true" and n.get("clickable") == "true"]
    assert size.get("text") == "1", size.attrib
    assert scope.get("text") in ("", labels["export_chapter_index"], "1-5,8,10-18"), scope.attrib
    x, y, right, bottom = map(int, re.findall(r"\d+", scope.get("bounds")))
    assert right > x and bottom > y >= int(re.findall(r"\d+", size.get("bounds"))[-1]), scope.attrib
    return (x + right) // 2, (y + bottom) // 2


def offline_book():
    locate(labels["more_options"], tap=True)
    locate(labels["cache_export"], tap=True, scroll=True)
    locate("^离线缓存$")
    locate("UMD")
    screen("offline-library")
    locate("批量下载或导出", tap=True)
    locate("导出全部 EPUB", tap=True)
    locate("取消", tap=True)
    export_cached_umd()
    back()
    locate("UMD", hold=True)
    locate(labels["book_info"])
    screen("book-info")
    locate("^阅读$", hold=True)
    locate(r"已离线\s*3/3")
    locate("导出 EPUB")
    screen("offline")
    locate("^EPUB 分卷$", tap=True)
    locate(labels["select_section_export"])
    screen("offline-epub-sections")
    shell("input", "tap", *epub_scope_field(ElementTree.parse(OUT / "last.xml")))
    # Wait for the IME to commit each edit. A single input text can arrive as -13.
    locate(".*", focused=True)
    for key, expected in (("1", "1"), ("MINUS", "1-"), ("3", "1-3")):
        shell("input", "keyevent", "KEYCODE_" + key)
        locate("^" + expected + "$", focused=True)
    assert any(n.get("class") == "android.widget.EditText" and n.get("focused") == "true"
               and n.get("text") == "1-3" for n in ElementTree.parse(OUT / "last.xml").iter("node"))
    (OUT / "offline-epub-range.xml").write_bytes((OUT / "last.xml").read_bytes())
    if "mInputShown=true" in shell("dumpsys", "input_method"):
        back()
    locate("^" + labels["ok"] + "$", tap=True)
    for _ in range(30):
        if any("mCurrentFocus=" in line and "ChooserActivity" in line
               for line in shell("dumpsys", "window", "displays").splitlines()):
            break
        time.sleep(1)
    else:
        raise AssertionError("Android chooser never received the EPUB volumes")
    if APP.endswith(".debug"):
        paths = shell("run-as", APP, "find", "databases/exports", "-type", "f").splitlines()
        for index in range(3):
            path, = [p for p in paths if p.endswith(f" [{index + 1}].epub")]
            data = adb("shell", "-T", f"run-as {APP} cat {shlex.quote(path)}")
            with ZipFile(BytesIO(data)) as archive:
                assert archive.testzip() is None
                chapter = "OEBPS/Text/chapter_0.html"
                assert [n for n in archive.namelist() if n.startswith("OEBPS/Text/chapter_")] == [chapter]
                for name in ("Text/cover.html", "Text/intro.html", "Styles/fonts.css", "Styles/main.css",
                             "Images/logo.png", "Images/cover.jpg"):
                    assert archive.read("OEBPS/" + name)
                text = "".join(ElementTree.fromstring(archive.read(chapter)).itertext())
                assert ("甲😀乙", "第二章", "结束")[index] in text, text[:100]
    back()
    # A fully expanded Android share sheet can collapse before it closes.
    time.sleep(1)
    if any("mCurrentFocus=" in line and "ChooserActivity" in line
           for line in shell("dumpsys", "window", "displays").splitlines()):
        back()
    locate("导出 EPUB")
    back()
    locate(labels["book_info"])
    locate("删除书籍")
    back()
    locate(labels["bookshelf"])
    locate("UMD")


def shelf_menu():
    locate(labels["more_options"], tap=True)
    locate(labels["bookshelf_layout"], tap=True, scroll=True)
    locate("综合排序", scroll=True)
    screen("shelf-sort")
    locate("按书名", tap=True, scroll=True)
    locate("^确定$", tap=True)
    locate(labels["more_options"], tap=True)
    locate(labels["group_manage"], tap=True, scroll=True)
    locate("新建分组", tap=True)
    locate("^新建分组$")
    # Android omits the floating label on a focused, empty Flutter text field.
    assert any(n.get("class") == "android.widget.EditText" and n.get("focused") == "true"
               for n in ElementTree.parse(OUT / "last.xml").iter("node"))
    shell("input", "text", FLUTTER_GROUP)
    locate(FLUTTER_GROUP)
    locate("确定", tap=True)
    locate(FLUTTER_GROUP, scroll=True)
    back()
    # Empty groups are hidden from the tab bar. Add the UMD before selecting the tab.
    locate("UMD", hold=True)
    locate(labels["book_info"])
    locate("^" + re.escape(labels["change_group"]) + "$", tap=True, scroll=True)
    locate(FLUTTER_GROUP, tap=True)
    locate("^确认$", tap=True)
    locate("分组：" + FLUTTER_GROUP)
    back()
    locate(FLUTTER_GROUP, tap=True)
    locate("UMD")
    screen("shelf-group")
    locate(labels["more_options"], tap=True)
    locate(labels["bookshelf_management"], tap=True, scroll=True)
    locate(labels["move_to_group"])
    locate(r"全选（0/1）", tap=True)
    locate(r"取消全选（1/1）")
    screen("shelf-managed-selection")
    locate("^批量操作$", tap=True)
    locate(labels["check_selected_interval"])
    locate(labels["change_source_batch"])
    locate("^" + re.escape(labels["clear_cache"]) + "$", tap=True)
    locate("本地文件和已编辑的章节会保留")
    locate("^取消$", tap=True)
    locate(r"取消全选（1/1）")
    locate(labels["revert_selection"], tap=True)
    locate(r"全选（0/1）")
    back()
    locate("UMD")


def reopen_reader():
    locate("UMD", tap=True)
    read_imported_text("第一章")
    screen("read")
    back()
    shell("am", "force-stop", APP)
    launch()
    locate("UMD", timeout=60)
    screen("reopened")


def shared_link(action):
    locate(labels["bookshelf"])
    intent = ["am", "start", "-a", "android.intent.action." + action, "-p", APP]
    target = "https://reader.example.invalid/book"
    if action == "VIEW":
        shell(*intent, "-d", "funread://source/bookSource?src=" + target)
        locate("请确认来源可信")
        locate("取消", tap=True)
    else:
        extra = "TEXT" if action == "SEND" else "PROCESS_TEXT"
        shell(*intent, "-t", "text/plain", "--es", "android.intent.extra." + extra, target)
        locate("添加 RSS 订阅")
        locate("加入书架")
        locate("打开网页")
        back()
    locate(labels["bookshelf"])


def reviewed_sources():
    rows = [{"bookSourceName": name, "bookSourceUrl": f"https://{name}.example.invalid", "enabled": False}
            for name in ("FirstSite", "SecondSite")]
    link = "funread://source/bookSource?" + urlencode({"src": json.dumps(rows)})
    for attempt in range(2):
        shell("am", "start", "-a", "android.intent.action.VIEW", "-p", APP, "-d", link)
        locate("导入书源")
        if not attempt:
            locate("取消全选（2/2）")
            locate("SecondSite", tap=True)
            locate("全选（1/2）")
            screen("review-sources")
            locate("^确认$", tap=True)
            locate(labels["bookshelf"])
            time.sleep(1)
        else:
            locate("全选（1/2）")
            locate("FirstSite", tap=True)
            locate("将覆盖 1 项")
            screen("review-overwrite")
            locate("^" + labels["cancel"] + "$", tap=True)
        locate(labels["bookshelf"])


def pick_document(name, expected):
    filename = "^" + re.escape(name) + "$"
    try:
        locate(filename, tap=True, timeout=7)
    except AssertionError:
        # The first launch may show Recents before MediaStore has finished indexing.
        locate("^(显示根目录|显示根文件夹|打开导航抽屉|显示导航抽屉|显示导航栏|打开导航栏)$", tap=True, timeout=6)
        locate("^下载(内容)?$", tap=True)
        locate(filename, tap=True, scroll=True, timeout=12)
    result = locate(expected + "|^(打开|选择)$")
    if result.group(1):
        locate("^(打开|选择)$", tap=True)
        locate(expected)


def open_backup(*, first=False):
    # Only retry the profile entry if the first tap stopped an ongoing fling.
    entry = r"^备份与恢复\nWebDAV"
    locate(entry, tap=True, scroll=True)
    target = r"^WebDav 服务器地址|WebDav备份教程"
    result = locate(target + r"|^(备份与恢复)\nWebDAV")
    if result.group(1):
        locate(entry, tap=True, scroll=True)
        result = locate(target)
    if first:
        locate("WebDav备份教程")
    elif result.group() == "WebDav备份教程":
        back()
        locate("^WebDav 服务器地址")


def set_backup_password():
    locate("^" + labels["set_local_password"] + "$")
    field, = [n for n in ElementTree.parse(OUT / "last.xml").iter("node")
              if n.get("class") == "android.widget.EditText" or n.get("resource-id", "").endswith(":id/edit_view")]
    x, y, right, bottom = map(int, re.findall(r"\d+", field.get("bounds")))
    shell("input", "tap", (x + right) // 2, (y + bottom) // 2)
    time.sleep(.5)
    shell("input", "text", "84260431")
    if "mInputShown=true" in shell("dumpsys", "input_method"):
        back()
    locate("^(确定|确认|OK)$", tap=True)


def remote_book_folder(version):
    folder = "FunReadRemote" + version
    shell("mkdir", "-p", "/sdcard/Documents/" + folder)
    locate(labels["select_book_folder"])
    locate("公共目录")
    screen(version + "-storage-help")
    locate("^(确定|确认|OK)$", tap=True)
    locate(labels["sys_folder_picker"], tap=True)
    locate("^Documents$", tap=True, scroll=True)
    locate("^" + folder + "$", tap=True, scroll=True)
    locate("使用[此该]文件夹", tap=True)
    locate("^允许$", tap=True)


def legacy_restore():
    # Keep the Downloads provider's newly exported backup.zip intact.
    for name in ("backup.zip", "legacy.txt"):
        path = "/sdcard/Download/" + ("legacy-original.zip" if name == "backup.zip" else name)
        adb("push", FIXTURES / name, path)
        shell("am", "broadcast", "-a", "android.intent.action.MEDIA_SCANNER_SCAN_FILE", "-d", "file://" + path)
    # Restore in a fresh process after the Android foreground-service timeout.
    shell("am", "force-stop", APP)
    launch()
    locate("^" + labels["bookshelf"] + "$")
    tab("my")
    open_backup()
    locate("^WebDav 密码", tap=True)
    locate("^取消$", tap=True)
    locate("输入你的 WebDav 授权密码")
    locate(r"^恢复(?:\n|$)", hold=True, scroll=True)
    pick_document("legacy-original.zip", "合并备份")
    locate("^确定$", tap=True)
    locate("备份中包含封面规则")
    locate("example.invalid/cover")
    locate("img@data-src")
    screen("flutter-restore-cover-rule")
    locate("^" + labels["ok"] + "$", tap=True)
    locate("原版备份已合并")
    locate("已恢复封面规则")
    screen("legacy-merge")
    locate("^本地导入原版账号$", tap=True, scroll=True)
    pick_document("legacy-original.zip", "导入原版远程书库")
    field, = [n for n in ElementTree.parse(OUT / "last.xml").iter("node")
              if n.get("class") == "android.widget.EditText" and n.get("password") == "true"]
    x, y, right, bottom = map(int, re.findall(r"\d+", field.get("bounds")))
    shell("input", "tap", (x + right) // 2, (y + bottom) // 2)
    time.sleep(.5)
    shell("input", "text", "ciPass")
    shell("input", "keyevent", "KEYCODE_ENTER")
    locate("^读取账号$", tap=True)
    locate("example.invalid", tap=True)
    assert "ciSecret" not in (OUT / "last.xml").read_text()
    locate("^保存到其他远程书库$", tap=True)
    locate("已保存 1 个远程书库")
    back()
    if APP.endswith(".debug") and Path("build/baseline.apk").exists():
        locate(labels["other_setting"], tap=True, scroll=True)
        locate("^" + labels["set_local_password"], tap=True, scroll=True)
        set_backup_password()
        back()
        open_backup()
        export_android_copy("reverse-protected.zip", protected=True)
        back()
    open_backup()
    locate("^WebDav 密码", scroll=True)
    locate("CIWebDAV", scroll=True)
    screen("legacy-account")
    back()
    back()
    locate(labels["more_options"], tap=True)
    locate("^" + labels["add_remote_book"] + "$", tap=True, scroll=True)
    remote_book_folder("flutter")
    locate(labels["server_config"])
    # Choosing a row must not connect to the fixture server until confirmed.
    locate("CIWebDAV", tap=True)
    locate("^" + labels["ok"] + "$")
    assert "ciSecret" not in (OUT / "last.xml").read_text()
    screen("remote-server-choice")
    locate("^" + labels["dialog_cancel"] + "$", tap=True)
    tab("my")
    open_backup()
    locate("CIWebDAV", scroll=True)
    locate("^删除$", tap=True, scroll=True)
    locate("移除「CIWebDAV」")
    locate("^移除$", tap=True)
    locate("已移除连接配置", scroll=True)
    back()
    back()
    locate("LegacyBook", tap=True, scroll=True)
    pick_document("legacy.txt", "关联到")
    locate("^确定$", tap=True)
    read_imported_text("Legacy resumed")
    screen("legacy-restored-position")
    back()
    shell("rm", "/sdcard/Download/legacy-original.zip", "/sdcard/Download/legacy.txt")


def archive_import(name, title):
    # Exercise Android's real document provider and native unpacker without granting storage access.
    path = "/sdcard/Download/" + name
    adb("push", FIXTURES / name, path)
    shell("am", "broadcast", "-a", "android.intent.action.MEDIA_SCANNER_SCAN_FILE", "-d", "file://" + path)
    locate(labels["more_options"], tap=True)
    locate("^" + labels["book_local"] + "$", tap=True)
    locate("^" + labels["sys_file_picker"] + "$", tap=True)
    expected = "导入压缩包内的 1 本书" if title else re.escape(name) + r"\s+压缩包导入失败，\S+"
    pick_document(name, expected)
    screen(name)
    if title:
        locate("确定", tap=True)
        try:
            locate("添加书架成功", timeout=10)
            back()
        except AssertionError:
            # A slow UIAutomator dump can miss a four-second Snackbar. Require
            # the imported book and its text to survive a full restart instead.
            print("Checking persisted archive after the import notification expired", name, flush=True)
            shell("am", "force-stop", APP)
            launch()
        locate(title, tap=True, scroll=True)
        read_imported_text("offline book")
        screen(title)
        back()
    else:
        # A rejected ZIP must not lead to a confirmation dialog.
        assert "导入压缩包内的" not in (OUT / "last.xml").read_text()
        back()
        locate(labels["bookshelf"])
    shell("rm", path)


def shared_uri(ext, mime, data):
    # MediaStore grants temporary access to a numeric URI without a filename extension.
    downloads = "content://media/external_primary/downloads"
    name = "书籍.txt" if ext == "txt" else "funread-shared." + ext
    for attempt in range(2):
        shell("content", "insert", "--uri", downloads, "--bind", "_display_name:s:" + name,
              "--bind", "mime_type:s:" + mime, "--bind", "relative_path:s:Download/")
        rows = shell("content", "query", "--uri", downloads, "--projection", "_id:_display_name")
        match = re.search(rf"_id=(\d+),\s*_display_name={re.escape(name)}$", rows, re.M)
        if match:
            uri = downloads + "/" + match[1]
            adb("shell", "-T", "content", "write", "--uri", uri, data=data)
            if adb("exec-out", "content", "read", "--uri", uri) == data:
                return uri
            assert "_id=" not in shell("content", "query", "--uri", uri, "--projection", "_id"), uri
        # The first media scan after emulator startup can remove an empty row before write.
        if not attempt:
            print("Recreating missing MediaStore fixture", name, flush=True)
            time.sleep(1)
    raise AssertionError(f"Missing MediaStore fixture: {name}")


def shared_document(config=False, source=None):
    ext = "json" if config else "zip"
    mime = "application/" + ext
    data = json.dumps([source]).encode() if source else (b'[{"bookSourceName":"JsonSite","bookSourceUrl":"https://json.example.invalid","enabled":false}]'
            if config else (FIXTURES / "shared.zip").read_bytes())
    uri = shared_uri(ext, mime, data)
    try:
        shell("am", "start", "-a", "android.intent.action.VIEW", "--grant-read-uri-permission",
              "-d", uri, "-t", mime, "-p", APP)
        locate("导入分享文件")
        locate("^导入$", tap=True)
        if config:
            locate("导入书源")
            locate(source["bookSourceName"] if source else "JsonSite")
            if source:
                locate("^确认$", tap=True)
            else:
                screen("shared-json")
                locate("^" + labels["cancel"] + "$", tap=True)
            locate(labels["bookshelf"])
            return
        locate("导入压缩包内的 1 本书")
        locate("^确定$", tap=True)
        locate(r"\bpartial\b", tap=True, scroll=True)
        read_imported_text("Shared archive")
        screen("shared-archive")
        back()
    finally:
        shell("content", "delete", "--uri", uri)


def copy_device_database(*, original=False):
    package = "com.farfarfun.funread" if original else APP
    shell("am", "force-stop", package)
    path = FIXTURES / "funread.db"
    prefix = [] if original else ["run-as", APP]
    folder = f"/data/user/0/{package}/databases" if original else "databases"
    files = shell(*prefix, "ls", folder).splitlines()
    for suffix in ("", "-wal", "-shm"):
        dest = Path(str(path) + suffix)
        dest.unlink(missing_ok=True)
        if suffix == "-shm" or dest.name not in files:
            continue
        remote = folder + "/" + dest.name
        digest = shell(*prefix, "toybox", "sha256sum", remote).split()[0]
        data = adb("shell", "-T", *prefix, "cat", remote)
        assert sha256(data).hexdigest() == digest, f"Incomplete device copy: {dest.name}"
        print("Verified device copy", dest.name, len(data), "bytes", flush=True)
        dest.write_bytes(data)
    assert path.is_file(), "Device database missing"
    return path


def compare_online_spaces(pages, requests, base):
    from PIL import Image, ImageChops

    lines = ["山里又下起雨。", "木匠撑开了伞。", "小路通往渡口。"]
    expected = "\n\n".join("　　" + line for line in lines)

    def rendered(name):
        locate(lines[-1])
        nodes = ElementTree.parse(OUT / "last.xml").iter("node")
        body, = [n.get("content-desc") for n in nodes if lines[-1] in n.get("content-desc", "")]
        assert body == expected, repr(body)
        screen(name)
        with Image.open(OUT / f"{name}.png") as image:
            return image.convert("RGB").crop((0, 24, image.width, image.height - 24))

    original = pages["/1"]
    try:
        tokens = ("&amp;nbsp;", "&amp;amp;amp;nbsp;", "&amp;amp;#xA0;")
        paragraphs = [token * 8 + line for token, line in zip(tokens, lines)]
        pages["/1"] = "<article>" + "<br><br>".join(paragraphs) + "</article>"
        locate("^" + labels["refresh"] + "$", tap=True)
        online = rendered("flutter-online-spaces")
        # Reopen a pre-fix cache with the site unavailable. Neither deletion nor a refetch should be required.
        path = copy_device_database()
        key = f"text:{len(base + '/book')}:{base}/book:{base}/1"
        legacy = "\n\n".join("&nbsp;" * 8 + line for line in lines)
        db = sqlite3.connect(path)
        try:
            with db:
                saved, = db.execute("SELECT value FROM caches WHERE key=?", (key,)).fetchone()
                assert saved.split() == lines, repr(saved)
                db.execute("UPDATE caches SET value=? WHERE key=?", (legacy, key))
            assert db.execute("pragma wal_checkpoint(truncate)").fetchone()[0] == 0
        finally:
            db.close()
        del pages["/1"]
        reads = requests.count("/1")
        restore_fixture_database(path)
        locate("山中来信314", tap=True)
        offline = rendered("flutter-legacy-spaces")
        assert online.size == offline.size and ImageChops.difference(online, offline).getbbox() is None
        db = sqlite3.connect(copy_device_database())
        try:
            assert db.execute("SELECT value FROM caches WHERE key=?", (key,)).fetchone() == (legacy,)
            assert requests.count("/1") == reads
            with db:
                db.execute("UPDATE caches SET value=? WHERE key=?", ("\n\n".join(paragraphs * 12), key))
            assert db.execute("pragma wal_checkpoint(truncate)").fetchone()[0] == 0
        finally:
            db.close()
        print("Verified three paragraphs with eight escaped spaces online and offline, preserving the old cache", flush=True)
        shell("cmd", "uimode", "night", "yes")
        try:
            restore_fixture_database(path)
            locate("山中来信314", tap=True)
            locate(r"^1 / \d+, 第一章 山中来信$")
            shell("input", "keyevent", "PAGE_DOWN")
            locate(r"^2 / \d+, 第一章 山中来信$")
            locate(lines[-1])
            xml = (OUT / "last.xml").read_text().lower()
            assert "nbsp;" not in xml and "#xa0;" not in xml and all("　　" + line in xml for line in lines)
            assert requests.count("/1") == reads
            screen("flutter-night-legacy-spaces")
            with Image.open(OUT / "flutter-night-legacy-spaces.png") as image:
                assert max(image.convert("RGB").getpixel((5, image.height // 2))) < 100
            print("Verified night reading on page 2 with nested escapes and no network reload", flush=True)
        finally:
            shell("am", "force-stop", APP)
            shell("cmd", "uimode", "night", "no")
    finally:
        pages["/1"] = original


def check_cached_release(pages, requests):
    sentence = "清晨，山里的邮差送来一封信。"

    def check_body():
        locate("山里的邮差")
        nodes = ElementTree.parse(OUT / "last.xml").iter("node")
        body, = [n.get("content-desc").replace("\n", "") for n in nodes if "山里的邮差" in n.get("content-desc", "")]
        assert body == "　　" + sentence, repr(body)

    check_body()
    back()
    locate("是否将《山中来信314》放入书架")
    locate("^确定$", tap=True)
    check_body()
    back()
    locate("^删除书籍$")
    shell("am", "force-stop", APP)
    reads = requests.count("/1")
    assert reads > 0, requests
    pages.clear()
    launch()
    locate("山中来信314", tap=True)
    check_body()
    assert requests.count("/1") == reads, requests
    screen("flutter-offline-reading")
    print("Verified API 24 Release with escaped online spaces and offline cold start", requests, flush=True)


def compare_books():
    def check_order(first, second):
        deadline = time.monotonic() + 20
        while time.monotonic() < deadline:
            locate("^" + first)
            positions = {}
            for node in ElementTree.parse(OUT / "last.xml").iter("node"):
                for name in (first, second):
                    if any(node.get(attr, "").startswith(name) for attr in ("content-desc", "text")):
                        # The bottom bar can repeat the current source name below both rows.
                        positions.setdefault(name, int(re.findall(r"\d+", node.get("bounds"))[1]))
            if len(positions) == 2 and positions[first] < positions[second]:
                return
        raise AssertionError(f"Expected {first} above {second}, got {positions}")

    mirror_text = "渡船送来了一封回信。"
    mirror_picture = ""
    requests = []
    pages = {
        "/search?q=314": ('<div class="novel"><a href="/book">山中来信314</a><b>林舟</b>'
                          '<p>一封寄往山里的信。</p><i>第二章 渡口</i><img src="/letter.png"></div>'),
        "/book": ('<h1>山中来信314</h1><b>林舟</b><p>一封寄往山里的信。</p><i>第二章 渡口</i>'
                  '<a href="/toc">目录</a>'),
        "/toc": '<li><a href="/1">第一章 山中来信</a></li><li><a href="/2">第二章 渡口</a></li>',
        "/1": '<article>清晨，山里的邮差送来一封信。</article>',
        "/2": '<article>小船在渡口停靠。</article>',
    }

    if MIN_SDK:
        pages["/1"] = pages["/1"].replace("<article>", "<article>" + "&amp;nbsp;" * 8)

    class Site(BaseHTTPRequestHandler):
        def do_GET(self):
            target = unquote(self.path)
            requests.append(target)
            mirror = target.startswith("/mirror/")
            path = target.removeprefix("/mirror") if mirror else target
            if path == "/search?q=山中来信314":
                path = "/search?q=314"
            elif path == "/letter.png":
                self.send_response(200)
                self.send_header("Content-Type", "image/png")
                self.end_headers()
                self.wfile.write((FIXTURES / "cover.png").read_bytes())
                return
            elif mirror and path == "/search?q=314":
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.end_headers()
                self.wfile.write(b"<html></html>")
                return
            body = pages.get(path)
            if body and mirror:
                body = body.replace('href="/', 'href="/mirror/')
                body = body.replace('src="/', 'src="/mirror/')
                body = body.replace("<b>林舟</b>", "<b>作者：林舟</b>")
                if path == "/1":
                    body = f"<article>{mirror_text}{mirror_picture}</article>"
            if not body:
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.end_headers()
            self.wfile.write(body.encode())

    with ThreadingHTTPServer(("127.0.0.1", 0), Site) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            base = f"http://10.0.2.2:{server.server_port}"
            source = {
                # v1.3.1's changeSourceByGroup excludes SQL NULL even when filtering all groups.
                "bookSourceName": "内网书库", "bookSourceUrl": base, "bookSourceType": 0, "enabled": True,
                "bookSourceGroup": "中文小说",
                "searchUrl": base + "/search?q={{key}}",
                "ruleSearch": {"bookList": "div.novel", "name": "a@text", "author": "b@text",
                               "bookUrl": "a@href", "intro": "p@text", "lastChapter": "i@text", "coverUrl": "img@src"},
                "ruleBookInfo": {"name": "h1@text", "author": "b@text", "intro": "p@text",
                                 "tocUrl": "a@href", "lastChapter": "i@text"},
                "ruleToc": {"chapterList": "li", "chapterName": "a@text", "chapterUrl": "a@href"},
                "ruleContent": {"content": "article@html"},
            }
            mirror = dict(source, bookSourceUrl=base + "/mirror", bookSourceName="备用书库", bookSourceGroup="备用小说",
                          searchUrl=base + "/mirror/search?q={{key}}", customOrder=1)
            link = "funread://source/bookSource?" + urlencode({"src": json.dumps([source, mirror], separators=(",", ":"))})
            for version, package in (("flutter", APP), ("original", "com.farfarfun.funread")):
                mirror_text = "渡船送来了一封回信。"
                if version == "original":
                    adb("install", "build/baseline.apk", timeout=120)
                    shell("am", "start", "-W", "-n", f"{package}/.ui.welcome.WelcomeActivity")
                    first_run(version)
                locate("^搜索$")
                shell("am", "start", "-a", "android.intent.action.VIEW", "-p", package, "-d", link)
                locate("内网书库")
                locate("取消全选（2/2）")
                screen(version + "-book-import")
                locate("^确认$", tap=True)
                locate("^搜索$", tap=True)
                locate("搜索历史")
                shell("input", "tap", *editable_field())
                shell("input", "text", "314")
                locate("^搜索$" if version == "flutter" else "^提交查询$", tap=True)
                locate("山中来信314")
                locate("林舟")
                screen(version + "-book-results")
                locate("山中来信314", tap=True)
                locate("书籍信息")
                locate("^放入书架$")
                locate("^阅读$")
                locate("作者：林舟")
                locate("来源：内网书库")
                locate("目录：第一章", scroll=True)
                screen(version + "-book-details")
                locate("^设置分组$", tap=True, scroll=True)
                locate("分组选择")
                screen(version + "-book-groups")
                locate("^取消$", tap=True)
                locate("^查看目录$", tap=True, scroll=True)
                locate("第二章 渡口")
                screen(version + "-book-toc")
                back()
                locate("^阅读$", tap=True)
                locate(labels["click_regional_config"])
                back()
                if version == "flutter":
                    locate("山里的邮差")
                else:
                    assert "ReadBookActivity" in shell("dumpsys", "window", "displays")
                time.sleep(2)
                screen(version + "-book-reading")
                if MIN_SDK:
                    return check_cached_release(pages, requests)
                if version == "flutter":
                    width, height = map(int, re.findall(r"\d+", shell("wm", "size"))[-2:])
                    shell("input", "tap", width // 2, height // 2)
                    locate("^" + labels["help"] + "$")
                    back()
                    locate("^换源$", tap=True)
                    locate("^内网书库")
                    locate("^刷新$", tap=True)
                    locate("^备用书库", tap=True)
                    locate("渡船送来")
                    screen("flutter-preview-switch")
                back()
                locate("是否将《山中来信314》放入书架")
                screen(version + "-book-keep")
                locate("^否$", tap=True)
                if version == "flutter":
                    locate("来源：备用书库")
                    locate("^放入书架$")
                    locate("^阅读$", tap=True)
                    locate("渡船送来")
                    shell("input", "tap", width // 2, height // 2)
                    locate("^换源$", tap=True)
                    locate("^内网书库", tap=True)
                    locate("山里的邮差")
                    back()
                    locate("是否将《山中来信314》放入书架")
                    locate("^确定$", tap=True)
                    locate("山里的邮差")
                    back()
                    locate("来源：内网书库")
                    print("Verified whole-book switching while previewing, discard and save", flush=True)
                else:
                    locate("^放入书架$", tap=True)
                locate("^删除书籍$")
                screen(version + "-book-saved")
                for kind, title in (("source-variable", "设置源变量"), ("book-variable", "设置书籍变量")):
                    locate("^" + labels["more_options"] + "$", tap=True)
                    locate("设置源变量")
                    locate("设置书籍变量")
                    if kind == "source-variable":
                        assert "离线、搜索与导出" not in (OUT / "last.xml").read_text()
                        screen(version + "-book-menu")
                    locate("^" + title + "$", tap=True)
                    locate("变量说明")
                    screen(version + "-book-" + kind)
                    back()
                    locate("^删除书籍$")
                locate("^删除书籍$", tap=True)
                locate("是否确认删除")
                screen(version + "-book-delete")
                locate("^否$", tap=True)
                locate("^删除书籍$")
                locate("^换源$", tap=True, scroll=True)
                locate("^内网书库")
                # With cached rows v1.3.1 draws the refresh icon but keeps menu_start_stop's initial label.
                locate("^停止$" if version == "original" else "^刷新$", tap=True)
                locate("^备用书库")
                locate("^刷新$")
                screen(version + "-book-switch")
                locate("^备用书库", hold=True)
                for key in ("to_top", "to_bottom", "edit_source", "disable_source", "delete_source"):
                    locate("^" + labels[key] + "$")
                screen(version + "-book-switch-actions")
                locate("^删除源$", tap=True)
                locate("是否确认删除")
                screen(version + "-book-switch-delete")
                locate("^否$", tap=True)
                check_order("内网书库", "备用书库")
                for label, first, second in [("置顶", "备用书库", "内网书库"), ("置底", "内网书库", "备用书库")]:
                    locate("^备用书库", hold=True)
                    locate("^" + label + "$", tap=True)
                    check_order(first, second)
                    locate(r"当前进度 2 / 2")
                    if label == "置顶":
                        screen(version + "-book-switch-top")
                locate("^赞$", tap=True)
                screen(version + "-book-vote")
                locate("^" + labels["more_options"] + "$", tap=True)
                locate("校验作者")
                locate("加载详情页")
                screen(version + "-book-switch-menu")
                locate("^分组$", tap=True)
                locate("^全部书源$")
                locate("^备用小说$")
                screen(version + "-book-switch-groups")
                locate("^中文小说$", tap=True)
                locate("^内网书库")
                locate("^" + labels["more_options"] + "$", tap=True)
                locate(r"^分组\(中文小说\)$", tap=True)
                locate("^全部书源$", tap=True)
                locate("^备用书库")
                locate("^" + labels["more_options"] + "$", tap=True)
                locate("^加载字数$", tap=True)
                locate("字数：10")
                locate("^刷新$")
                screen(version + "-book-switch-words")
                locate("^" + labels["more_options"] + "$", tap=True)
                locate("^加载字数$", tap=True)
                print("Verified source actions, cancel delete, groups and chapter counts", version, flush=True)
                locate("^搜索$", tap=True)
                locate("^清除查询$")
                screen(version + "-book-filter")
                shell("input", "text", "888")
                time.sleep(1)
                locate("888")
                # The bottom progress label still names the last source even when all rows are hidden.
                assert "第二章 渡口" not in (OUT / "last.xml").read_text()
                # One clear operation avoids racing three asynchronous v1.3.1 database queries.
                locate("^清除查询$", tap=True)
                locate("^备用书库", tap=True)
                locate("来源：备用书库")
                locate("目录：第一章", scroll=True)
                locate("^删除书籍$")
                screen(version + "-book-switched")
                locate("^" + labels["img_cover"] + "$", tap=True, scroll=True)
                locate("^" + labels["change_cover_source"] + "$")
                locate("默认封面")
                locate("备用书库")
                locate("内网书库")
                screen(version + "-book-covers")
                locate("内网书库", tap=True)
                locate("来源：备用书库")
                locate("^" + labels["img_cover"] + "$", hold=True, scroll=True)
                if version == "flutter":
                    locate("^封面预览$")
                time.sleep(1)
                screen(version + "-book-cover-photo")
                back()
                locate("来源：备用书库")
                locate("^阅读$", tap=True)
                if version == "flutter":
                    locate("渡船送来")
                else:
                    assert "ReadBookActivity" in shell("dumpsys", "window", "displays")
                    time.sleep(2)
                width, height = map(int, re.findall(r"\d+", shell("wm", "size"))[-2:])
                shell("input", "tap", width // 2, height // 2)
                if version == "original":
                    locate("^" + labels["help"] + "$")
                    back()
                locate("^备用书库$", tap=True)
                locate("^" + labels["edit_book_source"] + "$")
                locate("^" + labels["disable_book_source"] + "$")
                screen(version + "-reader-source")
                back()
                locate("10.0.2.2:", hold=True)
                locate("^" + labels["open_fun"] + "$")
                locate("是否使用外部浏览器打开")
                screen(version + "-reader-browser")
                locate("^" + labels["no"] + "$", tap=True)
                locate("^" + labels["refresh"] + "$", hold=True)
                for key in ("menu_refresh_dur", "menu_refresh_after", "menu_refresh_all"):
                    locate("^" + labels[key] + "$")
                screen(version + "-reader-refresh")
                if version == "flutter":
                    mirror_text = "雨停后，渡船又捎来一封信。"
                    mirror_picture = '<img src="letter.png">'
                    locate("^" + labels["menu_refresh_after"] + "$", tap=True)
                    locate("雨停后")
                    screen("flutter-reader-refreshed")
                    shell("input", "tap", width // 2, height // 2)
                    locate("^章节操作$", tap=True)
                    locate("^" + labels["image_style"] + "$", tap=True, scroll=True)
                    locate("^TEXT$", tap=True)
                    locate("雨停后")
                    locate("本章插图 1 / 1")
                    screen("flutter-reader-network-image")
                    shell("input", "tap", width // 2, height // 2)
                else:
                    back()
                locate("^" + labels["offline_cache"] + "$", tap=True)
                locate("^" + labels["dialog_cancel"] + "$")
                screen(version + "-reader-cache-range")
                locate("^" + labels["dialog_cancel"] + "$", tap=True)
                locate("^" + labels["change_origin"] + "$", hold=True)
                locate("^" + labels["book_change_source"] + "$")
                screen(version + "-reader-change-source")
                locate("^" + labels["chapter_change_source"] + "$", tap=True)
                locate("^内网书库")
                screen(version + "-single-chapter-sources")
                locate("^" + labels["more_options"] + "$", tap=True)
                for title in ("刷新列表", "校验作者", "加载字数", "加载详情页", "加载目录", "分组", "关闭"):
                    locate("^" + title + "$")
                screen(version + "-single-chapter-menu")
                locate("^校验作者$", tap=True)
                check_order("内网书库", "备用书库")
                locate("^" + labels["more_options"] + "$", tap=True)
                locate("^校验作者$", tap=True)
                locate("^内网书库", hold=True)
                locate("^禁用源$")
                locate("^编辑源$")
                screen(version + "-single-chapter-actions")
                back()
                locate("^内网书库", tap=True)
                locate("^第二章 渡口$")
                screen(version + "-single-chapter-list")
                before = requests.count("/toc")
                if version == "flutter":
                    back()
                else:
                    # v1.3.1's 36dp collapse bar below the toolbar has no accessibility text.
                    shell("input", "tap", width // 2, 114)
                locate("^内网书库", hold=True)
                locate("^置顶$", tap=True)
                locate("^备用书库", hold=True)
                locate("^禁用源$", tap=True)
                # The disabled current source remains named in the bottom bar only.
                for _ in range(6):
                    locate("^内网书库")
                    if (OUT / "last.xml").read_text().count("第二章 渡口") == 1:
                        break
                else:
                    raise AssertionError("Disabling a source did not remove its result")
                screen(version + "-single-chapter-disabled")
                locate("^内网书库", tap=True)
                locate("^第二章 渡口$")
                assert requests.count("/toc") == before, "Single-chapter picker discarded its loaded directory"
                if version == "flutter":
                    back()
                    locate("^" + labels["more_options"] + "$", tap=True)
                    locate("^" + labels["book_source_manage"] + "$", tap=True)
                    locate("书源管理界面帮助")
                    back()
                    locate("已停用", tap=True)
                    locate("备用书库")
                    assert "已停用" not in (OUT / "last.xml").read_text()
                    back()
                    check_order("内网书库", "备用书库")
                    locate("^内网书库", tap=True)
                    body = pages.pop("/2")
                    locate("^第二章 渡口$", tap=True)
                    locate("书源请求失败（HTTP 404）")
                    locate("^内网书库")
                    screen("flutter-single-chapter-error")
                    # Some online chapters include a blank paragraph and eight escaped indent markers.
                    pages["/2"] = body.replace("<article>", "<article><br><br>" + "&amp;nbsp;" * 8)
                    locate("^内网书库", tap=True)
                    locate("^第二章 渡口$", tap=True)
                    locate("小船在渡口停靠")
                    assert "nbsp;" not in (OUT / "last.xml").read_text().lower()
                    locate("第一章 山中来信")
                    screen("flutter-single-chapter-saved")
                    shell("input", "tap", width // 2, height // 2)
                    locate("^章节操作$", tap=True)
                    locate("^" + labels["edit_content"] + "$", tap=True, scroll=True)
                    locate("^" + labels["action_save"] + "$")
                    locate("小船在渡口停靠")
                    screen("flutter-single-chapter-editor")
                    back()
                    # Back exits the reader from this menu. Tap the page to dismiss it.
                    locate("^章节操作$")
                    shell("input", "tap", width // 2, height // 2)
                    locate("小船在渡口停靠")
                    shell("input", "tap", width // 2, height // 2)
                else:
                    locate("^第二章 渡口$", tap=True)
                    time.sleep(2)
                    screen("original-single-chapter-saved")
                    shell("input", "tap", width // 2, height // 2)
                locate("^备用书库$")
                shell("input", "tap", width * 3 // 10, 52)
                locate("来源：备用书库")
                locate("^删除书籍$")
                screen(version + "-reader-info")
                if version == "flutter":
                    locate("^阅读$", tap=True)
                    locate("小船在渡口停靠")
                    assert "nbsp;" not in (OUT / "last.xml").read_text().lower()
                    locate("第一章 山中来信")
                    screen("flutter-single-chapter-reopened")
                    conn = sqlite3.connect(copy_device_database())
                    try:
                        assert conn.execute("PRAGMA quick_check").fetchall() == [("ok",)]
                        saved = conn.execute("SELECT origin,bookUrl,durChapterIndex,type & 1024 FROM books WHERE name=?",
                                             ("山中来信314",)).fetchall()
                        assert saved == [(base + "/mirror", base + "/mirror/book", 0, 0)], saved
                        assert conn.execute("SELECT customCoverUrl FROM books WHERE name=?",
                                            ("山中来信314",)).fetchone() == (base + "/letter.png",)
                        assert conn.execute("SELECT count(*) FROM searchBooks WHERE name='山中来信314'").fetchone() == (2,)
                        edits = conn.execute("SELECT key,value FROM caches WHERE key LIKE 'edit:text:%'").fetchall()
                        assert len(edits) == 1 and edits[0][0].endswith(":" + base + "/mirror/1"), edits
                        assert edits[0][1].strip() == "小船在渡口停靠。", edits
                        cached = conn.execute("SELECT value FROM caches WHERE key LIKE 'text:%' AND key LIKE ?",
                                              ("%:" + base + "/mirror/1",)).fetchall()
                        assert cached == [(mirror_text,)], cached
                        pictures = conn.execute("SELECT value FROM caches WHERE key LIKE 'img:text:%' AND key LIKE ?",
                                                ("%:" + base + "/mirror/1",)).fetchall()
                        assert len(pictures) == 1 and json.loads(pictures[0][0]) == [
                            [base + "/mirror/letter.png"], [len(mirror_text)]], pictures
                        mirror_picture = ""
                        print("Verified a single chapter replacement without changing the book source", flush=True)
                    finally:
                        conn.close()
                    launch()
                    locate("山中来信314", tap=True)
                    locate("小船在渡口停靠")
                    assert "nbsp;" not in (OUT / "last.xml").read_text().lower()
                    screen("flutter-single-chapter-cold-start")
                    # Keep the escaped indentation fixture out of the original app's word count.
                    pages["/2"] = body
                    print("Verified escaped online spaces on replacement, reopen and cold start", flush=True)
                    shell("input", "tap", width // 2, height // 2)
                    locate("^" + labels["change_origin"] + "$", hold=True)
                    locate("^" + labels["chapter_change_source"] + "$", tap=True)
                    locate("^备用书库", hold=True)
                    locate("^删除源$", tap=True)
                    locate("^是$", tap=True)
                    locate("换源会清除本地章节修改")
                    screen("flutter-single-chapter-replace-book")
                    locate("^确定$", tap=True)
                    locate("清晨，山里的邮差")
                    locate("第一章 山中来信")
                    shell("input", "tap", width // 2, height // 2)
                    locate("^内网书库$")
                    print("Verified replacing a deleted current source from the chapter dialog", flush=True)
                    compare_online_spaces(pages, requests, base)
                print("Verified details, preview, discard, save, vote, filter and source change", version, flush=True)
                shell("am", "force-stop", package)
        finally:
            server.shutdown()


def compare_fonts(version):
    locate("^" + labels["text_font"] + "$", tap=True)
    for key in ("sys_folder_picker", "app_folder_picker", "manual_input"):
        locate("^" + labels[key] + "$")
    locate("^SD/Fonts$")
    screen(version + "-font-folder")
    locate("^" + labels["sys_folder_picker"] + "$", tap=True)
    locate("^Documents$", tap=True, scroll=True)
    locate("使用[此该]文件夹", tap=True)
    locate("^允许$", tap=True)
    locate(r"^SampleFont\.ttf$")
    screen(version + "-fonts")
    locate("^" + labels["default_font"] + "$", tap=True)
    for family in ("默认", "衬线", "等宽"):
        locate("^系统" + family + "字体$")
    screen(version + "-font-default")
    back()
    locate(r"^SampleFont\.ttf$", tap=True)
    locate(labels["share_layout"])
    locate("^" + labels["text_font"] + "$", tap=True)
    locate(r"^SampleFont\.ttf$")
    screen(version + "-font-checked")
    locate("^" + labels["default_font"] + "$", tap=True)
    locate("^系统默认字体$", tap=True)
    locate(labels["share_layout"])
    print("Verified folder permission, font choices and reset", version, flush=True)


def import_private_preset():
    original = json.loads(Path("android/app/src/main/assets/defaultData/readConfig.json").read_text())[0]
    path = FIXTURES / "layout.ZIP"
    with ZipFile(path, "w") as archive:
        archive.writestr("readConfig.json", json.dumps({**original, "name": "清晨渡口"}))
    directory = f"/sdcard/Android/data/{APP}/files"
    target = f"{directory}/{path.name}"
    exported = f"{directory}/清晨渡口.zip"
    try:
        adb("push", path, target)
        locate("^" + labels["import_str"] + "$", tap=True)
        locate("^" + labels["app_file_picker"] + "$", tap=True)
        locate(r"^layout\.ZIP$", tap=True)
        screen("flutter-reader-import-local")
        locate("^确定$", tap=True)
        locate("^清晨渡口$")
        screen("flutter-reader-imported")
        locate("^" + labels["export_str"] + "$", tap=True)
        locate("^" + labels["app_folder_picker"] + "$", tap=True)
        locate("^确定$", tap=True)
        locate(r"导出成功.*清晨渡口\.zip")
        with ZipFile(BytesIO(adb("exec-out", "cat", exported))) as archive:
            assert json.loads(archive.read("readConfig.json"))["name"] == "清晨渡口"
        screen("flutter-reader-exported")
        locate("^" + labels["restore"] + "$", tap=True)
        locate("^" + original["name"] + "$", tap=True)
        locate(labels["bg_alpha"])
        locate("^" + original["name"] + "$")
    finally:
        shell("rm", "-f", target, exported)
    print("Verified private ZIP selection, layout import, exported readConfig and reset", flush=True)


def original_book_folder():
    # A temporary VIEW grant expires when FileAssociationActivity finishes.
    locate(labels["select_book_folder"])
    locate(labels["sys_folder_picker"], tap=True)
    locate("^Documents$", tap=True, scroll=True)
    locate("使用[此该]文件夹", tap=True)
    locate("^允许$", tap=True)


def choose_speech_timer():
    # The slider also announces "0 分钟". Tap the separate duration shortcut.
    duration = next(n for n in ElementTree.parse(OUT / "last.xml").iter("node")
                    if "0 分钟" in (n.get("content-desc", "") + n.get("text", ""))
                    and n.get("class") != "android.widget.SeekBar" and n.get("clickable") == "true")
    left, top, right, bottom = map(int, re.findall(r"\d+", duration.get("bounds")))
    shell("input", "tap", (left + right) // 2, (top + bottom) // 2)
    locate("^设定时间$")


def open_shared_txt(version, app, uri):
    shell("am", "start", "-W", "-a", "android.intent.action.VIEW", "--grant-read-uri-permission",
          "-d", uri, "-t", "text/plain", "-p", app)
    if version == "flutter":
        locate("导入分享文件")
        locate("^导入$", tap=True)
    else:
        original_book_folder()
    locate(labels["click_regional_config"])


def select_reader_word(version, width, height):
    # Both editions show the first line of the second paragraph at this height.
    x, y = width * 3 // 8, height * 26 // 100
    shell("input", "swipe", x, y, x, y, 1200)
    if version == "original":
        # TextActionMenu is a non-focusable PopupWindow outside the dumped accessibility tree.
        locate("^" + labels["select_end"] + "$")
        handle = next(n for n in ElementTree.parse(OUT / "last.xml").iter("node")
                      if n.get("content-desc") == labels["select_end"])
        left, _, _, bottom = map(int, re.findall(r"\d+", handle.get("bounds")))
        return left, bottom
    locate("^" + labels["dict"] + "$")


def check_dictionary(version, app, uri):
    original = version == "original"
    requests = []

    class Dictionary(BaseHTTPRequestHandler):
        def do_GET(self):
            requests.append(unquote(self.path))
            body = ('<div id="poem-list-items"><div id="right-panel">忽略甲</div><b>停顿符号</b>'
                    f'<a href="{base}/detail">详解</a></div>'
                    '<div id="cy"><div id="header">忽略乙</div><b>句中短暂停顿</b></div>').encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    with ThreadingHTTPServer(("127.0.0.1", 0), Dictionary) as server:
        base = f"http://10.0.2.2:{server.server_port}"
        rules = json.loads(Path("android/app/src/main/assets/defaultData/dictRules.json").read_text())
        for index, row in enumerate(rules):
            row.update(urlRule=base + f"/{index}?q=" + "{{key}}", enabled=index != 1, sortNumber=index)
        link = "funread://source/dictRule?" + urlencode({"src": json.dumps(rules, separators=(",", ":"))})
        shell("am", "start", "-W", "-a", "android.intent.action.VIEW", "-p", app, "-d", link)
        locate(labels["import_dict_rule"])
        locate("全选（0/3）", tap=True)
        locate("取消全选（3/3）")
        screen(version + "-dict-replace")
        locate("^确认$", tap=True)
        locate("^搜索$")
        # Check the entire table before any lookup, so the device never contacts the public sites.
        if original:
            switch_adb_user("0")
        try:
            db = sqlite3.connect(copy_device_database(original=original))
            try:
                saved = db.execute("SELECT name,urlRule,enabled,sortNumber FROM dictRules ORDER BY sortNumber").fetchall()
                assert saved == [(r["name"], r["urlRule"], r["enabled"], r["sortNumber"]) for r in rules], saved
            finally:
                db.close()
        finally:
            if original:
                switch_adb_user("2000")
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            if original:
                shell("am", "start", "-W", "-n", f"{app}/.ui.welcome.WelcomeActivity")
            else:
                launch()
            locate("^搜索$")
            open_shared_txt(version, app, uri)
            back()
            locate("前言")
            width, height = map(int, re.findall(r"\d+", shell("wm", "size"))[-2:])
            handle = select_reader_word(version, width, height)
            if original:
                left, bottom = handle
                shell("input", "tap", min(width - 224, left) + 176, bottom + 20)
            else:
                locate("^" + labels["dict"] + "$", tap=True)
            locate("停顿符号")
            xml = (OUT / "last.xml").read_text()
            assert "海词英文" not in xml and "忽略甲" not in xml and "详解" in xml and "百度汉语" in xml
            assert requests == ["/0?q=，"], requests
            screen(version + "-dict-first")
            locate("海词中文", tap=True)
            locate("句中短暂停顿")
            xml = (OUT / "last.xml").read_text()
            assert "忽略乙" not in xml and "停顿符号" not in xml
            assert requests == ["/0?q=，", "/2?q=，"], requests
            screen(version + "-dict-second")
            back()
            locate("前言")
            print("Verified dictionary order, disabled rule, selection, automatic and second tab", version, requests, flush=True)
        finally:
            server.shutdown()
            shell("am", "force-stop", app)


def check_reader_keys(version):
    from PIL import Image, ImageChops

    # The v1.3.1 reading canvas only exposes the chapter title to accessibility.
    def body(data):
        frame = Image.open(BytesIO(data)).convert("RGB")
        return frame.crop((12, 32, frame.width - 12, frame.height - 72))

    first = body((OUT / (version + "-reader.png")).read_bytes())
    for key, page in (("PAGE_DOWN", 2), ("PAGE_UP", 1)):
        shell("input", "keyevent", key)
        if version == "flutter":
            locate(rf"^{page} / \d+, 前言$")
        time.sleep(1)
        screen(version + "-reader-" + key.lower())
        frame = body((OUT / (version + "-reader-" + key.lower() + ".png")).read_bytes())
        delta = ImageChops.difference(first, frame).convert("L")
        changed = sum(delta.histogram()[33:])
        assert changed > 1000 if page == 2 else changed == 0, (version, key, changed)
    print("Verified physical page keys after closing the first-open grid", version, flush=True)


def compare_reader(*, dictionary=False):
    assert APP.endswith(".debug")
    package = "com.farfarfun.funread"
    # Both selection menus must see the same installed PROCESS_TEXT handlers.
    adb("install", "build/baseline.apk", timeout=120)
    data = ("第一章 山中来信\n" + "清晨，窗外飘着细雨。小路沿着山坡弯向远处，信箱里有一封刚刚送到的信。\n" * 20
            + "第二章 渡口\n河边的渡船缓缓靠岸。\n第三章 归来\n院子里亮起了灯。\n").encode()
    uri = shared_uri("txt", "text/plain", data)
    font = "/sdcard/Documents/SampleFont.ttf"
    try:
        system_font = next(name for name in shell("ls", "/system/fonts").splitlines()
                           if name.startswith("Roboto") and name.endswith(".ttf"))
        shell("mkdir", "-p", "/sdcard/Documents")
        shell("cp", shlex.quote("/system/fonts/" + system_font), font)
        for version, app in (("flutter", APP), ("original", package)):
            if version == "original":
                shell("am", "start", "-W", "-n", f"{app}/.ui.welcome.WelcomeActivity")
                first_run(version)
                locate("^搜索$")
            if dictionary:
                check_dictionary(version, app, uri)
                continue
            open_shared_txt(version, app, uri)
            screen(version + "-reader-grid")
            locate("^" + labels["menu"] + "$", tap=True)
            locate(labels["select_action"])
            locate(labels["read_aloud_prev_paragraph"])
            screen(version + "-reader-grid-actions")
            back()
            locate(labels["click_regional_config"])
            back()
            if version == "flutter":
                locate("山中来信|清晨")
                (OUT / "flutter-reader.xml").write_bytes((OUT / "last.xml").read_bytes())
            else:
                assert "ReadBookActivity" in shell("dumpsys", "window", "displays")
            time.sleep(4)
            screen(version + "-reader")
            check_reader_keys(version)
            width, height = map(int, re.findall(r"\d+", shell("wm", "size"))[-2:])
            shell("input", "tap", width // 2, height // 2)
            locate("^" + labels["help"] + "$")
            screen(version + "-reader-help")
            back()
            locate("^目录")
            screen(version + "-reader-menu")
            # Long-press opens the controls without starting synthesis.
            locate(labels["read_aloud"], hold=True)
            locate(labels["read_aloud_speed"])
            panel = (OUT / "last.xml").read_text()
            (OUT / (version + "-reader-aloud.xml")).write_text(panel)
            for key in ("prev_sentence", "next_sentence", "stop", "flow_sys", "main_menu", "to_backstage"):
                assert labels[key] in panel, key
            screen(version + "-reader-aloud")
            choose_speech_timer()
            locate("^180 分钟$")
            screen(version + "-reader-aloud-timer")
            back()
            locate(labels["flow_sys"], tap=True)
            locate(r"1\.0$")
            screen(version + "-reader-aloud-speed")
            locate(labels["flow_sys"], tap=True)
            locate(labels["setting"], tap=True)
            locate(labels["aloud_config"])
            screen(version + "-reader-aloud-settings")
            # The streaming summary can also mention the engine. Expose the
            # row below it first so we never tap the last few clipped pixels.
            locate("^" + re.escape(labels["sys_tts_config"]) + r"(?:\n|$)", scroll=True)
            screen(version + "-reader-aloud-settings-bottom")
            locate("^" + re.escape(labels["speak_engine"]) + r"(?:\n|$)", tap=True)
            locate("^系统默认$")
            engines = (OUT / "last.xml").read_text()
            (OUT / (version + "-reader-aloud-engines.xml")).write_text(engines)
            for label in ("1.百度", "2.阿里云语音", labels["book"], labels["cancel"], labels["general"]):
                assert label in engines, label
            screen(version + "-reader-aloud-engines")
            locate("^" + labels["more_options"] + "$", tap=True)
            locate(labels["import_default_rule"])
            engine_menu = (OUT / "last.xml").read_text()
            for key in ("import_local", "import_on_line", "export"):
                assert labels[key] in engine_menu, key
            screen(version + "-reader-aloud-engines-menu")
            back()
            # Open the bundled form offline. Never type or submit credentials.
            locate(r"^2\.阿里云语音$", tap=True)
            locate(re.escape(labels["login_source"].replace("%s", "2.阿里云语音")))
            # UIAutomator omits Android hintText on empty Flutter fields. Check
            # the controls here and their exact loginUi schema in the DB copy.
            kind = "EditText" if version == "flutter" else "MultiAutoCompleteTextView"
            fields = [n for n in ElementTree.parse(OUT / "last.xml").iter("node")
                      if n.get("class") == "android.widget." + kind and n.get("enabled") == "true"]
            assert len(fields) == 3, len(fields)
            names = ["AppKey", "AccessKeyId", "AccessKeySecret"]
            if version == "flutter":
                for field, name in zip(fields, names):
                    assert field.get("text", "") in ("", name), name
                assert [field.get("password") for field in fields] == ["false", "false", "true"]
            else:
                assert [field.get("text") for field in fields] == names
            screen(version + "-reader-aloud-login")
            back()
            locate("^系统默认$")
            # A provisional selection is discarded without synthesizing text.
            locate(r"^1\.百度$", tap=True)
            locate("^" + labels["cancel"] + "$", tap=True)
            locate(r"(?:^|\n)" + re.escape(labels["system_tts"]) + "$")
            back()
            locate(labels["main_menu"], tap=True)
            locate("^目录")
            shell("input", "tap", width // 2, height // 2)
            time.sleep(.6)
            handle = select_reader_word(version, width, height)
            if version == "original":
                left, bottom = handle
                screen(version + "-reader-selection")
                # At mdpi the five 14sp labels occupy 190dp, plus the 24dp menu button and 10dp padding.
                shell("input", "tap", min(width, left + 224) - 17, bottom + 20)
                time.sleep(.7)
                screen(version + "-reader-selection-more")
                # The popup uses the same requested x when its first row shrinks to just the back icon.
                shell("input", "tap", left + 17, bottom + 17)
                time.sleep(.6)
                shell("input", "tap", min(width - 224, left) + 62, bottom + 20)
                time.sleep(.6)
                locate("前言")
                assert labels["select_end"] not in (OUT / "last.xml").read_text()
            else:
                for label in [labels["replace"], "复制", labels["bookmark"], labels["read_aloud"], labels["dict"]]:
                    locate("^" + label + "$")
                screen(version + "-reader-selection")
                locate("^" + labels["more_menu"] + "$", tap=True)
                for key in ("search_content", "browser", "share"):
                    locate("^" + labels[key] + "$")
                screen(version + "-reader-selection-more")
                locate("^返回$", tap=True)
                locate("^复制$", tap=True)
            shell("input", "tap", width // 2, height // 2)
            locate("^目录")
            print("Verified text selection menu, expanded actions and copy", version, flush=True)
            locate("^" + labels["interface_setting"], tap=True)
            for key in ("text_size", "text_letter_spacing", "line_size", "paragraph_size",
                        "page_anim_cover", "page_anim_slide", "page_anim_simulation",
                        "page_anim_scroll", "page_anim_none", "share_layout"):
                locate(labels[key])
            screen(version + "-reader-style")
            compare_fonts(version)
            locate("^" + labels["text_indent"], tap=True)
            locate(labels["indent_0"])
            locate(labels["indent_4"])
            screen(version + "-reader-indent")
            back()
            locate(labels["share_layout"])
            locate("^" + labels["information"] + "$", tap=True)
            locate(labels["body_title"])
            locate(labels["title_center"])
            screen(version + "-reader-tips")
            back()
            locate("^" + labels["padding"] + "$", tap=True)
            locate(labels["header"])
            locate(labels["main_body"])
            screen(version + "-reader-padding")
            back()
            shell("input", "tap", width // 2, height // 2)
            locate("^" + labels["setting"] + "$", tap=True)
            for key in ("screen_direction", "keep_light", "pt_hide_status_bar", "pt_hide_navigation_bar", "read_body_to_lh"):
                locate(labels[key])
            screen(version + "-reader-settings")
            locate(labels["keep_light"], tap=True)
            locate("^1分钟$")
            locate("^常亮$")
            screen(version + "-reader-timeout")
            back()
            locate(labels["keep_light"])
            locate(labels["use_zh_layout"], tap=True, scroll=True)
            back()
            time.sleep(1)
            screen(version + "-reader-zh")
            shell("input", "tap", width // 2, height // 2)
            locate("^" + labels["setting"] + "$", tap=True)
            locate(labels["use_zh_layout"], tap=True, scroll=True)
            locate("^" + labels["page_touch_slop_title"], tap=True, scroll=True)
            locate("0 = 系统默认值")
            locate("^确认$")
            screen(version + "-reader-touch-slop")
            locate("^取消$", tap=True)
            locate("^" + labels["custom_page_key"], tap=True, scroll=True)
            locate("自动录入键值")
            screen(version + "-reader-page-keys")
            # Android's hierarchy dump omits the hint on empty edit fields.
            fields = [n for n in ElementTree.parse(OUT / "last.xml").iter("node")
                      if n.get("class") == "android.widget.EditText"]
            assert len(fields) == 2, fields
            x, y, right, bottom = map(int, re.findall(r"\d+", fields[1].get("bounds")))
            shell("input", "tap", (x + right) // 2, (y + bottom) // 2)
            time.sleep(.6)
            shell("input", "keyevent", "PAGE_DOWN")
            locate(r"\b93\b")
            if "mInputShown=true" in shell("dumpsys", "input_method"):
                back()
            screen(version + "-reader-page-key-recorded")
            locate("^重置$", tap=True)
            locate("^确认$")
            assert all("93" not in n.get("text", "") for n in ElementTree.parse(OUT / "last.xml").iter("node")
                       if n.get("class") == "android.widget.EditText")
            locate("^确认$", tap=True)
            locate(labels["custom_page_key"])
            for follow in (True, False):
                for key in ("show_read_title_addition", "read_bar_style_follow_page"):
                    locate(labels[key], tap=True, scroll=True)
                back()
                shell("input", "tap", width // 2, height // 2)
                locate("^" + labels["interface_setting"])
                if follow:
                    screen(version + "-reader-paper-menu")
                    locate("^" + labels["setting"] + "$", tap=True)
                else:
                    locate("^前言$")
            print("Verified reading style, indentation, settings and timeout", version, flush=True)
            locate("^" + labels["interface_setting"], tap=True)
            locate(labels["share_layout"])
            # The Android preview is an image drawn with text, with no accessible name.
            shell("input", "swipe", 42, height - 64, 42, height - 64, 1200)
            locate(labels["dark_status_icon"])
            locate(labels["text_underline"])
            locate(labels["bg_alpha"])
            locate("^午后沙滩$")
            locate("^宁静夜色$")
            screen(version + "-reader-background")
            locate("^" + labels["select_image"] + "$", tap=True)
            for key in ("sys_image_picker", "sys_file_picker", "app_file_picker"):
                locate("^" + labels[key] + "$")
            screen(version + "-reader-image-picker")
            back()
            locate("^" + labels["import_str"] + "$", tap=True)
            for key in ("sys_file_picker", "app_file_picker", "import_on_line"):
                locate("^" + labels[key] + "$")
            screen(version + "-reader-import-picker")
            locate("^" + labels["import_on_line"] + "$", tap=True)
            locate("^输入地址$")
            screen(version + "-reader-import-address")
            locate("^取消$", tap=True)
            locate(labels["bg_alpha"])
            # dialog_read_bg_text.xml also labels the export button as "导入".
            if version == "original":
                locate("^" + labels["import_str"] + "$", resource=package + ":id/iv_export", tap=True)
            else:
                locate("^" + labels["export_str"] + "$", tap=True)
            for key in ("sys_folder_picker", "app_folder_picker", "manual_input"):
                locate("^" + labels[key] + "$")
            screen(version + "-reader-export-picker")
            back()
            locate(labels["bg_alpha"])
            print("Verified image and theme pickers, network input and cancellation", version, flush=True)
            locate("^" + labels["restore"] + "$", tap=True)
            locate("选择预设布局")
            locate("纯白极简")
            screen(version + "-reader-background-presets")
            back()
            locate("^" + labels["text_color"] + "$", tap=True)
            locate("^选择颜色$")
            locate("^确认$")
            screen(version + "-reader-text-color")
            locate("^预置颜色$", tap=True)
            locate("^自定义颜色$")
            screen(version + "-reader-palette")
            locate("^自定义颜色$", tap=True)
            locate("^预置颜色$")
            back()
            locate(labels["bg_alpha"])
            if version == "flutter":
                import_private_preset()
            back()
            shell("input", "tap", width // 2, height // 2)
            locate(labels["set_charset"], tap=True)
            locate("UTF-8", timeout=15)
            screen(version + "-reader-charset")
            locate("^取消$", tap=True)
            locate(labels["txt_toc_rule"], tap=True)
            locate(r"目录\(去空白\)")
            screen(version + "-reader-rules")
            locate("^取消$", tap=True)
            locate("^章节操作$" if version == "flutter" else "^" + labels["more_options"] + "$", tap=True)
            locate("^" + labels["bookmark_add"] + "$")
            screen(version + "-reader-actions")
            locate("^" + re.escape(labels["book_page_anim"]) + "$", tap=True)
            for key in ("page_anim", "btn_default_s", "page_anim_cover", "page_anim_slide",
                        "page_anim_simulation", "page_anim_scroll", "page_anim_none"):
                locate("^" + labels[key] + "$")
            screen(version + "-reader-animation")
            back()
            locate("^章节操作$" if version == "flutter" else "^" + labels["more_options"] + "$", tap=True)
            locate("^" + labels["image_style"] + "$", tap=True, scroll=True)
            for style in ("DEFAULT", "FULL", "TEXT", "SINGLE"):
                locate("^" + style + "$")
            screen(version + "-reader-image-style")
            back()
            locate("^章节操作$" if version == "flutter" else "^" + labels["more_options"] + "$", tap=True)
            locate("^" + labels["simulated_reading"] + "$", tap=True)
            for key in ("switch_on", "start_from", "start_chapter", "daily_chapters"):
                locate("^" + labels[key] + "$")
            screen(version + "-reader-simulation")
            locate("^取消$", tap=True)
            locate("^章节操作$" if version == "flutter" else "^" + labels["more_options"] + "$", tap=True)
            locate("^" + labels["edit_content"] + "$", tap=True, scroll=True)
            locate("^" + labels["action_save"] + "$")
            locate("清晨")
            screen(version + "-reader-editor")
            locate("^" + labels["more_options"] + "$", tap=True)
            locate("^" + labels["reset"] + "$")
            locate("^" + labels["copy_all"] + "$")
            screen(version + "-reader-editor-menu")
            locate("^" + labels["reset"] + "$", tap=True)
            locate("^" + labels["action_save"] + "$")
            locate("清晨")
            screen(version + "-reader-editor-reset")
            back()
            locate("^目录", tap=True)
            locate("渡口")
            locate("归来")
            locate("前言")
            locate("709字")
            locate("18字")
            locate("16字")
            screen(version + "-toc")
            locate("^" + labels["more_options"] + "$", tap=True)
            for key in ("txt_toc_rule", "split_long_chapter", "reverse_toc", "use_replace", "load_word_count", "log"):
                locate("^" + labels[key] + "$")
            screen(version + "-toc-menu")
            locate("^" + labels["reverse_toc"] + "$", tap=True)
            locate("归来")
            tree = ElementTree.parse(OUT / "last.xml")
            chapter_y = {}
            for node in tree.iter("node"):
                for title in ("前言", "渡口", "归来"):
                    if title in (node.get("content-desc", "") + node.get("text", "")):
                        chapter_y.setdefault(title, int(re.findall(r"\d+", node.get("bounds"))[1]))
            assert chapter_y["归来"] < chapter_y["渡口"] < chapter_y["前言"], chapter_y
            screen(version + "-toc-reversed")
            locate(r"前言\(1/3\)")
            if version == "flutter":
                locate("^" + labels["more_options"] + "$", tap=True)
                locate("^" + labels["reverse_toc"] + "$", tap=True)
                locate(r"前言\(1/3\)")
                locate("^" + labels["more_options"] + "$", tap=True)
                locate(labels["txt_toc_rule"], tap=True)
                locate(r"^目录(?:\n|$)", tap=True)
                locate("^确认$")
                screen("chosen-toc-rule")
                locate("^确认$", tap=True)
                locate("清晨")
                shell("input", "tap", width // 2, height // 2)
                locate("^目录", tap=True)
                locate("第一章 山中来信")
                locate("709字")
                screen("reindexed-toc")
                locate("^" + labels["more_options"] + "$", tap=True)
                locate("^" + labels["reverse_toc"] + "$", tap=True)
                locate(r"第一章 山中来信\(1/3\)")
                back()
                locate("院子里亮起了灯")
                shell("input", "tap", width // 2, height // 2)
                locate("^目录", tap=True)
                locate(r"第三章 归来\(1/3\)")
                locate("^第三章 归来", tap=True)
                locate("院子里亮起了灯")
                screen("reversed-first")
                conn = sqlite3.connect(copy_device_database())
                try:
                    row = conn.execute(
                        "SELECT bookUrl, durChapterIndex, json_extract(readConfig,'$.reverseToc') "
                        "FROM books WHERE origin='loc_book'").fetchone()
                    assert row and row[1:] == (0, 1), row
                    titles = conn.execute("SELECT title FROM chapters WHERE bookUrl=? ORDER BY [index]",
                                          (row[0],)).fetchall()
                    assert titles == [("第三章 归来",), ("第二章 渡口",), ("第一章 山中来信",)], titles
                    print("Verified reversed TXT order, current chapter, reopen and first chapter selection", flush=True)
                finally:
                    conn.close()
            shell("am", "force-stop", app)
    finally:
        shell("rm", "-f", font)
        shell("content", "delete", "--uri", uri)


def backup_bytes(path):
    # The ZIP is mode 0600. Read its backing file on the disposable emulator without changing permissions.
    assert path.startswith(f"/sdcard/Android/data/{APP}/files/") and ".." not in Path(path).parts
    backing = path.replace("/sdcard/", "/data/media/0/", 1)
    switch_adb_user("0")
    try:
        digest = shell("toybox", "sha256sum", backing).split()[0]
        data = adb("shell", "-T", "cat", backing)
        assert sha256(data).hexdigest() == digest, f"Incomplete device copy: {path}"
        return data
    finally:
        switch_adb_user("2000")


def daily_pdf_backup():
    # Page changes restart the real five-minute idle timer on both builds.
    print("Waiting for the reader's first daily backup", flush=True)
    end = time.monotonic() + 360
    while time.monotonic() < end:
        prefs = json.loads(adb("exec-out", "run-as", APP, "cat", "files/preferences.json"))
        if prefs.get("lastBackup", 0) > 0:
            break
        time.sleep(5)
    else:
        raise AssertionError("Missing reader idle backup")
    directory = f"/sdcard/Android/data/{APP}/files/FunReadBackups"
    print("Local backups", shell("ls", "-laR", directory), flush=True)
    with ZipFile(BytesIO(backup_bytes(directory + "/automatic/backup.zip"))) as archive:
        assert archive.testzip() is None
        assert not any(name.lower().endswith(".pdf") for name in archive.namelist())
        rows = json.loads(archive.read("bookshelf.json"))
        book, = [b for b in rows if b.get("originName") == "funread-shared.pdf"]
        assert book["bookUrl"].startswith("pending-local:/") and "/data/" not in json.dumps(book)
        assert (book["durChapterIndex"], book["durChapterTitle"], book["durChapterPos"]) == (1, "分段_1", 7)
        assert book["totalChapterNum"] == 3 and book["charset"] == "UTF-8"
    print("Verified daily PDF backup at chapter 1 position 7 without the original file or path", flush=True)


def compare_pdf(*, fresh=False):
    if fresh:
        adb("install", "build/baseline.apk", timeout=120)
        shell("am", "start", "-W", "-n", "com.farfarfun.funread/.ui.welcome.WelcomeActivity")
        first_run("original")
        locate("^搜索$")
    mime = "application/pdf"
    uri = shared_uri("pdf", mime, (FIXTURES / "pages.pdf").read_bytes())
    width, height = map(int, re.findall(r"\d+", shell("wm", "size"))[-2:])
    try:
        for version, app in (("original", "com.farfarfun.funread"), ("flutter", APP)):
            shell("am", "start", "-W", "-a", "android.intent.action.VIEW", "--grant-read-uri-permission",
                  "-d", uri, "-t", mime, "-p", app)
            if version == "flutter":
                locate("导入分享文件")
                locate(r"funread-shared\.pdf")
                screen("flutter-pdf-import")
                locate("^导入$", tap=True)
            elif fresh:
                original_book_folder()
            if fresh:
                locate(labels["click_regional_config"])
                back()
            if version == "flutter":
                pdf_page(1)
            painted(version + "-pdf-first", (255, 0, 0))
            shell("input", "tap", width // 2, height // 2)
            if fresh:
                locate("^" + labels["help"] + "$")
                back()
            locate("^目录")
            screen(version + "-pdf-menu")
            locate("^" + labels["set_charset"] + "$", tap=True)
            locate("^取消$")
            screen(version + "-pdf-charset")
            if fresh:
                if version == "original":
                    field = app + ":id/edit_view"
                    locate(".*", resource=field, tap=True)
                    # The original AutoCompleteTextView popup is absent from the accessibility tree.
                    locate(".*", resource=field)
                    node, = [n for n in ElementTree.parse(OUT / "last.xml").iter("node") if n.get("resource-id") == field]
                    assert node.get("focused") == "true"
                    x, _, right, bottom = map(int, re.findall(r"\d+", node.get("bounds")))
                    screen("original-pdf-charset-options")
                    shell("input", "tap", (x + right) // 2, bottom + 10)
                    locate("^UTF-8$", resource=field)
                else:
                    shell("input", "tap", *editable_field())
                    locate("^UTF-8$")
                    screen("flutter-pdf-charset-options")
                    locate("^UTF-8$", tap=True)
                    locate("^确定$")
                    field, = [n for n in ElementTree.parse(OUT / "last.xml").iter("node")
                              if n.get("class") == "android.widget.EditText"]
                    assert field.get("text") == "UTF-8", field.attrib
                locate("^确定$", tap=True)
                if version == "flutter":
                    pdf_page(1)
                    shell("input", "tap", width // 2, height // 2)
            else:
                locate("^取消$", tap=True)
            locate("^目录", tap=True)
            for chapter in range(3):
                locate(fr"^分段_{chapter}(?:\n|$)")
            screen(version + "-pdf-toc")
            locate(r"^分段_1(?:\n|$)", tap=True)
            if version == "flutter":
                pdf_page(11)
            painted(version + "-pdf-eleven", (0, 0, 255))
            shell("input", "tap", width * 9 // 10, height // 2)
            if version == "flutter":
                pdf_page(12)
            painted(version + "-pdf-twelve", (255, 0, 0))
            if fresh and version == "flutter":
                daily_pdf_backup()
            back()
            time.sleep(2)
            original = version == "original"
            if original:
                switch_adb_user("0")
            try:
                db = sqlite3.connect(copy_device_database(original=original))
                try:
                    row, = db.execute("SELECT durChapterIndex,durChapterTitle,durChapterPos FROM books "
                                      "WHERE lower(originName) LIKE '%.pdf'").fetchall()
                    print(version, "PDF position on page 12", row, flush=True)
                    assert row == ((1, "分段_1", 7) if original else (11, "第 12 页", 0)), row
                    if fresh:
                        assert db.execute("SELECT charset FROM books WHERE lower(originName) LIKE '%.pdf'").fetchall() == [("UTF-8",)]
                    else:
                        form, = db.execute("SELECT loginUi FROM httpTTS WHERE id=-29").fetchone()
                        assert [row["name"] for row in json.loads(form)] == ["AppKey", "AccessKeyId", "AccessKeySecret"]
                        print("Verified bundled speech login fields and cancellation", version, flush=True)
                    if not original:
                        titles = dict(db.execute("SELECT originName,name FROM books"))
                        assert titles["funread-shared.pdf"] == "funread-shared", titles
                        if not fresh:
                            assert titles["书籍.txt"] == "书籍" and titles["funread-shared.epub"] == "雪 & 书", titles
                finally:
                    db.close()
            finally:
                if original:
                    switch_adb_user("2000")
    finally:
        shell("content", "delete", "--uri", uri)


def epub_reader():
    mime = "application/epub+zip"
    uri = shared_uri("epub", mime, (FIXTURES / "ci.epub").read_bytes())
    try:
        shell("am", "start", "-W", "-a", "android.intent.action.VIEW", "--grant-read-uri-permission",
              "-d", uri, "-t", mime, "-p", APP)
        locate("导入分享文件")
        locate("^导入$", tap=True)
        locate("冬日小记")
        locate("shān")
        locate("落雪")
        assert "hidden-" not in (OUT / "last.xml").read_text()
        screen("flutter-epub-raw")
        width, height = map(int, re.findall(r"\d+", shell("wm", "size"))[-2:])

        def action(key):
            shell("input", "tap", width // 2, height // 2)
            locate("^章节操作$", tap=True)
            locate("^" + labels[key] + "$", tap=True, scroll=True)

        action("del_ruby_tag")
        locate("山路")
        locate("冬日小记")
        assert "shān" not in (OUT / "last.xml").read_text()
        action("del_h_tag")
        locate("山路")
        xml = (OUT / "last.xml").read_text()
        assert "冬日小记" not in xml and "shān" not in xml
        screen("flutter-epub-tags")
        action("image_style")
        locate("^TEXT$", tap=True)
        locate("雪后初晴")
        locate("本章插图 1 / 1")
        screen("flutter-epub-inline")
        action("image_style")
        locate("^SINGLE$", tap=True)
        locate("初雪")
        shell("input", "tap", width * 9 // 10, height // 2)
        locate("落雪")
        shell("input", "tap", width * 9 // 10, height // 2)
        locate("本章插图 1 / 1")
        screen("flutter-epub-single")
        def picture_action(key):
            locate("本章插图 1 / 1", hold=True)
            locate("^" + labels[key] + "$", tap=True)

        locate("本章插图 1 / 1", hold=True)
        for key in ("show", "refresh", "action_save", "menu", "select_folder"):
            locate("^" + labels[key] + "$")
        screen("flutter-epub-actions")
        locate("^" + labels["select_folder"] + "$", tap=True)
        locate("^" + labels["app_folder_picker"] + "$")
        back()
        picture_action("show")
        locate("插图预览")
        assert "向右旋转" not in (OUT / "last.xml").read_text()
        screen("flutter-epub-picture")
        back()
        picture_action("refresh")
        picture_action("action_save")
        locate("^" + labels["app_folder_picker"] + "$", tap=True)
        locate("^确定$", tap=True)
        locate("保存成功")
        directory = f"/sdcard/Android/data/{APP}/files"
        saved, = re.findall(r"(?m)^FunRead_\d+_1\.png$", shell("ls", directory))
        try:
            assert adb("exec-out", "cat", f"{directory}/{saved}") == (FIXTURES / "cover.png").read_bytes()
        finally:
            shell("rm", "-f", f"{directory}/{saved}")
        picture_action("menu")
        locate("^章节操作$")
        print("Verified EPUB illustration actions, folder cancellation, preview, refresh and saved PNG", flush=True)
        conn = sqlite3.connect(copy_device_database())
        try:
            config, = conn.execute("SELECT readConfig FROM books WHERE bookUrl LIKE '%.epub'").fetchone()
            book = json.loads(config)
            assert (book["delTag"], book["imageStyle"], book["pageAnim"]) == (6, "SINGLE", 0), book
            assert not conn.execute("SELECT 1 FROM caches WHERE key LIKE 'edit:text:%'").fetchall()
            print("Verified EPUB heading, pronunciation, inline artwork, single page and cover animation", flush=True)
        finally:
            conn.close()
    finally:
        shell("content", "delete", "--uri", uri)


def write_fixture(target, data):
    assert APP == "com.farfarfun.funread.flutter.debug"
    adb("shell", "-T", "run-as", APP, "sh", "-c", f"'cat > {target}'", data=data)
    assert shell("run-as", APP, "toybox", "sha256sum", target).split()[0] == sha256(data).hexdigest()


def restore_fixture_database(path):
    assert APP == "com.farfarfun.funread.flutter.debug"
    db = "databases/funread.db"
    shell("run-as", APP, "rm", "-f", db + "-shm", db + "-wal")
    write_fixture(db, path.read_bytes())
    launch()


def seed_offline_media(*, audio):
    # Only the disposable debug install permits run-as. Seed a book with no live source.
    assert APP == "com.farfarfun.funread.flutter.debug"
    path = copy_device_database()
    key = "00000000-0000-4000-8000-00000000000" + ("1" if audio else "2")
    directory = "databases/media/" + key
    shell("run-as", APP, "mkdir", "-p", directory)

    files = ["ci.wav"] if audio else ["cover.png", "cover.png"]
    for i, name in enumerate(files):
        write_fixture(f"{directory}/{i}", (FIXTURES / name).read_bytes())
    origin = "https://audio.example.invalid" if audio else "https://manga.example.invalid"
    url = origin + "/book"
    track = url + "/track"
    conn = sqlite3.connect(path)
    try:
        with conn:
            conn.execute("INSERT INTO books(bookUrl,name,type,origin,totalChapterNum,durChapterPos) VALUES(?,?,?,?,1,?)",
                         (url, "OfflineAudio" if audio else "OfflineManga", 32 if audio else 64,
                          origin, 65000 if audio else 1))
            conn.execute("INSERT INTO chapters(bookUrl,url,title,[index],baseUrl,isVolume,isVip,isPay) VALUES(?,?,?,0,?,0,0,0)",
                         (url, track, "OfflineTrack" if audio else "OfflinePages", url))
            conn.execute("INSERT INTO caches(key,value,deadline) VALUES(?,?,0)",
                         (f"media:{len(url)}:{url}:{track}", json.dumps([key, len(files), audio])))
        assert conn.execute("pragma integrity_check").fetchall() == [("ok",)]
        assert conn.execute("pragma wal_checkpoint(truncate)").fetchone()[0] == 0
    finally:
        conn.close()
    restore_fixture_database(path)
    return url


def offline_manga():
    url = seed_offline_media(audio=False)
    locate("^全部", tap=True)
    locate("OfflineManga", tap=True, scroll=True)
    end_page = r"OfflinePages.*页数2/2.*总进度100[.]0%"
    locate(end_page)
    painted("offline-manga-image", (0x12, 0x34, 0x56), 90000)
    width, height = map(int, re.findall(r"\d+", shell("wm", "size"))[-2:])
    shell("input", "swipe", width // 2, height // 4, width // 2, height // 4, 900)
    locate("^2 / 2$")
    locate("^上一张$", tap=True)
    locate("^1 / 2$")
    back()
    try:
        locate(end_page)
    except AssertionError:
        print(shell("dumpsys window | grep -E 'mCurrentFocus|mFocusedApp|ImmersiveModeConfirmation' | head -10"), flush=True)
        events = shell("timeout 4 uiautomator events | head -20")
        for event in events.splitlines():
            print(" ".join(re.findall(r"(?:EventType|PackageName|ClassName): [^;]+", event)), flush=True)
        raise
    screen("offline-manga-page")
    shell("input", "tap", width // 2, height // 2)
    locate(labels["more_options"], tap=True)
    locate("预下载10页")
    locate(labels["hide_manga_title"], tap=True, scroll=True)
    locate(labels["chapter_list"], tap=True)
    locate("^书签", tap=True)
    locate(labels["bookmark_add"], tap=True)
    locate("第 2 页")
    back()
    back()
    locate(r"OfflinePages.*页数2/2")
    conn = sqlite3.connect(copy_device_database())
    try:
        assert conn.execute("SELECT durChapterIndex, durChapterPos FROM books WHERE bookUrl=?", (url,)).fetchone() == (0, 1)
        assert conn.execute("SELECT chapterIndex, chapterPos FROM bookmarks WHERE bookName='OfflineManga'").fetchall() == [(0, 1)]
    finally:
        conn.close()
    launch()
    locate("OfflineManga", tap=True, scroll=True)
    locate(r"OfflinePages.*页数2/2")
    shell("input", "tap", width // 2, height // 2)
    locate(labels["chapter_list"], tap=True)
    locate("^书签", tap=True)
    locate("第 2 页")
    screen("offline-manga-bookmark")
    back()
    back()
    launch()


def has_media_session(sessions, package, state, chapter, *, chapter_controls=None):
    # Dumpsys includes every player. Match the app, playback state and
    # current chapter in the same session, even if another app is playing.
    for session in re.split(r"(?m)^\s*package=", sessions)[1:]:
        if (session.splitlines()[0].strip() == package
                and re.search(r"state=PlaybackState .*?state=(?:" + state + r")\b", session)
                and re.search(r"metadata: .*description=.*" + re.escape(chapter), session)):
            if chapter_controls is not None:
                playback = re.search(r"state=PlaybackState .+ actions=(\d+), custom actions=\[(.*?)\], active item", session)
                if not playback:
                    continue
                # On Android 13+ chapter buttons are custom media actions.
                # Compatibility mode replaces both with standard previous/next.
                skip = int(playback[1]) & (16 | 32)
                names = [labels[key] in playback[2] for key in ("previous_chapter", "next_chapter")]
                if names != [chapter_controls] * 2 or skip != (0 if chapter_controls else 48):
                    continue
            return True
    return False


def check_system_tts():
    assert APP == "com.farfarfun.funread.flutter.debug"
    voice = "org.funread.testvoice"
    setting = "tts_default_synth"
    previous = shell("settings", "get", "secure", setting)
    data = ("第一章 山中来信\n" + "窗外细雨落在河面，岸边的荷叶轻轻摇动。" * 75
            + "\n合成失败样例\n接续朗读样例\n第二章 渡口\n渡船靠岸。接续朗读样例\n").encode()

    def events():
        return shell("logcat", "-d", "-v", "raw", "-s", "FunReadTestVoice:I").splitlines()

    def wait_for_event(name, count=1):
        for _ in range(60):
            entries = events()
            if entries.count(name) >= count:
                return
            time.sleep(.5)
        raise AssertionError((name, count, entries))

    def state(expected, *, chapter_controls=None):
        for _ in range(60):
            sessions = shell("dumpsys", "media_session")
            if has_media_session(sessions, APP, expected, chapter, chapter_controls=chapter_controls):
                return
            time.sleep(.5)
        raise AssertionError((expected, chapter, sessions[:3500]))

    # flutter_tts connects to the default engine at process startup.
    adb("install", "build/test-voice.apk", timeout=90)
    try:
        shell("am", "force-stop", APP)
        shell("settings", "put", "secure", setting, voice)
        assert shell("settings", "get", "secure", setting) == voice
        launch()
        uri = shared_uri("txt", "text/plain", data)
        try:
            shell("am", "start", "-W", "-a", "android.intent.action.VIEW", "--grant-read-uri-permission",
                  "-d", uri, "-t", "text/plain", "-p", APP)
            locate("导入分享文件")
            locate("^导入$", tap=True)
            locate(labels["click_regional_config"])
            back()
            page = locate(r"^1 / (\d+), (.+)$")
            assert int(page[1]) >= 3, page[0]
            chapter = page[2]
            screen("tts-first")
            width, height = map(int, re.findall(r"\d+", shell("wm", "size"))[-2:])
            shell("input", "tap", width // 2, height // 2)
            locate("^" + labels["help"] + "$")
            back()
            locate("^" + labels["read_aloud"] + "$", tap=True)
            wait_for_event("paragraph")
            state("PLAYING|3")
            moved = locate(r"^(\d+) / " + page[1] + ", " + re.escape(chapter) + "$", timeout=30)
            # The service sends a range marker one second into the silence.
            if moved[1] == "1":
                moved = locate(r"^([2-9]|[1-9]\d+) / " + page[1] + ", " + re.escape(chapter) + "$")
            assert int(moved[1]) > 1, moved[0]
            screen("tts-range")
            shell("input", "tap", width // 2, height // 2)
            locate("^" + labels["pause"] + "$")
            panel = (OUT / "last.xml").read_text()
            (OUT / "tts-controls.xml").write_text(panel)
            for key in ("previous_chapter", "prev_sentence", "next_sentence", "next_chapter", "stop",
                        "read_aloud_speed", "flow_sys", "main_menu", "to_backstage", "setting"):
                assert labels[key] in panel, key
            screen("tts-controls")
            locate("^" + labels["pause"] + "$", tap=True)
            state("PAUSED|2")
            locate("^" + labels["audio_play"] + "$")
            choose_speech_timer()
            locate("^90 分钟$", tap=True)
            locate("^90 分钟$")
            screen("tts-paused")
            state("PAUSED|2", chapter_controls=True)
            locate("^" + labels["setting"] + "$", tap=True)
            locate(labels["aloud_config"])
            locate(labels["system_media_control_compatibility_change"], tap=True, scroll=True)
            state("PAUSED|2", chapter_controls=False)
            locate(labels["system_media_control_compatibility_change"], tap=True, scroll=True)
            state("PAUSED|2", chapter_controls=True)
            back()
            # Saving displays a SnackBar over the bottom settings button.
            # Verify the timer survived the dialog, then use the top play row.
            locate("^90 分钟$")
            locate("^" + labels["set_timer"] + "$", tap=True)
            state("PAUSED|2", chapter_controls=True)
            locate("^" + labels["audio_play"] + "$", tap=True)
            wait_for_event("paragraph", 2)
            state("PLAYING|3")
            locate("^" + labels["to_backstage"] + "$", tap=True)
            locate(labels["bookshelf"])
            state("PLAYING|3")
            screen("tts-shelf")
            locate("书籍", tap=True)
            locate(r"^([2-9]|[1-9]\d+) / " + page[1] + ", " + re.escape(chapter) + "$")
            state("PLAYING|3")
            assert events().count("paragraph") == 2, events()
            screen("tts-reopened")
            shell("input", "keyevent", "HOME")
            state("PLAYING|3")
            shell("cmd", "media_session", "dispatch", "pause")
            state("PAUSED|2")
            shell("cmd", "media_session", "dispatch", "play")
            wait_for_event("paragraph", 3)
            state("PLAYING|3")
            shell("cmd", "media_session", "dispatch", "next")
            wait_for_event("synthesis-error")
            wait_for_event("next-paragraph")
            state("PLAYING|3", chapter_controls=True)
            # The chapter callbacks are independent of headset paragraph skip.
            shell("input", "keyevent", "KEYCODE_MEDIA_FAST_FORWARD")
            wait_for_event("next-paragraph", 2)
            chapter = "第二章 渡口"
            state("PLAYING|3", chapter_controls=True)
            shell("input", "keyevent", "KEYCODE_MEDIA_REWIND")
            wait_for_event("paragraph", 4)
            chapter = page[2]
            state("PLAYING|3", chapter_controls=True)
            shell("cmd", "media_session", "dispatch", "stop")
            for _ in range(30):
                if not has_media_session(shell("dumpsys", "media_session"), APP, "PLAYING|3", chapter):
                    break
                time.sleep(.5)
            else:
                raise AssertionError("TTS is still playing")
            print("Verified Android TTS range, controls, timer, shelf continuity, system controls, background paragraph and chapter keys, error recovery and stop",
                  page[0], moved[0], events(), flush=True)
        finally:
            shell("content", "delete", "--uri", uri)
    finally:
        (OUT / "tts-events.txt").write_text("\n".join(events()))
        shell("am", "force-stop", APP)
        if previous == "null":
            shell("settings", "delete", "secure", setting)
        else:
            shell("settings", "put", "secure", setting, shlex.quote(previous))
        adb("uninstall", voice, timeout=60)


def offline_audio():
    url = seed_offline_media(audio=True)
    locate("^音频", tap=True)
    locate("OfflineAudio", tap=True, scroll=True)
    locate("^播放$", tap=True)

    def wait_for_state(state):
        # The active slider emits accessibility events faster than uiautomator can wait for idle.
        for _ in range(30):
            sessions = shell("dumpsys", "media_session")
            if has_media_session(sessions, APP, state, "OfflineTrack"):
                return
            time.sleep(1)
        raise AssertionError((APP, state, "OfflineTrack", sessions[:3000]))

    def pause_background(*, sleep=False):
        wait_for_state("PLAYING|3")
        shell("input", "keyevent", "KEYCODE_SLEEP" if sleep else "HOME")
        try:
            time.sleep(2)
            if sleep:
                assert "mWakefulness=Asleep" in shell("dumpsys", "power")
            sessions = shell("dumpsys", "media_session")
            assert has_media_session(sessions, APP, "PLAYING|3", "OfflineTrack"), sessions[:3000]
            shell("cmd", "media_session", "dispatch", "pause")
            time.sleep(1)
            wait_for_state("PAUSED|2")
        finally:
            if sleep:
                shell("input", "keyevent", "KEYCODE_WAKEUP")
                shell("wm", "dismiss-keyguard")
        launch()
        locate("OfflineTrack")
        locate("02:00")
        locate("^播放$")
        return int(locate(r"01:([0-5]\d)")[1])

    def directory():
        # On narrow screens the last player button is clipped. The toolbar
        # offers a second route to the same directory below 364 dp.
        width = int(re.findall(r"(\d+)x\d+", shell("wm", "size"))[-1])
        density = int(re.findall(r"\d+", shell("wm", "density"))[-1])
        if width * 160 < 364 * density:
            locate("^" + re.escape(labels["more_options"]) + "$", tap=True)
        locate("^" + re.escape(labels["chapter_list"]) + "$", tap=True)
        locate("^" + re.escape(labels["bookmark"]))

    paused = pause_background()
    assert paused >= 5, paused
    screen("offline-audio-paused")
    directory()
    locate("^" + re.escape(labels["bookmark"]), tap=True)
    locate("^" + re.escape(labels["bookmark_add"]) + "$", tap=True)
    locate("OfflineTrack")
    screen("offline-audio-bookmark")
    locate(labels["more_options"], tap=True)
    locate("^" + re.escape(labels["stop"]) + "$", tap=True, scroll=True)
    locate("OfflineAudio")
    # copy_device_database force-stops the app before taking the cold-start snapshot.
    conn = sqlite3.connect(copy_device_database())
    try:
        progress = conn.execute("SELECT durChapterIndex,durChapterPos FROM books WHERE bookUrl=?", (url,)).fetchone()
        marks = conn.execute("SELECT chapterIndex,chapterPos FROM bookmarks WHERE bookName='OfflineAudio'").fetchall()
        assert progress[0] == 0 and progress[1] // 1000 == 60 + paused, (progress, paused)
        assert marks == [progress], (marks, progress)
    finally:
        conn.close()
    launch()
    locate("^音频", tap=True)
    locate("OfflineAudio", tap=True, scroll=True)
    locate("^播放$", tap=True)
    resumed = pause_background(sleep=True)
    assert resumed >= paused, (paused, resumed)
    screen("offline-audio-resumed")
    directory()
    locate(labels["more_options"], tap=True)
    locate("^" + re.escape(labels["stop"]) + "$", scroll=True)
    back()
    back()
    # AudioPlayActivity also stops on a long press of the play/pause control.
    locate("^" + re.escape(labels["audio_play"]) + "$", hold=True)
    locate("OfflineTrack")
    assert not re.search(r"state=PlaybackState .*?state=(?:PLAYING|3\b)", shell("dumpsys", "media_session"))
    back()
    locate("OfflineAudio")


def compare_media(*, manga=False, manga_progress=None):
    # The original 364 dp controls row clips its last button on a 320 dp screen.
    # A wider device lets both versions open their own chapter pickers.
    from PIL import Image

    sound = (FIXTURES / "ci.wav").read_bytes()
    audio_headers = {"User-Agent": "FunRead-Audio/526", "Accept-Language": "zh-CN"}
    played = []
    chapters = []
    pages = {}
    panels = {}
    colors = [(23, 161, 187), (232, 149, 47), (109, 64, 194), (32, 172, 85)]
    if manga:
        for index, color in enumerate(colors, 1):
            data = BytesIO()
            Image.new("RGB", (412, 940), color).save(data, format="PNG")
            panels[f"/{index}.png"] = data.getvalue()

    class Site(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path in pages or self.path in panels:
                panel = self.path in panels
                body = panels[self.path] if panel else pages[self.path].encode()
                if panel:
                    played.append(self.path)
                elif self.path.startswith("/chapter/"):
                    chapters.append(self.path)
                self.send_response(200)
                self.send_header("Content-Type", "image/png" if panel else "text/html; charset=utf-8")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
                return
            if self.path not in ("/1.wav", "/2.wav"):
                self.send_error(404)
                return
            # Test the player's request itself, including any range retries.
            if any(self.headers.get(key) != value for key, value in audio_headers.items()):
                self.send_error(403, "Missing configured audio headers")
                return
            played.append(self.path)
            requested = self.headers.get("Range")
            start, end = 0, len(sound) - 1
            if requested:
                match = re.fullmatch(r"bytes=(\d+)-(\d*)", requested)
                if not match or int(match[1]) > end or match[2] and int(match[2]) < int(match[1]):
                    self.send_response(416)
                    self.send_header("Content-Range", f"bytes */{len(sound)}")
                    self.end_headers()
                    return
                start = int(match[1])
                end = min(end, int(match[2] or end))
            self.send_response(206 if requested else 200)
            if requested:
                self.send_header("Content-Range", f"bytes {start}-{end}/{len(sound)}")
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("Content-Type", "audio/wav")
            self.send_header("Content-Length", str(end - start + 1))
            self.end_headers()
            try:
                self.wfile.write(sound[start:end + 1])
            except ConnectionError:
                # Seeking and changing chapters may close the previous HTTP range.
                pass

    def manga_reader():
        painted(version + "-manga-first", colors[0], 100000)
        shell("input", "tap", 206, 446)
        for key in ("change_origin", "refresh", "chapter_list", "previous_chapter", "next_chapter"):
            locate("^" + labels[key] + "$")
        capture("menu")
        if manga_progress:
            scrub()
            painted("dav-manga-middle", colors[1], 100000)
            manga_progress()
            painted("dav-manga-resumed", colors[1], 100000)
            return
        locate("^更多选项$", tap=True)
        locate("预下载10页")
        locate(labels["disable_manga_scale"])
        capture("options")
        menu = (OUT / "last.xml").read_text()
        assert labels["bookmark_add"] not in menu and "查看原图" not in menu
        locate(labels["manga_footer_config"], tap=True, scroll=True)
        locate(labels["manga_radio_center"])
        capture("footer")
        title, = [node for node in ElementTree.parse(OUT / "last.xml").iter("node")
                  if labels["manga_footer_config"] in (node.get("text"), node.get("content-desc"))]
        left, top, _, _ = map(int, re.findall(r"\d+", title.get("bounds")))
        assert left == 32 and abs(top - 256) <= 2, title.attrib
        back()

        def option(key):
            locate("^更多选项$", tap=True)
            locate("^" + labels[key] + "$", tap=True, scroll=True)

        option("manga_epaper")
        option("manga_epaper_stting")
        locate("^150$")
        locate("^" + labels["plus"] + "$", tap=True)
        locate("^151$")
        capture("threshold")
        back()
        option("manga_epaper_stting")
        locate("^151$")
        locate("^" + labels["reduce"] + "$", tap=True)
        locate("^150$")
        back()
        option("manga_epaper")
        option("manga_color_filter")
        locate("^" + labels["brightness"] + "$")
        for channel in "RGBA":
            locate("^" + channel + "$")
        capture("filter")
        back()
        painted(version + "-manga-filter-dismissed", colors[0], 350000)
        shell("input", "tap", 206, 446)
        locate(labels["chapter_list"])
        scrub()
        painted(version + "-manga-middle", colors[1], 100000)
        locate("^目录$", tap=True)
        locate("第一回 海上")
        locate("第二回 港湾")
        capture("toc")
        check_directory()
        locate("第二回 港湾", tap=True)
        painted(version + "-manga-second", colors[3], 100000)
        locate("^" + labels["previous_chapter"] + "$")
        shell("input", "tap", 206, 446)
        painted(version + "-manga-second-fullscreen", colors[3], 350000)
        assert {"/1.png", "/2.png", "/4.png"} <= set(played), played
        assert sorted(chapters) == ["/chapter/1", "/chapter/2"], chapters
        if version == "flutter" and APP.endswith(".debug"):
            files = shell("run-as", APP, "find", "databases/manga-cache", "-type", "f").splitlines()
            assert len([f for f in files if f.endswith(".img")]) == 4, files
            assert sorted(played) == sorted(panels), played
        back()
        time.sleep(2)
        original = version == "original"
        if original:
            switch_adb_user("0")
        try:
            db = sqlite3.connect(copy_device_database(original=original))
            try:
                row, = db.execute("SELECT durChapterIndex,durChapterPos FROM books WHERE name='夜航526'")
                assert row == (1, 0), row
            finally:
                db.close()
        finally:
            if original:
                switch_adb_user("2000")
        print(version, "verified manga images, middle page, second chapter and position", played, flush=True)

    def wait_for_state(state, chapter, track=None):
        # A cached replay need not issue another HTTP range request.
        for _ in range(40):
            sessions = shell("dumpsys", "media_session")
            if ((track is None or played and played[-1] == track)
                    and has_media_session(sessions, package, state, chapter)):
                return
            time.sleep(.5)
        raise AssertionError((package, state, chapter, played, sessions[:3500]))

    def pause(track, chapter, *, replay=False):
        # A moving progress slider prevents UIAutomator from becoming idle.
        wait_for_state("PLAYING|3", chapter, None if replay else track)
        assert track in played, (track, played)
        time.sleep(1)
        shell("cmd", "media_session", "dispatch", "pause")
        wait_for_state("PAUSED|2", chapter)
        # BaseService also offers a battery exemption on Android 12+. Decline
        # only that specific prompt and verify the paused controls afterwards.
        if version == "original" and locate("^播放$|^阅读需要请求后台权限以保持服务正常运行$")[0] != "播放":
            locate("^取消$", resource="android:id/button2", tap=True)
            locate("^播放$")
        elif version == "flutter":
            locate("^播放$")
        locate("^02:00$")
        locate("^" + re.escape(chapter) + "$")

    def check_menu():
        locate("^更多选项$", tap=True)
        locate("拷贝播放 URL")
        capture("menu")
        expected = ("拷贝播放 URL", "编辑书源", "音频服务唤醒锁", "日志")
        rows = {}
        for node in ElementTree.parse(OUT / "last.xml").iter("node"):
            labels = (node.get("content-desc", "") + "\n" + node.get("text", "")).splitlines()
            # The fixture has no login URL. The player menu ends at Logs.
            assert not {"登录", "添加书签", "停止"}.intersection(labels), labels
            for title in expected:
                if title in labels:
                    assert node.get("enabled") == "true", node.attrib
                    rows[title] = tuple(map(int, re.findall(r"\d+", node.get("bounds"))))
        assert set(rows) == set(expected), rows
        # Both toolbars anchor the popup on the right, just below the title.
        bottom = 0
        for title in expected:
            x, y, right, end = rows[title]
            assert 412 // 3 < x < right <= 412 and bottom <= y < end < 892 // 2, rows
            bottom = end
        back()
        locate("^第一回 海上$")
        wait_for_state("PAUSED|2", "第一回 海上")

    def scrub():
        tree = ElementTree.parse(OUT / "last.xml")
        sliders = [node for node in tree.iter("node") if node.get("class") == "android.widget.SeekBar"]
        assert len(sliders) == 1, [node.attrib for node in sliders]
        # Flutter exposes only the thumb's 48 dp accessibility target, Android
        # the whole bar. Both timer and playback tracks are window-centered.
        left, _, right, _ = map(int, re.findall(r"\d+", tree.find("node").get("bounds")))
        _, top, _, bottom = map(int, re.findall(r"\d+", sliders[0].get("bounds")))
        x, y = (left + right) // 2, (top + bottom) // 2
        shell("input", "swipe", x - 48, y, x, y, 500)
        time.sleep(1)

    def control(original_id, flutter_label):
        if version == "original":
            locate(".*", resource=f"{package}:id/{original_id}", tap=True)
        else:
            locate("^" + flutter_label + "$", tap=True)

    def check_directory():
        # Both chapter rules have resolved. Android uses the same "成功"
        # description for its check and its cloud. Only the check should remain.
        rows = {}
        checks = []
        for node in ElementTree.parse(OUT / "last.xml").iter("node"):
            lines = (node.get("content-desc", "") + "\n" + node.get("text", "")).splitlines()
            assert "未缓存" not in lines, node.attrib
            for label in ("第一回 海上", "第二回 港湾", "成功"):
                if label in lines:
                    _, top, _, bottom = map(int, re.findall(r"\d+", node.get("bounds")))
                    if label == "成功":
                        checks.append((top + bottom) // 2)
                    else:
                        rows[label] = (top, bottom)
        assert len(rows) == 2 and len(checks) == 1, (rows, checks)
        top, bottom = rows["第一回 海上" if manga else "第二回 港湾"]
        assert top <= checks[0] <= bottom, (rows, checks)

    def capture(name):
        path = f"{version}-{'manga' if manga else 'audio'}-{name}"
        screen(path)
        (OUT / (path + ".xml")).write_bytes((OUT / "last.xml").read_bytes())
        return OUT / (path + ".png")

    with ThreadingHTTPServer(("127.0.0.1", 0), Site) as server:
        base = f"http://10.0.2.2:{server.server_port}"
        pages.update({
            "/search?q=526": '<div class="novel"><a href="/book">夜航526</a><b>舟舟</b></div>',
            "/book": '<h1>夜航526</h1><b>舟舟</b><a href="/toc">目录</a>',
            # Resolve each chapter through the source rule. A direct URL may
            # finish before v1.3.1 has saved the newly selected chapter index.
            "/toc": ('<li><a href="/chapter/1">第一回 海上</a></li>'
                     '<li><a href="/chapter/2">第二回 港湾</a></li>'),
            "/chapter/1": f'<audio src="{base}/1.wav"></audio>',
            "/chapter/2": f'<audio src="{base}/2.wav"></audio>',
        })
        source = {
            "bookSourceName": "内网音频526", "bookSourceUrl": base, "bookSourceType": 1, "enabled": True,
            "searchUrl": base + "/search?q={{key}}",
            "ruleSearch": {"bookList": "div.novel", "name": "a@text", "author": "b@text", "bookUrl": "a@href"},
            "ruleBookInfo": {"name": "h1@text", "author": "b@text", "tocUrl": "a@href"},
            "ruleToc": {"chapterList": "li", "chapterName": "a@text", "chapterUrl": "a@href"},
            "ruleContent": {"content": "audio@src"},
        }
        if manga:
            # Android's BookHelp.flowImages reads image tags, not bare URLs.
            for chapter, indices in ((1, (1, 2, 3)), (2, (4,))):
                tags = "".join(f'<img src="{base}/{i}.png">' for i in indices)
                pages[f"/chapter/{chapter}"] = f"<main>{tags}</main>"
            source.update(bookSourceType=2, bookSourceName="内网漫画526", ruleContent={"content": "main@html"})
        else:
            source["header"] = json.dumps(audio_headers)
        link = "funread://source/bookSource?" + urlencode({"src": json.dumps([source], separators=(",", ":"))})
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            shell("wm", "size", "412x892")
            for version, package in (("original", "com.farfarfun.funread"), ("flutter", APP)):
                if manga_progress and version == "original":
                    continue
                played.clear()
                chapters.clear()
                if version == "original":
                    adb("install", "build/baseline.apk", timeout=120)
                    shell("am", "start", "-W", "-n", f"{package}/.ui.welcome.WelcomeActivity")
                    first_run(version)
                else:
                    launch()
                # Both players post media notifications. Avoid opening the permission dialog over the controls.
                shell("pm", "grant", package, "android.permission.POST_NOTIFICATIONS")
                locate("^搜索$")
                shell("am", "start", "-a", "android.intent.action.VIEW", "-p", package, "-d", link)
                locate(source["bookSourceName"])
                locate("^确认$", tap=True)
                locate("^搜索$", tap=True)
                locate("搜索历史")
                shell("input", "tap", *editable_field())
                shell("input", "text", "526")
                locate("^搜索$" if version == "flutter" else "^提交查询$", tap=True)
                locate("夜航526", tap=True)
                locate("目录：第一回", scroll=True)
                locate("^放入书架$", tap=True)
                locate("^删除书籍$")
                locate("^阅读$", tap=True)
                if manga:
                    manga_reader()
                    continue
                locate("^第一回 海上$")
                locate("^播放$")
                capture("idle")
                assert not played, f"Unexpected audio transfer on opening {version}: {played}"
                locate("^播放$", tap=True)
                pause("/1.wav", "第一回 海上")
                capture("paused")
                check_menu()
                control("iv_fast_forward", "加速")
                locate(r"^1\.1X$")
                capture("speed")
                control("iv_fast_rewind", "减速")
                locate(r"^1\.0X$")
                locate("^定时$", tap=True)
                locate(r"^0\s*分钟$")
                scrub()
                minutes = int(locate(r"^(\d+)\s*分钟$")[1])
                assert 88 <= minutes <= 92, minutes
                capture("timer")
                back()
                locate(rf"{minutes}m")
                icons = []
                for mode in ("order", "one", "random", "repeat", "order-again"):
                    locate("^播放模式$")
                    node = next(n for n in ElementTree.parse(OUT / "last.xml").iter("node")
                                if "播放模式" in n.get("content-desc", ""))
                    bounds = tuple(map(int, re.findall(r"\d+", node.get("bounds"))))
                    with Image.open(capture(mode)) as frame:
                        icons.append(frame.crop(bounds).tobytes())
                    if mode != "order-again":
                        locate("^播放模式$", tap=True)
                assert len(set(icons)) == 4 and icons[0] == icons[-1], "Playback order did not cycle"
                locate("^02:00$")
                scrub()
                seek = locate(r"^(00:5[7-9]|01:0[0-3])$")[1]
                capture("seek")
                control("iv_skip_next", "下一章")
                pause("/2.wav", "第二回 港湾")
                capture("second")
                locate("^目录$", tap=True)
                locate("第一回 海上")
                locate("第二回 港湾")
                capture("chapters")
                check_directory()
                locate("第一回 海上", tap=True)
                pause("/1.wav", "第一回 海上", replay=True)
                capture("first-again")
                assert played == ["/1.wav", "/2.wav"], played
                locate("^播放$", hold=True)
                locate("^第一回 海上$")
                # A manual service stop retains the timer and speed badges.
                locate(rf"^{minutes}m$")
                locate(r"^1\.0X$")
                locate("^02:00$")
                capture("stopped")
                shell("am", "force-stop", package)
                print(version, "verified audio playback, timer", minutes, "seek", seek, "tracks", played, flush=True)
        finally:
            server.shutdown()
            shell("wm", "size", "reset")


def navigation(version):
    locate("^" + labels["my"] + r"(?:\n|$)")
    screen(version + "-home")
    raw = (OUT / "last.xml").read_bytes()
    (OUT / f"{version}-home.xml").write_bytes(raw)
    tabs = {}
    for node in ElementTree.fromstring(raw).iter("node"):
        label = (node.get("content-desc") or node.get("text") or "").split("\n")[0]
        if label in [labels[k] for k in ("bookshelf", "discovery", "rss", "my")]:
            bounds = list(map(int, re.findall(r"\d+", node.get("bounds"))))
            if label not in tabs or bounds[1] > tabs[label]["bounds"][1]:
                tabs[label] = dict(bounds=bounds, selected=node.get("selected"), checked=node.get("checked"))
    (OUT / f"{version}-tabs.json").write_text(json.dumps(tabs, indent=2))
    order = sorted(tabs, key=lambda label: tabs[label]["bounds"][0])
    assert order == [labels[k] for k in ("bookshelf", "discovery", "rss", "my")], tabs
    if "--source-center" in sys.argv or "--profile-compare" in sys.argv:
        locate(labels["more_options"], tap=True)
        locate(labels["update_toc"])
        screen(version + "-shelf-menu")
        locate(labels["bookshelf_layout"], tap=True, scroll=True)
        locate(labels["group_style"])
        locate(labels["show_wait_up_count"])
        screen(version + "-shelf-layout")
        back()
        locate("^搜索$", tap=True)
        locate(r"^搜索历史(?:\n|$)")
        screen(version + "-search")
        locate(labels["more_options"], tap=True)
        locate("精准搜索")
        locate("多分组/书源")
        locate("全部书源")
        screen(version + "-search-menu")
        back()
        # The first Back can hide just the IME, leaving the popup in front.
        if locate(r"^精准搜索|^搜索历史").group() == "精准搜索":
            back()
        locate(r"^搜索历史(?:\n|$)")
        # Use toolbar Up in both apps. System Back can be consumed by the keyboard alone.
        up = "^转到上一层级$" if version == "original" else "^返回$"
        home = "^" + re.escape(labels["my"]) + r"(?:\n|$)"
        locate(up, tap=True)
        if locate(home + r"|^搜索历史(?:\n|$)").group().startswith("搜索历史"):
            editable_field(focused=False)
            screen(version + "-search-unfocused")
            locate(up, tap=True)
        locate(home)


def import_dialogs(name):
    locate("^" + labels["import_on_line"] + "$", tap=True)
    locate("^" + labels["dialog_confirm"] + "$")
    locate("^" + labels["cancel"] + "$")
    screen(name + "-network")
    locate("^" + labels["cancel"] + "$", tap=True)
    locate("^" + labels["more_options"] + "$", tap=True)
    locate("^" + labels["import_local"] + "$", tap=True)
    locate("^" + labels["select_file"] + "$")
    picker = (OUT / "last.xml").read_text()
    assert picker.index(labels["sys_file_picker"]) < picker.index(labels["app_file_picker"])
    screen(name + "-local")
    back()


def restore_ignore_choices(version):
    titles = [labels[key] for key in ("read_config", "theme_mode", "theme_config", "cover_config",
                                      "bookshelf_layout", "show_rss", "thread_count", "local_book")]
    entry = "^" + re.escape(labels["restore_ignore"]) + r"(?:\n|$)"

    def verify(selected):
        locate("^" + re.escape(titles[-1]) + "$")
        rows = [((n.get("text") or n.get("content-desc")).strip(), n.get("checked"))
                for n in ElementTree.parse(OUT / "last.xml").iter("node") if n.get("checkable") == "true"]
        assert rows == [(title, "true" if title in selected else "false") for title in titles], rows

    locate(entry, tap=True, scroll=True)
    verify([])
    locate("^" + re.escape(titles[0]) + "$", tap=True)
    locate("^" + re.escape(titles[-1]) + "$", tap=True)
    back()
    locate(entry, tap=True, scroll=True)
    verify([titles[0], titles[-1]])
    screen(version + "-backup-ignore")
    (OUT / f"{version}-backup-ignore.xml").write_bytes((OUT / "last.xml").read_bytes())
    locate("^" + re.escape(titles[0]) + "$", tap=True)
    locate("^" + re.escape(titles[-1]) + "$", tap=True)
    verify([])
    back()
    locate(entry)


def copy_fixture_url(port, path):
    # Gboard can turn URL punctuation into full-width characters in both editions.
    assert APP.endswith(".debug") and 0 < port <= 65535 and path in ("/527", "/rules")
    adb("install", "build/test-voice.apk", timeout=90)
    result = shell("am", "start", "-n", "org.funread.testvoice/.ReplayClipboard",
                   "--ei", "port", port, "--es", "path", path)
    assert "Error" not in result, result


def hide_keyboard():
    if "mInputShown=true" in shell("dumpsys", "input_method"):
        back()


def cut_source_url(url):
    fields = [tuple(map(int, re.findall(r"\d+", node.get("bounds"))))
              for node in ElementTree.parse(OUT / "last.xml").iter("node")
              if node.get("class") == "android.widget.EditText" and node.get("enabled") == "true"]
    x, y, right, bottom = min(fields, key=lambda box: box[1])
    assert right > x and bottom > y, fields
    shell("input", "tap", (x + right) // 2, (y + bottom) // 2)
    time.sleep(.6)
    # Use real selection actions. A key combination can be consumed by
    # the IME, leaving the field unchanged and the clipboard empty.
    def hold_field():
        px, py = x + (right - x) // 5, y + (bottom - y) * 2 // 3
        shell("input", "swipe", px, py, px, py, 1000)
        time.sleep(.5)

    def paste():
        hold_field()
        locate(r"^(?:粘贴|貼上|Paste)$", tap=True)
        locate(re.escape(url), focused=True)

    paste()
    hold_field()
    select = r"^(?:全选|选择全部|Select all)$"
    cut = r"^(?:剪切|剪下|Cut)$"
    locate(select + "|" + cut)
    screen("flutter-source-editor-select")
    # Android can select a complete web address on long press.
    if re.search(select, "\n".join(
            n.get(attr, "") for n in ElementTree.parse(OUT / "last.xml").iter("node")
            for attr in ("text", "content-desc")), re.I | re.M):
        locate(select, tap=True)
    locate(cut, tap=True)
    # Cutting and pasting back must reproduce the full URL from an empty field.
    locate(".*", focused=True)
    remaining = [n.get("text", "").strip() for n in ElementTree.parse(OUT / "last.xml").iter("node")
                 if n.get("class") == "android.widget.EditText" and n.get("focused") == "true"]
    assert len(remaining) == 1 and remaining[0] in ("", labels["source_url"]), remaining
    paste()
    screen("flutter-source-editor-clipboard")


def legacy_editor(version):
    # Only the old editor's paste/scan route converts flat book-source rules.
    with ZipFile(FIXTURES / "backup.zip") as archive:
        data = archive.read("bookSource.json")
    source, = json.loads(data)
    hits = []

    class Legacy(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path != "/527":
                self.send_error(404)
                return
            hits.append(self.path)
            self.send_response(200)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

    with ThreadingHTTPServer(("127.0.0.1", 0), Legacy) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            url = f"http://10.0.2.2:{server.server_port}/527"
            copy_fixture_url(server.server_port, "/527")
            locate("^" + labels["action_save"] + "$")
            if version == "flutter":
                cut_source_url(url)
            hide_keyboard()
            assert not hits, hits
            locate("^" + labels["more_options"] + "$", tap=True)
            locate("^" + labels["paste_source"] + "$", tap=True)
            if version == "flutter":
                locate("请确认来源可信")
                assert not hits, hits
                locate("^" + labels["ok"] + "$", tap=True)
            locate(source["bookSourceName"])
            assert hits == ["/527"], hits
            hide_keyboard()
            locate(source["bookSourceName"])
            screen(version + "-source-editor-legacy")
            locate("^" + labels["source_tab_search"] + r"(?:\n|$)", tap=True)
            for value in ("/q?k={{key}}&p={{page}}", "li||article", "a@text##旧##新"):
                locate(re.escape(value))
            screen(version + "-source-editor-legacy-search")
            locate("^" + labels["source_tab_content"] + r"(?:\n|$)", tap=True)
            locate(r"(?<!\$)p@text")
            screen(version + "-source-editor-legacy-content")
            print("Verified conversion of old book-source rules", version, flush=True)
        finally:
            server.shutdown()


def profile_screens(version):
    for key in ("book_source_manage", "txt_toc_rule", "replace_purify", "dict_rule",
                "backup_restore", "theme_setting", "other_setting", "all_bookmark",
                "read_record", "file_manage", "about"):
        print("Capturing", version, labels[key], flush=True)
        if version == "flutter" and key == "backup_restore":
            open_backup(first=True)
        else:
            locate(re.escape(labels[key]) if key == "all_bookmark" else "^" + re.escape(labels[key]), tap=True, scroll=True)
        if key in ("book_source_manage", "backup_restore"):
            locate("^" + labels["help"] + "$")
            locate("书源管理界面帮助" if key == "book_source_manage" else "WebDav备份教程")
            screen(version + "-" + key + "-help")
            back()
        if key == "txt_toc_rule":
            locate(r"目录\(去空白\)")
            locate("0/26")
        elif key == "dict_rule":
            locate("海词中文")
        elif key == "book_source_manage" and version == "flutter":
            locate(r"全选（0/0）")
        elif key == "about":
            locate("项目信息")
            locate("项目主页")
            locate("发布页面")
        elif key == "backup_restore":
            locate("WebDav 服务器地址")
            locate("子文件夹")
            locate("设备名称")
            locate("^" + labels["help"] + "$", tap=True)
            locate("WebDav备份教程")
            back()
            locate("WebDav 服务器地址")
        elif key == "other_setting":
            locate("^" + labels["pt_auto_refresh"])
            locate("^" + labels["show_discovery"])
            locate("^" + labels["default_home_page"])
        elif key == "theme_setting":
            locate("^" + labels["welcome_style"])
        else:
            time.sleep(1)
        screen(version + "-" + key)
        if key in ("backup_restore", "theme_setting", "other_setting"):
            (OUT / f"{version}-{key}.xml").write_bytes((OUT / "last.xml").read_bytes())
        if key == "backup_restore":
            restore_ignore_choices(version)
        if key == "book_source_manage":
            for button, expected in (("sort", "sort_by_respondTime"), ("group", "need_login"),
                                     ("more_options", "import_by_qr_code")):
                locate("^" + labels[button] + "$", tap=True)
                locate(labels[expected])
                if button == "sort":
                    locate(labels["sort_manual"])
                    locate(labels["sort_desc"])
                if button == "more_options":
                    locate(labels["import_on_line"])
                screen(version + "-source-" + button)
                if button == "more_options":
                    import_dialogs(version + "-source")
                else:
                    back()
            locate("^" + labels["more_options"] + "$", tap=True)
            locate("^" + labels["add_book_source"] + "$", tap=True)
            locate("源规则帮助")
            screen(version + "-source-editor-help")
            locate("^" + labels["close"] + "$", tap=True)
            locate("^" + labels["debug_source"] + "$")
            locate("^" + labels["action_save"] + "$")
            screen(version + "-source-editor")
            locate("^" + labels["more_options"] + "$", tap=True)
            locate("^" + labels["copy_source"] + "$")
            locate("^" + labels["paste_source"] + "$")
            screen(version + "-source-editor-menu")
            locate("^" + labels["help"] + "$", tap=True, scroll=True)
            locate("源规则帮助")
            locate("^" + labels["close"] + "$", tap=True)
            if "--profile-compare" in sys.argv:
                legacy_editor(version)
            back()
            if "--profile-compare" in sys.argv:
                locate(labels["exit_no_save"])
                locate("^" + labels["no"] + "$", tap=True)
            locate("^" + labels["sort"] + "$")
        if key == "theme_setting":
            locate("^切换图标", tap=True)
            locate("趣读蓝")
            locate("趣读白")
            screen(version + "-launcher")
            back()
            locate(labels["theme_mode"])
            for child, expected in (("welcome_style", "custom_welcome"), ("cover_config", "use_default_cover")):
                locate(labels[child], tap=True, scroll=True)
                locate(labels[expected])
                screen(version + "-" + child)
                if child == "cover_config":
                    locate("^" + labels["cover_rule"] + r"(?:\n|$)", tap=True, scroll=True)
                    locate("^" + labels["enable"] + "$")
                    # UIAutomator omits the floating labels of empty Flutter inputs.
                    fields = [n for n in ElementTree.parse(OUT / "last.xml").iter("node")
                              if n.get("class") == "android.widget.EditText" and n.get("enabled") == "true"]
                    assert len(fields) == 2, [n.attrib for n in fields]
                    if version == "original":
                        assert [n.get("resource-id").split("/")[-1] for n in fields] == [
                            "edit_search_url", "edit_cover_url_rule"]
                    for field in fields:
                        x, y, right, bottom = map(int, re.findall(r"\d+", field.get("bounds")))
                        assert right > x and bottom > y, field.attrib
                    screen(version + "-cover-rule")
                    locate("^" + labels["cancel"] + "$", tap=True)
                    locate(labels["use_default_cover"])
                back()
                locate(labels["theme_mode"])
        if key == "replace_purify":
            locate("^" + labels["menu_action_group"] + "$", tap=True)
            locate(labels["group_manage"])
            locate(labels["no_group"])
            screen(version + "-replace-group")
            back()
        if key in ("txt_toc_rule", "dict_rule", "replace_purify"):
            locate("^" + labels["more_options"] + "$", tap=True)
            locate(labels["import_by_qr_code"])
            locate("^" + labels["help"] + "$")
            screen(version + "-" + key + "-menu")
            import_dialogs(version + "-" + key)
            locate("^" + labels["more_options"] + "$", tap=True)
            locate("^" + labels["help"] + "$", tap=True)
            locate("^" + labels["close"] + "$")
            time.sleep(.5)
            screen(version + "-" + key + "-help")
            back()
        if key in ("txt_toc_rule", "dict_rule") and version == "flutter":
            locate(labels["more_options"], tap=True)
            locate(labels["import_default_rule"], tap=True)
            locate("全选（0/26）" if key == "txt_toc_rule" else "全选（0/3）")
            screen("preview-" + key)
            back()
        back()
        locate("^" + labels["bookshelf"] + "$")


def first_run(version, *, password=False):
    locate(labels["privacy_policy"], timeout=60)
    screen(version + "-privacy")
    locate("^" + labels["agree"] + "$", tap=True)
    locate("^" + labels["help"] + "$")
    screen(version + "-help")
    back()
    locate(labels["set_local_password"])
    screen(version + "-local-password")
    if password:
        set_backup_password()
    else:
        locate("^" + labels["cancel"] + "$", tap=True)


def original(*, password=False):
    package = "com.farfarfun.funread"
    adb("install", "build/baseline.apk", timeout=120)
    shell("am", "start", "-W", "-n", f"{package}/.ui.welcome.WelcomeActivity")
    first_run("original", password=password)
    navigation("original")
    locate("^" + labels["discovery"] + "$", tap=True)
    time.sleep(1)
    screen("original-discovery")
    locate("^" + labels["rss"] + "$", tap=True)
    locate(labels["rule_subscription"])
    screen("original-rss")
    locate("^" + labels["my"] + "$", tap=True)
    locate(labels["book_source_manage"])
    screen("original-my")
    if "--source-center" in sys.argv or "--profile-compare" in sys.argv:
        profile_screens("original")
    locate("^" + labels["bookshelf"] + "$", tap=True)
    return package


def export_android_copy(name, *, protected=False):
    locate("^本地导出原版 ZIP$", tap=True, scroll=True)
    if protected:
        locate("包含已保存的 WebDAV 账号和远程书库", tap=True, scroll=True)
        locate("包含自定义封面规则", tap=True, scroll=True)
    locate("^确定$", tap=True)
    # Read the real export while Android's share sheet holds it open.
    for _ in range(30):
        files = shell("run-as", APP, "find", "databases/backups", "-name", "FunRead.zip").splitlines()
        if files and any("mCurrentFocus=" in line and "ChooserActivity" in line
                         for line in shell("dumpsys", "window", "displays").splitlines()):
            break
        time.sleep(1)
    else:
        raise AssertionError("Android chooser never received the backup")
    source, = files
    exported = FIXTURES / name
    exported.write_bytes(adb("exec-out", "run-as", APP, "cat", source))
    with ZipFile(exported) as archive:
        assert any(row["groupName"] == FLUTTER_GROUP for row in json.loads(archive.read("bookGroup.json")))
        restored, = [row for row in json.loads(archive.read("bookSource.json"))
                     if row["bookSourceUrl"] == "https://legacy.example.invalid"]
        assert restored["enabled"] is False and "ruleSearchUrl" not in restored
        assert restored["searchUrl"] == "/q?k={{key}}&p={{page}}"
        assert restored["ruleSearch"] == {"bookList": "li||article", "name": "a@text##旧##新"}
        assert restored["ruleContent"]["content"] == "p@text"
        if protected:
            assert archive.read("servers.json").startswith(b"v2:")
            assert json.loads(archive.read("coverRule.json")) == {
                "enable": False, "searchUrl": "https://example.invalid/cover?q={{key}}", "coverRule": "img@data-src",
            }
            for member in archive.namelist():
                contents = archive.read(member)
                assert b"ciSecret" not in contents and b"84260431" not in contents
        else:
            assert "servers.json" not in archive.namelist()
            assert "coverRule.json" not in archive.namelist()
        assert b"web_dav_password" not in archive.read("config.xml")
    back()
    time.sleep(1)
    if any("mCurrentFocus=" in line and "ChooserActivity" in line
           for line in shell("dumpsys", "window", "displays").splitlines()):
        back()
    locate("^本地导出原版 ZIP$", scroll=True)


def restore_android_copy(package, name, *, first=False):
    exported = FIXTURES / name
    path = "/sdcard/Download/" + name
    adb("push", exported, path)
    shell("am", "broadcast", "-a", "android.intent.action.MEDIA_SCANNER_SCAN_FILE", "-d", "file://" + path)
    locate("^" + labels["my"] + "$", tap=True)
    locate(labels["backup_restore"], tap=True, scroll=True)
    if first:
        locate("^" + labels["help"] + "$")
        back()
    locate("^" + labels["restore"] + "$", hold=True, scroll=True)
    locate(labels["sys_file_picker"], tap=True)
    pick_document(name, labels["backup_restore"])
    time.sleep(3)
    shell("am", "force-stop", package)
    shell("am", "start", "-W", "-n", f"{package}/.ui.welcome.WelcomeActivity")
    shell("rm", path)


def reverse_restore():
    assert APP == "com.farfarfun.funread.flutter.debug"
    shell("am", "force-stop", APP)
    launch()
    tab("my")
    open_backup()
    export_android_copy("reverse.zip")
    package = original(password=True)
    restore_android_copy(package, "reverse.zip", first=True)
    locate(labels["more_options"], tap=True)
    locate(labels["group_manage"], tap=True, scroll=True)
    locate(FLUTTER_GROUP, scroll=True)
    screen("original-restored-flutter-group")
    back()
    restore_android_copy(package, "reverse-protected.zip")
    locate("^" + labels["my"] + "$", tap=True)
    locate(labels["theme_setting"], tap=True, scroll=True)
    locate(labels["cover_config"], tap=True, scroll=True)
    locate("^" + labels["cover_rule"] + "$", tap=True)
    locate("example.invalid/cover")
    locate("img@data-src")
    screen("original-restored-cover-rule")
    locate("^" + labels["cancel"] + "$", tap=True)
    back()
    back()
    locate("^" + labels["bookshelf"] + "$", tap=True)
    print("Verified v1.3.1 restored the opt-in disabled cover rule without requesting a book", flush=True)
    locate(labels["more_options"], tap=True)
    locate("^" + labels["add_remote_book"] + "$", tap=True, scroll=True)
    remote_book_folder("original")
    locate("^" + labels["help"] + "$")
    back()
    locate(labels["more_options"], tap=True)
    locate("^" + labels["server_config"] + "$", tap=True)
    locate("CIWebDAV")
    assert "ciSecret" not in (OUT / "last.xml").read_text()
    screen("original-restored-server")
    print("Verified v1.3.1 restored an opt-in encrypted WebDAV server without connecting", flush=True)
    switch_adb_user("0")
    try:
        db = sqlite3.connect(copy_device_database(original=True))
        try:
            row, = db.execute("SELECT enabled,searchUrl,ruleSearch,ruleContent FROM book_sources "
                              "WHERE bookSourceUrl='https://legacy.example.invalid'").fetchall()
            assert row[:2] == (0, "/q?k={{key}}&p={{page}}")
            search = json.loads(row[2])
            assert search["bookList"] == "li||article" and search["name"] == "a@text##旧##新"
            assert json.loads(row[3])["content"] == "p@text"
            print("Verified converted legacy source in v1.3.1 after reverse restore", flush=True)
        finally:
            db.close()
    finally:
        switch_adb_user("2000")


def coexist():
    package = original()
    locate(labels["more_options"], tap=True)
    locate(labels["group_manage"], tap=True, scroll=True)
    locate(labels["add_group"], tap=True)
    locate(labels["group_name"], tap=True)
    shell("input", "text", ORIGINAL_GROUP)
    locate("^(确定|确认)$", tap=True)
    locate(ORIGINAL_GROUP, scroll=True)
    shell("am", "force-stop", package)
    adb("install", APK, timeout=120)
    launch(fresh=True)
    first_run("flutter")
    navigation("flutter")
    shell("am", "force-stop", APP)
    installed = shell("pm", "list", "packages", "-U", package)
    print(installed, flush=True)
    uids = dict(re.findall(r"package:(\S+) uid:(\d+)", installed))
    assert uids[package] != uids[APP], installed
    shell("am", "start", "-W", "-n", f"{package}/.ui.welcome.WelcomeActivity")
    locate(labels["more_options"], tap=True)
    locate(labels["group_manage"], tap=True, scroll=True)
    locate(ORIGINAL_GROUP, scroll=True)
    screen("original-after-flutter-install")
    shell("am", "force-stop", package)


def editable_field(*, focused=None):
    # UIAutomator omits Flutter's empty input hint. Inspect the actual editable control.
    field, = [node for node in ElementTree.parse(OUT / "last.xml").iter("node")
              if (node.get("class") == "android.widget.EditText" or node.get("resource-id", "").endswith(":id/search_src_text"))
              and node.get("enabled") == "true"]
    if focused is not None:
        assert field.get("focused") == str(focused).lower(), field.attrib
    x, y, right, bottom = map(int, re.findall(r"\d+", field.get("bounds")))
    assert right > x and bottom > y
    return (x + right) // 2, (y + bottom) // 2


def discovery():
    tab("discovery")
    locate(labels["explore_empty"])
    editable_field()
    screen("flutter-discovery")


def subscriptions():
    tab("rss")
    locate(labels["rule_subscription"])
    locate("FunRead 源中心")
    locate("订阅源管理")
    screen("flutter-rss")


def private_http_subscription():
    from PIL import Image

    # Seven seconds of synthetic VP8, three red followed by four green.
    clip = Path(__file__).with_name("rss-video.webm").read_bytes()
    pages = {
        "/feed": ('<li><a href="/book">内网书单</a><section><p>本地订阅正文</p>'
                  '<video><source src="clip.webm"></video><iframe src="/player"></iframe></section></li>'),
        "/player": '<script>document.title="脚本播放器就绪"</script>',
        "/videos": '{"items":[{"title":"测试短片","link":"/watch","intro":"红绿切换示例"}]}',
        "/watch": '<video src="clip.webm"></video>',
    }

    media_requests = []

    class Feed(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.headers.get("Cookie") or self.headers.get("Authorization"):
                self.send_error(400)
                return
            if self.path == "/clip.webm":
                media_requests.append(self.path)
                data, mime = clip, "video/webm"
            elif self.path in pages:
                data, mime = pages[self.path].encode(), "text/html; charset=utf-8"
            else:
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Content-Type", mime)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

    def frame(channel, name):
        deadline = time.monotonic() + 15
        while time.monotonic() < deadline:
            raw = adb("exec-out", "screencap", "-p")
            with Image.open(BytesIO(raw)) as image:
                pixel = image.convert("RGB").getpixel((image.width // 3, image.height // 4))
            if pixel[channel] > 160 and pixel[1 - channel] < 90 and pixel[2] < 90:
                (OUT / name).write_bytes(raw)
                return
            time.sleep(.2)
        raise AssertionError(f"Missing video frame {name}, last pixel {pixel}")

    # The Android emulator routes 10.0.2.2 to the runner's loopback interface.
    with ThreadingHTTPServer(("127.0.0.1", 0), Feed) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            source = {"sourceUrl": f"http://10.0.2.2:{server.server_port}/feed", "sourceName": "内网订阅",
                      "enabled": True, "ruleArticles": "li", "ruleTitle": "a@text", "ruleLink": "a@href",
                      "ruleDescription": "section@html"}
            link = "funread://source/rssSource?" + urlencode({"src": json.dumps([source])})
            shell("am", "start", "-a", "android.intent.action.VIEW", "-p", APP, "-d", link)
            locate("导入订阅源")
            locate("内网订阅")
            locate("^确认$", tap=True)
            locate(labels["bookshelf"])
            tab("rss")
            locate("内网订阅", tap=True, scroll=True)
            locate("内网书单")
            screen("private-http-feed")
            locate("内网书单", tap=True)
            locate("本地订阅正文")
            locate("播放视频", tap=True)
            frame(0, "rss-video-red.png")
            frame(1, "rss-video-green.png")
            locate("内网书单")
            locate("已缓存")
            locate("^全屏$", tap=True)
            locate("退出全屏")
            back()
            locate("本地订阅正文")
            back()
            locate("打开嵌入页面", tap=True)
            locate("脚本播放器就绪")
            screen("rss-script-player")
            back()
            print("Verified RSS video playback, script player and return to article", flush=True)
            locate("本地订阅正文")
            locate("^" + labels["out_favorites"] + "$", tap=True)
            locate("默认分组")
            locate("^" + labels["ok"] + "$", tap=True)
            locate(labels["in_favorites"])
            locate(labels["more_options"], tap=True)
            locate(labels["open_in_browser"])
            back()
            screen("private-http-article")
            back()
            locate(labels["more_options"], tap=True)
            locate(labels["read_record"], tap=True)
            locate("内网书单", tap=True)
            locate("本地订阅正文")
            locate(labels["in_favorites"], tap=True)
            locate("^删除$", tap=True)
            locate("^" + labels["out_favorites"] + "$")
            shell("am", "force-stop", APP)
            launch()
            locate(labels["bookshelf"])
            print("Verified private HTTP subscription on 10.0.2.2", flush=True)
            video = {"sourceUrl": f"http://10.0.2.2:{server.server_port}/videos", "sourceName": "短片精选",
                     "enabled": True, "enableJs": False, "ruleArticles": "$.items", "ruleTitle": "$.title",
                     "ruleDescription": "$.intro", "ruleLink": "$.link", "ruleContent": "@video:video@src"}
            link = "funread://source/rssSource?" + urlencode({"src": json.dumps([video])})
            shell("am", "start", "-a", "android.intent.action.VIEW", "-p", APP, "-d", link)
            locate("导入订阅源")
            locate("短片精选")
            locate("^确认$", tap=True)
            locate(labels["bookshelf"])
            tab("rss")
            locate("短片精选", tap=True, scroll=True)
            locate("测试短片", tap=True)
            frame(0, "video-detail.png")
            locate("红绿切换示例")
            locate("已缓存")
            before = len(media_requests)
            back()
            locate("测试短片", tap=True)
            frame(1, "video-replay.png")
            assert len(media_requests) == before, "Replaying a completed video requested it again"
            locate("删除视频缓存", tap=True)
            locate("自动缓存")
            print("Verified native video source, detail extraction, cached replay and removal", flush=True)
            shell("am", "force-stop", APP)
            launch()
            locate(labels["bookshelf"])
        finally:
            server.shutdown()


def live_book_search():
    # Only one book source is enabled. The preceding HTTP fixture is an RSS subscription.
    url = "https://farfarfun-read.github.io/funread-cache/dist/book/verified/part-001.json"
    with urlopen(url, timeout=30) as response:
        sources = json.load(response)
    source, = [s for s in sources if s["bookSourceUrl"] == "https://wap.faloo.com"]
    assert source["enabled"] and "gb18030" in source["searchUrl"].lower()
    shared_document(True, source)
    keyword = "青春"
    shell("am", "start", "-a", "android.intent.action.SEND", "-p", APP, "-t", "text/plain",
          "--es", "android.intent.extra.TEXT", keyword)
    locate("使用已启用的书源搜索「青春」")
    locate("^确定$", tap=True)
    locate(source["bookSourceName"], timeout=45)
    screen("live-search-results")
    # The keyword in the search box alone is not a result.
    nodes = list(ElementTree.parse(OUT / "last.xml").iter("node"))
    assert any(keyword in n.get("content-desc", "") or keyword in n.get("text", "")
               for n in nodes if n.get("class") != "android.widget.EditText")
    locate(source["bookSourceName"], tap=True)
    locate("^书籍信息$", timeout=45)
    locate("^放入书架$")
    locate("^阅读$")
    locate("作者：")
    locate("来源：飞卢小说")
    locate("最新：")
    screen("live-search-details")
    locate(r"目录：(?!加载)[^\n]+", scroll=True, timeout=45)
    shell("input", "swipe", 166, 489, 166, 180, 450)
    time.sleep(1)
    screen("live-search-intro")
    locate(r"(?s)^.{22,}")
    assert "##展开收起" not in (OUT / "last.xml").read_text()
    print("Verified live Chinese book search", source["bookSourceName"], keyword, flush=True)
    shell("am", "force-stop", APP)


def search_after_import():
    # Restrict the query to the fixture even after importing the entire live catalog.
    launch()
    locate("^搜索$")
    name = "搜书回放731592"
    shared_document(True, {
        "bookSourceUrl": "https://farfarfun-read.github.io/funread-cache/",
        "bookSourceName": name, "enabled": True,
        "searchUrl": "/funread-cache/dist/catalogs/book-verified.json?q={{key}}&page={{page}}",
        "ruleSearch": {"bookList": "$.items[*]", "name": "$.title", "bookUrl": "$.page_url",
                       "intro": "$.summary", "author": "$.updated_at"},
        "ruleBookInfo": {"intro": "h1@text"},
        "ruleToc": {"chapterList": "article.item", "chapterName": ".item-title@text"},
        "ruleContent": {"content": ".item-sub@text"},
    })
    locate("^搜索$", tap=True)
    locate(r"^搜索历史(?:\n|$)")
    locate(labels["more_options"], tap=True)
    locate("多分组/书源", tap=True)
    locate("^书源$", tap=True)
    locate("^筛选$", tap=True)
    time.sleep(1)
    shell("input", "text", "731592")
    locate(name, tap=True)
    screen("search-scope")
    locate("^确认$", tap=True)
    locate(r"^搜索历史(?:\n|$)")
    shell("input", "tap", *editable_field())
    shell("input", "text", "1")
    locate("^搜索$", tap=True)
    locate("精选实测书源.*第 1 批", timeout=45)
    locate(name)
    screen("search-results")
    locate("精选实测书源.*第 1 批", tap=True)
    locate("^书籍信息$", timeout=45)
    locate("^放入书架$")
    locate("^阅读$")
    locate("来源：搜书回放731592")
    locate("目录：精选实测书源", scroll=True)
    locate("^精选实测书源$", scroll=True)
    screen("search-details")
    print("Verified imported source search and book details", flush=True)
    shell("am", "force-stop", APP)


def source_center():
    assert APP.endswith(".debug")
    navigation("flutter")
    tab("my")
    locate(labels["book_source_manage"])
    screen("flutter-my")
    profile_screens("flutter")
    discovery()
    subscriptions()
    locate("FunRead 源中心", tap=True)
    locate("精选书源")
    locate("汇总导入页", tap=True, timeout=60)
    locate("^FunRead 导入$", scroll=True, timeout=60)
    screen("center-batch")
    locate("^FunRead 导入$", tap=True)
    locate(r"book/verified/part-\d+\.json")
    locate("^确定$", tap=True)
    locate("导入书源", timeout=60)
    selected, total = locate(r"取消全选（(\d+)/(\d+)）").groups()
    assert int(total) > 0 and selected == total
    screen("center-review")
    locate("^确认$", tap=True)
    # ImportRowsPanel now returns to the WebView only after commit. The SnackBar is transient.
    locate("^FunRead 导入$", timeout=30)

    def persisted_groups():
        path = copy_device_database()
        conn = sqlite3.connect(path)
        try:
            assert conn.execute("PRAGMA quick_check").fetchall() == [("ok",)]
            return {url: {g.strip() for g in re.split("[,;，；]", names or "") if g.strip()}
                    for url, names in conn.execute("SELECT bookSourceUrl,bookSourceGroup FROM book_sources")}
        finally:
            conn.close()

    before = persisted_groups()
    assert len(before) == int(total), (len(before), total)
    print("Persisted book sources", len(before), flush=True)
    launch()
    tab("my")
    locate(labels["book_source_manage"], tap=True)
    locate("已启用|已停用")
    locate(rf"全选（0/{total}）")
    screen("center-managed")
    locate(rf"全选（0/{total}）", tap=True)
    locate(rf"取消全选（{total}/{total}）")
    locate(labels["revert_selection"], tap=True)
    locate(rf"全选（0/{total}）")
    shell("input", "tap", *editable_field())
    shell("input", "text", "noSuchSource314159")
    locate("暂无书源")
    locate(labels["clear"], tap=True)
    locate(rf"全选（0/{total}）")
    marker = "718295463"
    assert not any(marker in groups for groups in before.values())
    for action in ("add_group", "remove_group"):
        if "mInputShown=true" in shell("dumpsys", "input_method"):
            back()
        locate(rf"全选（0/{total}）", tap=True)
        locate(rf"取消全选（{total}/{total}）")
        locate("批量操作", tap=True)
        locate(labels[action], tap=True)
        locate("多个分组用逗号分隔")
        shell("input", "text", marker)
        locate("^确定$", tap=True)
        locate(rf"全选（0/{total}）")
        if action == "add_group":
            locate(marker)
            screen("center-group")
    assert persisted_groups() == before, "Batch grouping changed unrelated source memberships"
    print("Restored all source groups after adding and removing a temporary group", flush=True)
    search_after_import()
    original()
    assert json.loads((OUT / "original-tabs.json").read_text()) == json.loads((OUT / "flutter-tabs.json").read_text())


def compare_import(version, package):
    rows = [{"bookSourceName": name, "bookSourceUrl": f"http://{index}.example.invalid", "enabled": False}
            for index, name in enumerate(("甲书源", "乙书源"))]
    link = "funread://source/bookSource?" + urlencode({"src": json.dumps(rows, separators=(",", ":"))})
    shell("am", "start", "-W", "-a", "android.intent.action.VIEW", "-p", package, "-d", link)
    locate("取消全选（2/2）")
    locate("乙书源")
    screen(version + "-import")
    locate("自定义源分组", tap=True)
    locate("关闭替换分组")
    screen(version + "-import-group")
    back()
    locate("取消全选（2/2）")
    locate("^取消$", tap=True)
    locate(labels["bookshelf"])


def compare_rule_subscriptions(version):
    # The list should still use the saved replacement type after reopening.
    name = "731526"
    empty = re.escape(labels["rule_sub_empty_msg"].splitlines()[0])
    hits = []
    nested = "/rules-final?token=fixture"

    class Rules(BaseHTTPRequestHandler):
        def do_GET(self):
            hits.append(self.path)
            if self.path not in ("/rules", nested) or self.headers.get("Cookie") or self.headers.get("Authorization"):
                self.send_error(400)
                return
            if self.path == "/rules":
                mime = "text/plain"
                body = f"http://10.0.2.2:{self.server.server_port}{nested}#requestWithoutUA".encode()
            else:
                mime = "application/json"
                body = json.dumps([
                    {"id": 731526, "name": "排版回放526", "pattern": "甲", "replacement": "乙"},
                    {"id": 731527, "replaceSummary": "旧排版527", "regex": "丙", "replacement": "丁",
                     "serialNumber": -9, "useTo": "山河", "isRegex": False, "enable": False},
                    {"id": 731528, "replaceSummary": "无效排版528", "regex": "(", "isRegex": True},
                ]).encode()
            self.send_response(200)
            self.send_header("Content-Type", mime + "; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    locate(labels["rule_subscription"], tap=True)
    locate(empty)
    screen(version + "-rule-subscriptions")
    locate("^" + labels["add"] + "$", tap=True)
    locate("^" + labels["book_source"] + "$", tap=True)
    locate("^" + labels["replace_rule"] + "$")
    options = (OUT / "last.xml").read_text()
    assert all(labels[key] in options for key in ("book_source", "rss_source", "replace_rule")), version
    screen(version + "-rule-subscription-types")
    locate("^" + labels["replace_rule"] + "$", tap=True)
    with ThreadingHTTPServer(("127.0.0.1", 0), Rules) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            url = f"http://10.0.2.2:{server.server_port}/rules"
            copy_fixture_url(server.server_port, "/rules")
            for i, value in enumerate((name, url)):
                locate("^" + labels["dialog_confirm"] + "$")
                fields = sorted((tuple(map(int, re.findall(r"\d+", node.get("bounds"))))
                                 for node in ElementTree.parse(OUT / "last.xml").iter("node")
                                 if node.get("class") == "android.widget.EditText" and node.get("enabled") == "true"),
                                key=lambda box: box[1])
                assert len(fields) == 2, fields
                x, y, right, bottom = fields[i]
                shell("input", "tap", (x + right) // 2, (y + bottom) // 2)
                time.sleep(.5)
                if value == url:
                    if version == "original":
                        shell("input", "keyevent", "KEYCODE_PASTE")
                    else:
                        # Opening the keyboard moves Flutter's dialog. Long-press the new bounds.
                        locate(".*", focused=True, hold=True)
                        locate(r"^(?:粘贴|貼上|Paste)$", tap=True)
                    # Android briefly overlays its clipboard notice on the editor.
                    capture_after = time.monotonic() + 3
                else:
                    shell("input", "text", value)
                locate(r"(?:^|\n)" + re.escape(value) + "$", focused=True)
                hide_keyboard()
            time.sleep(max(0, capture_after - time.monotonic()))
            locate(r"(?:^|\n)" + re.escape(url) + "$")
            screen(version + "-rule-subscription-edit")
            locate("^" + labels["dialog_confirm"] + "$", tap=True)
            locate(name)
            back()
            locate(labels["rule_subscription"], tap=True)
            locate(name)
            assert labels["replace_rule"] in (OUT / "last.xml").read_text() and not hits, hits
            screen(version + "-rule-subscription-reopened")
            locate(name, tap=True)
            if version == "flutter":
                locate(re.escape(f"http://10.0.2.2:{server.server_port}") + " 下载订阅配置")
                assert hits == ["/rules"] and "token=fixture" not in (OUT / "last.xml").read_text(), hits
                locate("^确定$", tap=True)
            locate("排版回放526")
            preview = (OUT / "last.xml").read_text()
            assert labels["import_replace_rule"] in preview and hits == ["/rules", nested], hits
            assert "旧排版527" in preview and "无效排版528" not in preview, version
            screen(version + "-rule-subscription-import")
            locate("^" + labels["cancel"] + "$", tap=True)
            locate("^" + labels["more_menu"] + "$", tap=True)
            locate("^" + labels["delete"] + "$", tap=True)
            locate(empty)
            back()
            print("Verified saved subscription type, nested URL, preview, cancel and deletion", version, flush=True)
        finally:
            server.shutdown()


def compare_imports():
    cases = [
        ("bookSource", "import_book_source", "书库", {"bookSourceName": "书库", "bookSourceUrl": "http://book.example.invalid"}),
        ("rssSource", "import_rss_source", "书讯", {"sourceName": "书讯", "sourceUrl": "http://rss.example.invalid/feed.xml"}),
        ("replaceRule", "import_replace_rule", "排版", {"id": 7813429, "name": "排版", "pattern": "文首", "replacement": "开头"}),
        ("textTocRule", "import_txt_toc_rule", "卷名", {"id": 7813430, "name": "卷名", "rule": "^第.+卷$"}),
        ("dictRule", "import_dict_rule", "汉语", {"name": "汉语", "urlRule": "https://dict.example.invalid/?q={{key}}", "showRule": "p@text"}),
        ("httpTTS", "import_tts", "朗读", {"id": 7813431, "name": "朗读", "url": "https://tts.example.invalid/?t={{speakText}}"}),
        ("theme", "import_theme", "蓝色", {"themeName": "蓝色", "primaryColor": "#2438cf",
                                         "accentColor": "#015cff", "backgroundColor": "#f6f7fb"}),
    ]
    for version, package in (("flutter", APP), ("original", "com.farfarfun.funread")):
        if version == "original":
            adb("install", "build/baseline.apk", timeout=120)
            shell("am", "start", "-W", "-n", f"{package}/.ui.welcome.WelcomeActivity")
            first_run(version)
        for path, title, item, data in cases:
            print("Checking import", version, path, flush=True)
            locate("^" + labels["bookshelf"] + "$")
            url = "funread://source/" + path + "?" + urlencode({"src": json.dumps([data], separators=(",", ":"))})
            shell("am", "start", "-W", "-a", "android.intent.action.VIEW", "-p", package, "-d", url)
            locate(labels[title])
            locate(item)
            locate("取消全选（1/1）")
            name = version + "-import-" + path
            screen(name)
            if path in ("bookSource", "rssSource"):
                locate("^" + labels["more_options"] + "$", tap=True)
                locate(labels["keep_group"])
                menu = (OUT / "last.xml").read_text()
                for key in ("select_new_source", "select_update_source"):
                    assert (labels[key] in menu) == (path == "bookSource"), (version, path, key)
                screen(name + "-menu")
                back()
            locate("取消全选（1/1）", tap=True)
            locate("全选（0/1）")
            locate("^取消$", tap=True)
        locate("^" + labels["rss"] + "$", tap=True)
        compare_rule_subscriptions(version)
        shell("am", "force-stop", package)


def upgrade_artwork():
    # Use v1.3.1's file layout in the disposable install. The two package IDs are isolated.
    assert APP == "com.farfarfun.funread.flutter.debug"
    shell("pm", "clear", APP)
    shell("run-as", APP, "mkdir", "-p", "shared_prefs", "files/covers")
    day, night = (Path(f"assets/navigation/launcher_{color}.png").read_bytes() for color in ("blue", "white"))
    public = f"/storage/emulated/0/Android/data/{APP}/files/covers"
    # run-as has no emulated storage mount. Only the launched app can verify its access.
    shell("mkdir", "-p", public)
    day_path = f"{public}/{md5(day, usedforsecurity=False).hexdigest()}.png"
    night_path = f"/data/user/0/{APP}/files/covers/{md5(night, usedforsecurity=False).hexdigest()}.png"
    adb("push", "assets/navigation/launcher_blue.png", day_path)
    assert adb("exec-out", "cat", day_path) == day
    # adb push writes as shell. Android 15 binds the package's own directory
    # into its process, where a legacy file would belong to the application.
    uid = shell("run-as", APP, "id", "-u")
    assert uid.isdecimal() and int(uid) >= 10000
    backing = day_path.replace("/storage/emulated/0/", "/data/media/0/")
    switch_adb_user("0")
    try:
        folder = str(Path(backing).parent)
        print("External fixture before", shell("ls", "-ldnZ", folder, backing), flush=True)
        shell("chown", uid, folder, backing)
        print("External fixture after", shell("ls", "-ldnZ", folder, backing), flush=True)
    finally:
        switch_adb_user("2000")
    write_fixture(night_path, night)
    write_fixture(f"shared_prefs/{APP}_preferences.xml", f"""<map>
        <string name="welcomeImagePath">{day_path}</string>
        <string name="welcomeImagePathDark">{night_path}</string>
        <string name="defaultCover">{night_path}</string>
        <string name="defaultCoverDark">{day_path}</string>
        <boolean name="customWelcome" value="true"/>
        <boolean name="welcomeShowIconDark" value="false"/>
    </map>""".encode())
    launch(fresh=True)
    first_run("upgrade")
    locate(labels["bookshelf"])
    prefs = json.loads(adb("exec-out", "run-as", APP, "cat", "files/preferences.json"))
    expected = dict(dayWelcomeImage=True, nightWelcomeImage=True, dayCover=True, nightCover=True,
                    customWelcome=True, nightLogo=False)
    actual = {key: prefs.get(key) for key in expected}
    assert adb("exec-out", "cat", day_path) == day
    assert actual == expected, actual
    assert all(path not in json.dumps(prefs) for path in (day_path, night_path))
    for path, data in [("files/welcome-day", day), ("files/welcome-night", night),
                       ("databases/dayCover", night), ("databases/nightCover", day),
                       (night_path, night)]:
        assert adb("exec-out", "run-as", APP, "cat", path) == data, path
    print("Verified day and night covers and welcome images from local Android preferences", flush=True)


def compare_home():
    navigation("flutter")
    discovery()
    subscriptions()
    tab("my")
    locate(labels["book_source_manage"])
    screen("flutter-my")
    if "--profile-compare" in sys.argv:
        profile_screens("flutter")
    tab("bookshelf")
    locate("^搜索$")


def compare_display():
    compare_home()
    compare_import("flutter", APP)
    package = original()
    compare_import("original", package)
    for mode, night, scale, size in (("night", "yes", "1.0", "320x640"),
                                     ("large", "no", "1.3", "320x640"),
                                     ("wide", "no", "1.0", "412x892")):
        for app in (APP, package):
            shell("am", "force-stop", app)
        shell("wm", "size", size)
        shell("settings", "put", "system", "font_scale", scale)
        shell("cmd", "uimode", "night", night)
        time.sleep(2)
        config = shell("am", "get-config").splitlines()[0]
        print("Display", mode, config, flush=True)
        assert ("-night-" in config) == (night == "yes"), config
        assert float(shell("settings", "get", "system", "font_scale")) == float(scale)
        for version, app in (("flutter", APP), ("original", package)):
            if app == APP:
                launch()
            else:
                shell("am", "start", "-W", "-n", f"{app}/.ui.welcome.WelcomeActivity")
            locate("^搜索$", timeout=60)
            tab("bookshelf")
            for key, expected in (("home", "^搜索$"), ("discovery", labels["my"]),
                                  ("rss", labels["rule_subscription"]), ("my", labels["book_source_manage"])):
                if key != "home":
                    tab(key)
                locate(expected)
                time.sleep(1)
                screen(f"{version}-{mode}-{key}")
            tab("bookshelf")
            shell("am", "force-stop", app)


def switch_adb_user(uid):
    for attempt in range(3):
        try:
            adb("wait-for-device", timeout=60)
            if shell("id", "-u") != uid:
                adb("root" if uid == "0" else "unroot")
                time.sleep(1)
                adb("wait-for-device", timeout=60)
            if shell("id", "-u") == uid:
                return
        except subprocess.CalledProcessError:
            if attempt == 2:
                raise
        time.sleep(2)
    raise AssertionError(f"Expected adb uid {uid}")


def chinese_device():
    # Change the disposable emulator before either application is installed.
    switch_adb_user("0")
    shell("settings", "put", "system", "system_locales", "zh-CN")
    shell("settings", "put", "secure", "immersive_mode_confirmations", "confirmed")
    shell("setprop", "persist.sys.locale", "zh-CN")
    shell("stop")
    shell("setprop", "sys.boot_completed", "0")
    shell("start")
    # Let Android finish restarting before restarting adbd as the shell user.
    adb("wait-for-device", timeout=60)
    config = ""
    for _ in range(60):
        if shell("getprop", "sys.boot_completed") != "1":
            time.sleep(1)
            continue
        config = shell("am", "get-config")
        if "zh-rCN" in config or "zh-CN" in config:
            print(config.splitlines()[0], flush=True)
            if shell("settings", "get", "secure", "immersive_mode_confirmations") != "confirmed":
                shell("settings", "put", "secure", "immersive_mode_confirmations", "confirmed")
            switch_adb_user("2000")
            if MIN_SDK:
                shell("input", "keyevent", "MENU")
            else:
                shell("wm", "dismiss-keyguard")
            return
        time.sleep(1)
    raise AssertionError(f"Expected zh-CN: {config}")


def web_file_scene(version, package):
    # Start from a fresh shelf, before any other source, reading guide or books folder is set up.
    site = "文件书库724713"
    title = "山溪724713"
    author = "顾江"
    wanted = ("第一章 清晨\n" + "第二个文件的山泉穿过松林，流向远方。\n" * 12 + "第二章 暮色\n夜幕降临。\n").encode()
    stream = BytesIO()
    with ZipFile(stream, "w") as archive:
        archive.writestr("north.txt", "这本没有被选中。")
        archive.writestr("south.txt", wanted)
        archive.writestr("ignore.json", "{}")
    bundle = stream.getvalue()
    paths = []
    blocked = []

    class FileSite(BaseHTTPRequestHandler):
        def reply(self, mime, data, *, filename=None):
            self.send_response(200)
            self.send_header("Content-Type", mime)
            self.send_header("Content-Length", str(len(data)))
            if filename:
                self.send_header("Content-Disposition", f'attachment; filename="{filename}"')
            self.end_headers()
            if self.command == "GET":
                self.wfile.write(data)

        def do_GET(self):
            key = self.command + " " + unquote(self.path)
            paths.append(key)
            if self.headers.get("Cookie") or self.headers.get("Authorization"):
                blocked.append(key)
                self.send_error(400)
            elif key == "GET /search?q=724713":
                self.reply("text/html; charset=utf-8", (
                    f'<div class="novel"><a href="/book">{title}</a><b>{author}</b></div>').encode())
            elif key == "GET /book":
                self.send_response(302)
                self.send_header("Location", "/files/detail")
                self.end_headers()
            elif key == "GET /files/detail":
                self.reply("text/html; charset=utf-8", (
                    f"<h1>{title}</h1><b>{author}</b><p>山间溪流的故事</p>"
                    '<a class="download" href="download.php">甲</a>'
                    '<a class="download" href="./download.php">重复</a>'
                    '<a class="download" href="bundle.zip">乙</a>'
                    '<a class="download" href="other.bin">其他</a>'
                    '<a class="toc" href="/not-a-directory">目录</a>').encode())
            elif key == "HEAD /files/download.php":
                self.reply("text/plain; charset=utf-8", b"alternative", filename="river.txt")
            elif key == "GET /files/bundle.zip":
                self.reply("application/zip", bundle)
            else:
                blocked.append(key)
                self.send_error(404)

        do_HEAD = do_GET

    def capture(name):
        key = version + "-file-" + name
        screen(key)
        (OUT / (key + ".xml")).write_bytes((OUT / "last.xml").read_bytes())

    def check_choices():
        locate(labels["download_and_import_file"])
        locate(r"river\.txt")
        tree = ElementTree.parse(OUT / "last.xml")
        for name in ("river.txt", "bundle.zip", "other.bin"):
            hits = [n for n in tree.iter("node") if any(name == n.get(k, "").strip() for k in ("text", "content-desc"))]
            assert len(hits) == 1, (version, name, len(hits))

    folder_name = f"FunReadFile{time.time_ns()}"
    folder = "/sdcard/Documents/" + folder_name
    shell("mkdir", "-p", "/sdcard/Documents")
    shell("mkdir", folder)
    with ThreadingHTTPServer(("127.0.0.1", 0), FileSite) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            base = f"http://10.0.2.2:{server.server_port}"
            source = {
                "bookSourceName": site, "bookSourceUrl": base, "bookSourceType": 3, "enabled": True,
                "bookSourceGroup": "下载", "searchUrl": base + "/search?q={{key}}",
                "ruleSearch": {"bookList": "div.novel", "bookUrl": "a@href", "name": "a@text", "author": "b@text"},
                "ruleBookInfo": {"name": "h1@text", "author": "b@text", "intro": "p@text",
                                 "downloadUrls": "a.download@href", "tocUrl": "a.toc@href"},
                "ruleToc": {"chapterList": "li", "chapterName": "a@text", "chapterUrl": "a@href"},
            }
            uri = "funread://source/bookSource?" + urlencode({"src": json.dumps([source], separators=(",", ":"))})
            locate("^搜索$")
            shell("am", "start", "-W", "-a", "android.intent.action.VIEW", "-p", package, "-d", uri)
            locate(site)
            locate("取消全选（1/1）")
            capture("import")
            locate("^确认$", tap=True)
            # On v1.3.1 the first tap can leave this same, fully selected dialog open.
            if version == "original" and locate(r"^搜索$|^取消全选（1/1）$").group() != "搜索":
                tree = ElementTree.parse(OUT / "last.xml")
                assert any(n.get("resource-id") == package + ":id/cb_source_name" and n.get("text") == site
                           and n.get("checked") == "true" for n in tree.iter("node"))
                capture("import-retry")
                locate("^确认$", resource=package + ":id/tv_ok", tap=True)
            locate("^搜索$", tap=True)
            locate("搜索历史")
            shell("input", "tap", *editable_field())
            shell("input", "text", "724713")
            locate("^搜索$" if version == "flutter" else "^提交查询$", tap=True)
            locate(title, tap=True)
            locate("来源：" + site)
            locate("山间溪流的故事", scroll=True)
            details = (OUT / "last.xml").read_text()
            assert "查看目录" not in details and "目录：" not in details, version
            capture("details")
            assert "HEAD /files/download.php" in paths, paths
            locate("^阅读$", tap=True)
            check_choices()
            capture("choices")
            assert not any(path.startswith("GET /files/") and path != "GET /files/detail" for path in paths), paths
            locate(r"other\.bin", tap=True)
            locate(labels["open_fun"])
            locate(re.escape(labels["file_not_supported"].replace("%1$s", "other.bin")))
            capture("unsupported")
            locate("^" + labels["no"] + "$", tap=True)
            locate("^放入书架$", tap=True)
            check_choices()
            locate(r"bundle\.zip", tap=True)
            locate(labels["select_book_folder"])
            for key in ("app_folder_picker", "manual_input", "sys_folder_picker"):
                locate(labels[key])
            capture("folder")
            locate(labels["sys_folder_picker"], tap=True)
            locate("^Documents$", tap=True, scroll=True)
            locate("^" + folder_name + "$", tap=True, scroll=True)
            locate("使用[此该]文件夹", tap=True)
            locate("^允许$", tap=True)
            # Only the folder grant is saved. Both editions ask for the file again.
            locate("^放入书架$")
            assert "GET /files/bundle.zip" not in paths, paths
            if version == "flutter" and APP.endswith(".debug"):
                prefs = json.loads(adb("exec-out", "run-as", APP, "cat", "files/preferences.json"))
                tree = unquote(prefs.get("defaultBookTreeUri", ""))
                assert tree.endswith("/tree/primary:Documents/" + folder_name), "Wrong saved book folder"
            locate("^放入书架$", tap=True)
            check_choices()
            assert paths.count("HEAD /files/download.php") == 1, paths
            locate(r"bundle\.zip", tap=True)
            locate(labels["import_select_book"])
            locate(r"north\.txt")
            locate(r"south\.txt")
            assert "ignore.json" not in (OUT / "last.xml").read_text()
            capture("entries")
            locate(r"south\.txt", tap=True)
            locate("^删除书籍$")
            assert "另存原文件失败" not in (OUT / "last.xml").read_text(), "Could not save to the selected folder"
            locate(f"^{len(wanted)} b$")
            locate("^查看目录$", scroll=True)
            capture("saved")
            # Read only the new, dedicated Documents subfolder. Match selected bytes in both editions.
            stem = f"{title} 作者：{author}"
            files = shell("find", folder, "-maxdepth", 1, "-type", "f").splitlines()
            assert sorted(files) == [f"{folder}/{stem}.txt", f"{folder}/{stem}.zip"], files
            for ext, expected in [("txt", wanted), ("zip", bundle)]:
                path = f"{folder}/{stem}.{ext}"
                assert adb("shell", "-T", f"cat {shlex.quote(path)}") == expected, path
            locate("^阅读$", tap=True)
            locate(labels["click_regional_config"])
            back()
            if version == "flutter":
                locate("第二个文件的山泉")
            else:
                assert "ReadBookActivity" in shell("dumpsys", "window", "displays")
                time.sleep(2)
            screen(version + "-file-reader")
            assert not blocked, blocked
            assert "HEAD /files/download.php" in paths and "GET /files/bundle.zip" in paths, paths
            if version == "flutter" and APP.endswith(".debug"):
                conn = sqlite3.connect(copy_device_database())
                try:
                    row, = conn.execute("SELECT origin,type,originName,bookUrl,readConfig,totalChapterNum,variable "
                                        "FROM books WHERE name=? AND author=?", (title, author)).fetchall()
                    assert row[:3] == ("loc_book", 264 | 512, stem + ".txt"), row[:3]
                    assert row[3].endswith("/book.txt") and json.loads(row[4])["archiveName"] == stem + ".zip"
                    assert row[5] > 0 and row[6] is None
                    assert conn.execute("SELECT count(*) FROM chapters WHERE bookUrl=?", (row[3],)).fetchone() == (row[5],)
                finally:
                    conn.close()
            print("Verified file source, download selection, SAF and chosen ZIP entry", version, paths, flush=True)
        except Exception:
            # The cleanup below stops the app before the outer failure screenshot.
            capture("failure")
            raise
        finally:
            server.shutdown()
            (OUT / (version + "-file-requests.json")).write_text(json.dumps(paths, ensure_ascii=False))
            shell("am", "force-stop", package)
            shell("rm", "-rf", folder)


def compare_web_files():
    web_file_scene("flutter", APP)
    package = "com.farfarfun.funread"
    adb("install", "build/baseline.apk", timeout=120)
    shell("am", "start", "-W", "-n", f"{package}/.ui.welcome.WelcomeActivity")
    first_run("original")
    web_file_scene("original", package)


def run():
    chinese_device()
    # Restarting Android to apply zh-CN can log DeadSystemException before APK installation.
    (OUT / "pre-install-crash.txt").write_bytes(adb("logcat", "-b", "crash", "-d"))
    adb("logcat", "-b", "crash", "-c")
    supported = shell("getprop", "ro.product.cpu.abilist").split(",")
    print("Emulator ABIs", supported, "native bridge", shell("getprop", "ro.dalvik.vm.native.bridge"), flush=True)
    expected_abi = "x86_64" if MIN_SDK else "arm64-v8a"
    assert expected_abi in supported, supported
    if MIN_SDK:
        assert shell("getprop", "ro.build.version.sdk") == "24"
    if not APP.endswith(".debug") and not MIN_SDK:
        print("Checking side-by-side installation with Android v1.3.1", flush=True)
        coexist()
    else:
        adb("install", "-r", APK, timeout=120)
    package = shell("dumpsys", "package", APP)
    abi = re.search(r"primaryCpuAbi=(\S+)", package)
    assert abi and abi[1] == expected_abi, package[:1800]
    print("Installed", APK.name, "primaryCpuAbi", abi[1], flush=True)
    if "--display-compare" in sys.argv:
        upgrade_artwork()
    shell("pm", "clear", APP)
    launch(fresh=True)
    first_run("flutter")
    locate(labels["bookshelf"])
    screen("shelf")
    if MIN_SDK:
        compare_home()
        compare_books()
        assert "FATAL EXCEPTION" not in shell("logcat", "-d", "-b", "crash")
        return
    if "--profile-compare" in sys.argv:
        compare_home()
        original()
        assert "FATAL EXCEPTION" not in shell("logcat", "-d", "-b", "crash")
        return
    if "--display-compare" in sys.argv:
        compare_display()
        assert "FATAL EXCEPTION" not in shell("logcat", "-d", "-b", "crash")
        return
    if "--file-compare" in sys.argv:
        compare_web_files()
        assert "FATAL EXCEPTION" not in shell("logcat", "-d", "-b", "crash")
        return
    if "--import-compare" in sys.argv or "--book-compare" in sys.argv:
        if "--import-compare" in sys.argv:
            compare_imports()
        else:
            compare_books()
        assert "FATAL EXCEPTION" not in shell("logcat", "-d", "-b", "crash")
        return
    if "--tts-check" in sys.argv:
        check_system_tts()
        assert "FATAL EXCEPTION" not in shell("logcat", "-d", "-b", "crash")
        return
    if "--audio-compare" in sys.argv or "--manga-compare" in sys.argv:
        compare_media(manga="--manga-compare" in sys.argv)
        if "--manga-compare" in sys.argv and APP.endswith(".debug"):
            offline_manga()
        assert "FATAL EXCEPTION" not in shell("logcat", "-d", "-b", "crash")
        return
    if "--dict-compare" in sys.argv:
        compare_reader(dictionary=True)
        assert "FATAL EXCEPTION" not in shell("logcat", "-d", "-b", "crash")
        return
    if "--reader-compare" in sys.argv or "--pdf-compare" in sys.argv:
        if "--reader-compare" in sys.argv:
            compare_reader()
            epub_reader()
        compare_pdf(fresh="--pdf-compare" in sys.argv)
        assert "FATAL EXCEPTION" not in shell("logcat", "-d", "-b", "crash")
        return
    if "--search-check" in sys.argv or "--source-center" in sys.argv:
        if "--search-check" in sys.argv:
            private_http_subscription()
            live_book_search()
            search_after_import()
        else:
            source_center()
        assert "FATAL EXCEPTION" not in shell("logcat", "-d", "-b", "crash")
        return
    failures = []

    def check(name, action, *args, relaunch=True):
        print("Checking", name, flush=True)
        try:
            action(*args)
        except Exception:
            failures.append(name)
            traceback.print_exc()
            if relaunch:
                screen(f"failure-{name}")
                if (OUT / "last.xml").exists():
                    raw = (OUT / "last.xml").read_bytes()
                    (OUT / f"failure-{name}.xml").write_bytes(raw)
                shell("am", "force-stop", APP)
                launch()

    def web_check(name, action, *args):
        check(name, action, *args, relaunch=False)

    def profile(title, expected):
        tab("my")
        if title == labels["all_bookmark"]:
            # Bookmarks precede the LAN setting. The profile remembers its previous offset.
            width, height = map(int, re.findall(r"\d+", shell("wm", "size"))[-2:])
            shell("input", "swipe", width // 2, height // 4, width // 2, height * 3 // 4, 180)
        if title == labels["backup_restore"]:
            open_backup()
        else:
            locate(title, tap=True, scroll=True)
        locate(expected)
        screen(title)
        back()
        back()

    def save_document(name, message):
        locate(re.escape(name))
        locate("^保存$", tap=True)
        try:
            locate(message, timeout=10 if name.endswith(".json") else 30)
            print("Observed save notification", message, flush=True)
        except AssertionError:
            if not name.endswith(".json"):
                raise
            # UIAutomator may miss the transient SnackBar. Verify the returned selection and full export below.
            print("Missed save notification", message, flush=True)
            locate(r"取消全选（")
        return adb("shell", "-T", "cat", "/sdcard/Download/" + name)

    def export_selected_json(name):
        target = f"/sdcard/Android/data/{APP}/files/{name}"
        assert not shell(f"if [ -e {target} ]; then echo exists; fi"), f"Existing export {name}"
        locate("^批量操作$", tap=True)
        locate("^" + labels["export_selection"] + "$", tap=True, scroll=True)
        locate("^" + labels["export"] + "$")
        for key in ("upload_url", "sys_folder_picker", "app_folder_picker", "manual_input"):
            assert labels[key] in (OUT / "last.xml").read_text(), key
        screen("export-options-" + Path(name).stem)
        locate("^" + labels["app_folder_picker"] + "$", tap=True)
        locate("^root$")
        try:
            locate("^" + labels["dialog_confirm"] + "$", tap=True)
            locate("^" + labels["export_success"] + "$")
            locate(re.escape(name))
            screen("export-result-" + Path(name).stem)
            data = json.loads(adb("exec-out", "cat", target))
            locate("^" + labels["ok"] + "$", tap=True)
            return data
        finally:
            shell("rm", "-f", target)

    def export_rules():
        tab("my")
        locate(labels["txt_toc_rule"], tap=True, scroll=True)
        locate(r"全选（0/", tap=True)
        count = int(locate(r"取消全选（(\d+)/").group(1))
        rules = export_selected_json("exportTxtTocRule.json")
        assert len(rules) == count > 0
        defaults = json.loads(Path("android/app/src/main/assets/defaultData/txtTocRule.json").read_text())
        assert sorted(rules, key=lambda row: row["id"]) == sorted(defaults, key=lambda row: row["id"])
        print("Verified exported TXT rules", len(rules), flush=True)
        back()
        back()

    def export_sources():
        shell("pm", "grant", APP, "android.permission.POST_NOTIFICATIONS")
        tab("my")
        locate(labels["book_source_manage"], tap=True, scroll=True)
        if locate("书源管理界面帮助|FirstSite").group() == "书源管理界面帮助":
            back()
        locate("FirstSite")
        locate("^" + labels["more_menu"] + "$", tap=True)
        locate("^" + labels["debug"] + "$")
        assert labels["search"] in (OUT / "last.xml").read_text()
        screen("export-source-menu")
        back()
        locate("FirstSite", tap=True)
        locate(r"全选（1/\d+）")
        # FirstSite has neither a search nor a discovery URL. Android records
        # the missing rule as a group without issuing any network request.
        locate("^批量操作$", tap=True)
        locate("^" + labels["check_select_source"] + "$", tap=True, scroll=True)
        locate("^" + labels["search_book_key"] + "$")
        locate("^" + labels["check_source_config"] + "$")
        screen("check-selected-source")
        locate("^" + labels["ok"] + "$", tap=True)
        locate("校验成功")
        locate("FirstSite .*搜索链接规则为空")
        transfer_notification(False)
        screen("check-selected-result")
        book, = export_selected_json("bookSource.json")
        assert book["bookSourceGroup"] == "搜索链接规则为空" and book["respondTime"] >= 0
        assert book["bookSourceName"] == "FirstSite" and book["enabled"] is False
        assert book["bookSourceUrl"].lower() == "https://firstsite.example.invalid"
        back()
        # Confirming the export copies its path. Android 15 puts Quick Share over the RSS tab for six seconds.
        time.sleep(6)
        locate(labels["bookshelf"])
        tab("rss")
        locate("^订阅源管理$", tap=True)
        locate(r"全选（0/\d+）")
        locate("FunRead 源中心", tap=True, scroll=True)
        locate(r"全选（1/\d+）")
        feed, = export_selected_json("exportRssSource.json")
        defaults = json.loads(Path("android/app/src/main/assets/defaultData/rssSources.json").read_text())
        expected, = [row for row in defaults if row["sourceName"] == "FunRead 源中心"]
        assert (feed["sourceName"], feed["sourceUrl"]) == (expected["sourceName"], expected["sourceUrl"])
        assert feed["enabled"] is True
        back()
        locate(labels["bookshelf"])
        print("Verified selected book and RSS source JSON files", flush=True)

    def local_backup():
        tab("my")
        open_backup()
        base = f"/sdcard/Android/data/{APP}/files"
        folder = base + "/ci-backup-dir"
        shell("mkdir", folder)
        locate("^备份路径", tap=True, scroll=True)
        for key in ("sys_folder_picker", "app_folder_picker", "manual_input"):
            locate("^" + labels[key] + "$")
        screen("backup-folder-options")
        locate("^" + labels["app_folder_picker"] + "$", tap=True)
        locate("^ci-backup-dir$", tap=True, scroll=True)
        locate(r"^\.\.$")
        locate("^确定$", tap=True)
        locate("本地手动和自动备份会另存到")
        assert "ci-backup-dir" in (OUT / "last.xml").read_text()
        screen("backup-folder-confirm")
        locate("^确定$", tap=True)
        locate("已保存备份路径")
        locate(r"^备份(?:\n|$)", tap=True, scroll=True)
        locate("^本地备份$", tap=True)
        locate("^确定$", tap=True)
        locate(r"已保存本地备份 backup\.zip，已另存 backup\.zip")
        archive = backup_bytes(folder + "/backup.zip")
        assert archive == backup_bytes(base + "/FunReadBackups/backup.zip")
        with ZipFile(BytesIO(archive)) as copy:
            assert copy.namelist() and copy.testzip() is None
        print("Verified selected backup folder and identical app-private ZIP", flush=True)
        locate("^备份路径", hold=True, scroll=True)
        locate(r"^backup\.zip$", tap=True)
        locate("合并备份")
        locate("^确定$", tap=True)
        locate("恢复完成")
        locate(r"^备份(?:\n|$)", tap=True, scroll=True)
        locate("^本地另存 ZIP$", tap=True)
        locate("^确定$", tap=True)
        with ZipFile(BytesIO(save_document("backup.zip", "已保存备份"))) as archive:
            assert archive.namelist() and archive.testzip() is None
        back()
        back()

    def view_file():
        tab("my")
        locate(labels["file_manage"], tap=True, scroll=True)
        locate("^root$")
        target = f"/sdcard/Android/data/{APP}/files/view-test.txt"
        try:
            adb("push", "pubspec.yaml", target)
            locate("^files$", tap=True)
            locate(r"^view-test\.txt$", tap=True)
            for _ in range(15):
                log = shell("logcat", "-d", "-s", "ActivityTaskManager:I")
                match = next((line for line in log.splitlines() if "act=android.intent.action.VIEW" in line
                              and f"content://{APP}.files/" in line and "typ=text/plain" in line), None)
                if match:
                    flags = int(re.search(r"flg=(0x[0-9a-fA-F]+)", match)[1], 16)
                    assert flags & 3 == 1, match
                    print("File viewer received read-only VIEW intent", flush=True)
                    return
                time.sleep(.5)
            raise AssertionError("Missing text/plain VIEW intent")
        finally:
            shell("rm", "-f", target)
            shell("am", "force-stop", APP)
            launch()

    def covers():
        tab("my")
        locate(labels["theme_setting"], tap=True, scroll=True)
        locate(labels["cover_config"], tap=True, scroll=True)
        locate(labels["use_default_cover"], scroll=True)
        screen("cover-settings")
        back()
        locate(labels["welcome_style"], tap=True, scroll=True)
        locate(labels["custom_welcome"])
        screen("welcome-settings")
        back()
        back()
        back()

    def themes():
        tab("my")
        locate(labels["theme_setting"], tap=True, scroll=True)
        locate(labels["theme_mode"])
        locate(labels["day_color_primary"], tap=True, scroll=True)
        locate("^自定义颜色$", tap=True)
        for axis in ("饱和度", "亮度", "色相"):
            locate(axis)
            assert any(n.get("class") == "android.widget.SeekBar" and axis in n.get("content-desc", "")
                       for n in ElementTree.parse(OUT / "last.xml").iter("node")), axis
        screen("custom-color")
        locate("^确认$", tap=True)
        locate(labels["theme_list"], tap=True, scroll=True)
        locate("趣读蓝")
        screen("theme-list")
        back()
        back()
        back()

    def rules():
        tab("my")
        locate("规则管理", tap=True, scroll=True)
        for title in ("替换规则", "TXT 目录", "词典", "辅助按键", "在线朗读"):
            locate("^" + title, tap=True, slide=True)
            if title == "辅助按键":
                locate("按键排序")
            screen(title)
        back()
        back()

    def export_encoding():
        setting = "^" + re.escape(labels["export_charset"]) + r"\nTXT\n"
        for current, target in (("UTF-8", "GB2312"), ("GB2312", "UTF-8")):
            tab("my")
            locate(labels["other_setting"], tap=True, scroll=True)
            locate(setting + current + "$", tap=True, trailing=True, scroll=True)
            locate("^" + target + "$", tap=True)
            locate(setting + target + "$")
            screen("encoding-" + target)
            shell("am", "force-stop", APP)
            launch()

    check("navigation", navigation, "flutter")
    check("discover", discovery)
    check("subscriptions", subscriptions)
    if APP.endswith(".debug"):
        check("private-http-feed", private_http_subscription)
    check("profile", lambda: (tab("my"), locate(labels["book_source_manage"]), screen("flutter-my")))
    check("covers", covers)
    check("bookmarks", lambda: profile(labels["all_bookmark"], "^" + labels["all_bookmark"] + "$"))
    check("themes", themes)
    check("files", profile, labels["file_manage"], "^root$")
    check("file-view", view_file)
    check("records", profile, labels["read_record"], "总阅读时间")
    check("rules", rules)
    check("subscriptions-editor", lambda: profile(labels["rule_subscription"], re.escape(labels["rule_sub_empty_msg"])))
    check("backups", lambda: profile(labels["backup_restore"], "^WebDav 密码"))
    check("local-backup", local_backup)
    check("export-rules", export_rules)
    check("export-encoding", export_encoding)
    label = os.environ.get("RELEASE_TAG") or "v0.0.5"
    if label.startswith("v."):
        label = "v" + label[2:]
    check("about", lambda: profile(labels["about"] + " FunRead", rf"^趣读\n{re.escape(label)}\nGPL-3\.0\n"))
    for action in ("SEND", "PROCESS_TEXT", "VIEW"):
        check(action, shared_link, action)
    check("review-sources", reviewed_sources)
    check("export-sources", export_sources)
    check("pair-upload", lambda: (tab("my"), paired_session(web_check)))
    if "pair-upload" not in failures:
        back()
        check("pdf-reader", pdf_reader)
        check("pdf-bookmark", profile, labels["all_bookmark"], "第 23 页")
        check("offline", offline_book)
        check("shelf-menu", shelf_menu)
        check("reader-restart", reopen_reader)
        if "shelf-menu" not in failures:
            check("group-restart", lambda: (locate(FLUTTER_GROUP), locate("^全部", tap=True)))
    for name, title in (("ci.zip", "zipbook"), ("ci.7z", "sevenbook"), ("ci.rar", "rarbook"),
                        ("escape.zip", None), ("links.zip", None), ("crc.zip", None)):
        check(name, archive_import, name, title)
    check("shared-json", shared_document, True)
    check("shared-archive", shared_document)
    check("transfer-tile", transfer_tile)
    check("transfer-timeout", transfer_timeout)
    check("legacy-restore", legacy_restore)
    if APP.endswith(".debug"):
        check("offline-manga", offline_manga)
        check("offline-audio", offline_audio)
        if Path("build/baseline.apk").exists():
            check("reverse-restore", reverse_restore)
    assert "pair-upload" not in failures, failures
    assert not failures, failures
    assert "FATAL EXCEPTION" not in shell("logcat", "-d", "-b", "crash")


if __name__ == "__main__":
    try:
        run()
    finally:
        screen("last")
        (OUT / "logcat.txt").write_bytes(adb("logcat", "-d", "-s", "flutter", "DartVM", "AndroidRuntime",
                                               "ActivityManager:W", "ActivityTaskManager", "ForegroundService", "libc", "DEBUG", "ndk_translation"))
        (OUT / "crash.txt").write_bytes(adb("logcat", "-d", "-b", "crash"))
