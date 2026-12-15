"""Run the bundled Flutter client against the installed APK in airplane mode."""
import json
import os
import subprocess
import sys
import time
from urllib.parse import urlsplit
from pathlib import Path

from playwright.sync_api import expect, sync_playwright
from browser_assets import diagnostic_bundle, flutter_asset

app = "com.farfarfun.funread.debug"
out = Path(os.environ["RUNNER_TEMP"]) / "browser-device"
phase = sys.argv[1] if len(sys.argv) > 1 else "screens"
if phase != "screens":
    out /= phase
out.mkdir(exist_ok=True, parents=True)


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
                path = urlsplit(route.request.url).path
                if phase == "original" and path.startswith("/flutter/"):
                    # v1.3.1 has no Flutter assets. Only supply the static site, never API responses.
                    if file := flutter_asset(Path.cwd(), path):
                        return route.fulfill(path=file)
                if diagnostic and path.endswith("/index-CXXNiQcN.js"):
                    response = route.fetch()
                    assert response.ok
                    return route.fulfill(body=diagnostic_bundle(response.text()), content_type="text/javascript")
                return route.continue_()
            faults.append("External request: " + route.request.url)
            route.abort()

        def visible(token):
            page.wait_for_function("""token => [...document.querySelectorAll('flt-semantics')].some(n =>
                [n.textContent, n.getAttribute('aria-label')].join(' ').includes(token))""", arg=token)

        diagnostic = False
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
            if phase != "screens":
                page.goto("about:blank")
                with page.expect_event("pageerror") as error:
                    page.goto(origin + "/vue/index.html#/")
                assert "Cannot access 'Be' before initialization" in str(error.value)
                page.screenshot(path=out / "vue-unmodified.png")
                assert len(faults) == 1, faults
                (out / "vue-startup.txt").write_text(faults.pop())
                diagnostic = True
                page.reload()
                item = page.locator(".book").filter(has_text="离线山海")
                expect(item).to_contain_text("第二章")
                page.screenshot(path=out / "vue-shelf.png")
                item.click()
                expect(page.locator(".chapter")).to_contain_text("缓存第二章😀")
                for key, index, text in [("ArrowLeft", 0, "缓存第一章"), ("ArrowRight", 1, "缓存第二章😀")]:
                    def change(response):
                        return (response.url == origin + "/saveBookProgress" and
                                json.loads(response.request.post_data)["durChapterIndex"] == index)
                    with page.expect_response(change) as progress:
                        page.keyboard.press(key)
                    assert progress.value.json()["isSuccess"]
                    expect(page.locator(".chapter")).to_contain_text(text)
                page.screenshot(path=out / "vue-chapter.png")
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
