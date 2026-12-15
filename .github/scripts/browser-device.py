"""Run the bundled Flutter client against the installed APK in airplane mode."""
import json
import os
import subprocess
import time
from pathlib import Path

from playwright.sync_api import sync_playwright

app = "com.farfarfun.funread.debug"
out = Path(os.environ["RUNNER_TEMP"]) / "browser-device"
out.mkdir(exist_ok=True)


def adb(*args):
    return subprocess.check_output(["adb", *args], text=True, timeout=15).strip()


assert os.environ["GITHUB_ACTIONS"] == "true"
assert adb("shell", "getprop", "ro.boot.qemu") == "1"
assert adb("shell", "settings", "get", "global", "airplane_mode_on") == "1"
log = out / "instrumentation.txt"
with log.open("w") as output:
    test = subprocess.Popen(["adb", "shell", "am", "instrument", "-w", "-e", "class",
        "com.farfarfun.funread.BrowserParityTest", "-e", "fixture", "browser",
        app + ".test/androidx.test.runner.AndroidJUnitRunner"], stdout=output)


def wait_file(name):
    for _ in range(120):
        if test.poll() is not None:
            raise AssertionError(log.read_text())
        if subprocess.run(["adb", "shell", "run-as", app, "ls", "files/" + name],
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0:
            return
        time.sleep(.25)
    raise TimeoutError(name)


def exercise(origin):
    faults = []
    with sync_playwright() as driver:
        browser = driver.chromium.launch(channel="chrome")
        page = browser.new_page(viewport={"width": 1366, "height": 900}, locale="zh-CN", service_workers="block")

        def intercept(route):
            if route.request.url.startswith(origin + "/"):
                return route.continue_()
            faults.append("External request: " + route.request.url)
            route.abort()

        def visible(token):
            page.wait_for_function("""token => [...document.querySelectorAll('flt-semantics')].some(n =>
                [n.textContent, n.getAttribute('aria-label')].join(' ').includes(token))""", arg=token)

        page.route("**/*", intercept)
        page.on("pageerror", lambda error: faults.append(str(error)))
        page.on("response", lambda r: print(r.status, r.url))
        try:
            page.goto(origin + "/flutter/#/")
            visible("书架空空如也")
            with page.expect_response(origin + "/saveReadConfig") as result:
                page.mouse.click(239, 55)
            assert result.value.json()["isSuccess"]
            wait_file("ci-browser-book")
            page.reload()
            visible("离线山海")
            page.screenshot(path=out / "shelf.png")
            page.mouse.click(470, 83)
            visible("缓存第一章")
            page.wait_for_timeout(400)
            with page.expect_response(origin + "/saveBookProgress") as progress:
                page.keyboard.press("ArrowRight")
            assert progress.value.json()["isSuccess"]
            sent = json.loads(progress.value.request.post_data)
            assert sent["durChapterIndex"] == 1 and sent["durChapterTitle"] == "第二章", sent
            visible("缓存第二章😀")
            page.screenshot(path=out / "chapter.png")
            assert not faults, faults
        except Exception:
            print(faults)
            page.screenshot(path=out / "failure.png")
            raise
        finally:
            browser.close()


port = None
try:
    wait_file("ci-browser-port")
    remote = int(adb("exec-out", "run-as", app, "cat", "files/ci-browser-port"))
    port = int(adb("forward", "tcp:0", f"tcp:{remote}"))
    exercise(f"http://127.0.0.1:{port}")
finally:
    if port:
        adb("forward", "--remove", f"tcp:{port}")
    adb("shell", "run-as", app, "touch", "files/ci-browser-finished")
    test.wait(timeout=45)
    print(log.read_text())
assert test.returncode == 0 and "OK (1 test)" in log.read_text()
