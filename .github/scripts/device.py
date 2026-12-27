"""Exercise the installed Flutter app and Rust server without a second APK."""
from http.client import HTTPResponse
import json
from pathlib import Path
import re
import subprocess
from threading import Timer
import time
import traceback
from urllib.parse import urlencode
from xml.etree import ElementTree

APK, = Path("build/device-apk").glob("*.apk")
APP = {
    "app-arm64-v8a-app-debug.apk": "com.farfarfun.funread.debug",
    "app-arm64-v8a-app-release.apk": "com.farfarfun.funread",
}[APK.name]
OUT = Path("build/device")
OUT.mkdir(exist_ok=True, parents=True)
labels = json.loads(Path("assets/strings/en.json").read_text())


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


def locate(value, *, tap=False, scroll=False, slide=False, timeout=30):
    until = time.monotonic() + timeout
    pattern = re.compile(value, re.I)
    while time.monotonic() < until:
        # A splash window can hold focus before Android exposes an accessibility root.
        # A failed dump leaves either no XML or the previous screen on disk.
        report = shell("uiautomator", "dump", "/sdcard/window.xml")
        if "dumped to" not in report:
            time.sleep(.5)
            continue
        raw = adb("exec-out", "cat", "/sdcard/window.xml")
        (OUT / "last.xml").write_bytes(raw)
        tree = ElementTree.fromstring(raw)
        for node in tree.iter("node"):
            label = "\n".join(node.get(attr, "") for attr in ["content-desc", "text"])
            found = pattern.search(label.strip())
            if found:
                if tap:
                    x, y, right, bottom = map(int, re.findall(r"\d+", node.get("bounds")))
                    shell("input", "tap", (x + right) // 2, (y + bottom) // 2)
                    time.sleep(.5)
                return found
        if scroll or slide:
            width, height = map(int, re.findall(r"\d+", shell("wm", "size"))[-2:])
            if scroll:
                shell("input", "swipe", width // 2, height * 2 // 3, width // 2, height // 3, 400)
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


def launch():
    # The launcher alias uses the manifest namespace for both build modes.
    alias = "com.farfarfun.funread.DEFAULT"
    result = adb("shell", "am", "start", "-W", "-a", "android.intent.action.MAIN",
                 "-c", "android.intent.category.LAUNCHER", "-n", f"{APP}/{alias}", timeout=60)
    print(result.decode(), flush=True)
    if b"Status: timeout" in result:
        # Android can stop waiting before the translated ARM64 engine has drawn its first frame.
        deadline = time.monotonic() + 45
        while time.monotonic() < deadline:
            focus = shell("dumpsys", "window", "displays")
            if any("mCurrentFocus=" in line and f"{APP}/" in line and
                   ("AudioServiceActivity" in line or alias in line) for line in focus.splitlines()):
                print("Launcher gained focus after am start timed out", flush=True)
                break
            time.sleep(1)
        else:
            raise AssertionError(f"Launcher never gained focus for {APP}")
    else:
        assert b"Status: ok" in result, result
    activity = shell("dumpsys", "activity", "activities")
    assert any(APP in line and ("AudioServiceActivity" in line or alias in line)
               for line in activity.splitlines()), activity[:1800]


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


def paired_session():
    locate("局域网 Web 服务", tap=True, scroll=True)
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
    locate("关闭服务", tap=True, scroll=True)
    back()


def run():
    supported = shell("getprop", "ro.product.cpu.abilist").split(",")
    print("Emulator ABIs", supported, "native bridge", shell("getprop", "ro.dalvik.vm.native.bridge"), flush=True)
    assert "arm64-v8a" in supported, supported
    adb("install", "-r", APK, timeout=120)
    package = shell("dumpsys", "package", APP)
    abi = re.search(r"primaryCpuAbi=(\S+)", package)
    assert abi and abi[1] == "arm64-v8a", package[:1800]
    print("Installed", APK.name, "primaryCpuAbi", abi[1], flush=True)
    shell("pm", "clear", APP)
    launch()
    locate(labels["privacy_policy"], timeout=60)
    screen("privacy")
    locate("^" + labels["agree"] + "$", tap=True)
    locate(labels["bookshelf"])
    screen("shelf")
    failures = []

    def check(name, action):
        print("Checking", name, flush=True)
        try:
            action()
        except Exception:
            failures.append(name)
            traceback.print_exc()
            screen(f"failure-{name}")
            shell("am", "force-stop", APP)
            launch()

    def profile(title, expected):
        tab("my")
        locate(title, tap=True, scroll=True)
        locate(expected)
        screen(title)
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

    check("discover", lambda: (tab("discovery"), locate("搜索网络书籍")))
    check("subscriptions", lambda: (tab("rss"), locate("筛选")))
    check("bookmarks", lambda: profile("全部书签", "暂无书签"))
    check("rules", rules)
    check("subscriptions-editor", lambda: profile("规则订阅", "点击右上角添加规则订阅"))
    check("backups", lambda: profile(labels["backup_restore"], "WebDAV"))
    check("about", lambda: profile("关于 FunRead", "基线 v1.3.1"))
    check("pair-upload", lambda: (tab("my"), paired_session()))
    assert "pair-upload" not in failures, failures
    back()
    locate("UMD", tap=True)
    locate("第一章")
    screen("read")
    back()
    shell("am", "force-stop", APP)
    launch()
    locate("UMD", timeout=60)
    screen("reopened")
    assert not failures, failures
    assert "FATAL EXCEPTION" not in shell("logcat", "-d", "-b", "crash")


if __name__ == "__main__":
    try:
        run()
    finally:
        screen("last")
        (OUT / "logcat.txt").write_bytes(adb("logcat", "-d", "-s", "flutter", "DartVM", "AndroidRuntime",
                                               "ActivityTaskManager", "libc", "DEBUG", "ndk_translation"))
        (OUT / "crash.txt").write_bytes(adb("logcat", "-d", "-b", "crash"))
