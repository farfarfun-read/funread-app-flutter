"""Exercise release-only background sync on a disposable device using loopback HTTPS."""
from base64 import b64encode
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import ssl
from threading import Thread
import time
from urllib.parse import unquote

from device import (APK, APP, OUT, adb, back, chinese_device, compare_import, compare_media, first_run, labels,
                    launch, locate, screen, shared_uri, shell)

events = []
files = {}
failures = []


class Progress(BaseHTTPRequestHandler):
    def do_GET(self):
        name = unquote(self.path)
        events.append((self.command, name))
        expected = "Basic " + b64encode(b"reader:fixture").decode()
        if self.headers.get("Authorization") != expected or self.headers.get("Cookie"):
            return self.reject()
        if self.command == "MKCOL" and name == "/bookProgress/":
            return self.reply(405 if files else 201)
        if name not in ("/bookProgress/书籍_.json", "/bookProgress/夜航526_舟舟.json"):
            return self.reject()
        if self.command == "GET":
            if name not in files:
                return self.reply(404)
            value, revision = files[name]
            self.send_response(200)
            self.send_header("ETag", revision)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(json.dumps(value).encode())
            return
        if self.command != "PUT" or self.headers.get("Content-Type", "").split(";")[0] != "application/json":
            return self.reject()
        previous, revision = files.get(name, (None, None))
        if (self.headers.get("If-Match"), self.headers.get("If-None-Match")) != (revision, None if previous else "*"):
            return self.reject()
        size = int(self.headers.get("Content-Length", 0))
        if not 0 < size < 4096:
            return self.reject()
        value = json.loads(self.rfile.read(size))
        if (name != f'/bookProgress/{value["name"]}_{value["author"]}.json'
                or value["durChapterIndex"] != 0 or value["durChapterPos"] <= 0
                or previous and value["durChapterPos"] <= previous["durChapterPos"]):
            return self.reject()
        files[name] = (value, f'"v{len(events)}"')
        self.reply(201)

    do_PUT = do_MKCOL = do_PROPFIND = do_DELETE = do_GET

    def reply(self, status):
        self.send_response(status)
        self.end_headers()

    def reject(self):
        failures.append(events[-1])
        self.reply(400)


def wait_for(predicate):
    for _ in range(60):
        assert not failures, failures
        if predicate():
            return
        time.sleep(.25)
    raise AssertionError((events, files))


def pause_and_save(path):
    previous = files.get(path)
    start = len(events)
    shell("input", "keyevent", "HOME")
    wait_for(lambda: files.get(path) != previous)
    expected = [("GET", path)]
    if not previous:
        expected.append(("MKCOL", "/bookProgress/"))
    assert events[start:] == expected + [("PUT", path)], events
    return files[path][0]


def exercise_text():
    path = "/bookProgress/书籍_.json"
    uri = shared_uri("txt", "text/plain")
    data = ("第一章 山中来信\n" + "清晨，窗外飘着细雨。小路沿着山坡弯向远处，信箱里有一封刚刚送到的信。\n" * 35
            + "第二章 渡口\n河边的渡船缓缓靠岸。\n").encode()
    try:
        adb("shell", "-T", "content", "write", "--uri", uri, data=data)
        shell("am", "start", "-W", "-a", "android.intent.action.VIEW", "--grant-read-uri-permission",
              "-d", uri, "-t", "text/plain", "-p", APP)
        locate("导入分享文件")
        locate("^导入$", tap=True)
        locate(labels["click_regional_config"])
        back()
        first = locate(r"^1 / (\d+), (.+)$")
        assert int(first[1]) >= 4
        page = r" / " + first[1] + ", " + re.escape(first[2]) + "$"
        width, height = map(int, re.findall(r"\d+", shell("wm", "size"))[-2:])
        for number in (2, 3):
            shell("input", "tap", width * 5 // 6, height // 2)
            locate("^" + str(number) + page)
            saved = pause_and_save(path)
            assert saved["durChapterTitle"] == first[2], saved
            launch()
            locate("^" + str(number) + page)
        shell("input", "tap", width // 6, height // 2)
        locate("^2" + page)
        ahead = {**saved, "durChapterTime": int(time.time() * 1000) + 60000}
        files[path] = (ahead, '"ahead"')
        for accept in (False, True):
            start = len(events)
            shell("input", "keyevent", "HOME")
            wait_for(lambda: len(events) > start)
            launch()
            locate("远端进度在.*位置 " + str(ahead["durChapterPos"]))
            screen("dav-accept" if accept else "dav-cancel")
            locate("^" + labels["ok" if accept else "cancel"] + "$", tap=True)
            locate(("^3" if accept else "^2") + page)
            assert events[start:] == [("GET", path)] * (3 if accept else 2), events
        assert "保存失败" not in (OUT / "last.xml").read_text()
        screen("dav-text-resumed")
        shell("input", "tap", width * 5 // 6, height // 2)
        locate("^4" + page)
        assert "保存失败" not in (OUT / "last.xml").read_text()
        uploaded = pause_and_save(path)
        assert uploaded["durChapterTime"] >= ahead["durChapterTime"], uploaded
        assert uploaded["durChapterPos"] > ahead["durChapterPos"], uploaded
        shell("am", "force-stop", APP)
        launch()
        locate("书籍", tap=True)
        locate("^4" + page)
        assert "保存失败" not in (OUT / "last.xml").read_text()
        screen("dav-text-reopened")
        back()
        locate(labels["bookshelf"])
        print("Verified create, conditional update, cloud conflict, cancel, accept, subsequent page and cold start", flush=True)
    finally:
        shell("content", "delete", "--uri", uri)


def exercise_manga():
    saved = pause_and_save("/bookProgress/夜航526_舟舟.json")
    assert (saved["durChapterTitle"], saved["durChapterPos"]) == ("第一回 海上", 1), saved
    launch()
    print("Verified the second image was sent as index 1", flush=True)


def main():
    assert APP == "com.farfarfun.funread.flutter" and shell("getprop", "ro.boot.qemu") == "1"
    chinese_device()
    adb("logcat", "-b", "crash", "-c")
    adb("install", APK, timeout=120)
    directory = Path(os.environ["RUNNER_TEMP"]) / "dav"
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(directory / "server.pem", directory / "server.key")
    with ThreadingHTTPServer(("127.0.0.1", 18763), Progress) as server:
        server.socket = context.wrap_socket(server.socket, server_side=True)
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            launch(fresh=True)
            first_run("flutter")
            locate(labels["bookshelf"])
            exercise_text()
            check_routes()
            compare_media(manga=True, manga_progress=exercise_manga)
            check_routes()
            shell("am", "force-stop", APP)
            compare_import("cold", APP)
            check_routes()
            assert not failures and "FATAL EXCEPTION" not in shell("logcat", "-d", "-b", "crash")
        finally:
            server.shutdown()
            (OUT / "dav-events.json").write_text(json.dumps(events, ensure_ascii=False))


def check_routes():
    log = shell("logcat", "-d", "-s", "flutter")
    assert "_onUnknownRoute" not in log and "Another exception was thrown" not in log, log[-2000:]


if __name__ == "__main__":
    try:
        main()
    finally:
        screen("last")
        (OUT / "logcat.txt").write_bytes(adb("logcat", "-d", "-s", "flutter", "AndroidRuntime", "ActivityTaskManager"))
