"""Run the bundled Flutter client against the installed APK in airplane mode."""
import json
import os
import re
import subprocess
import sys
import time
from urllib.parse import urlsplit
from pathlib import Path

from playwright.sync_api import expect, sync_playwright
from browser_assets import (build_vue_reference, diagnostic_bundle, flutter_asset, original_uploader,
                            watch_frames, expect_partial_push)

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
vue = build_vue_reference() if phase == "upgrade" else None
adb("logcat", "-b", "crash", "-c")
log = out / "instrumentation.txt"
with log.open("w") as output:
    test = subprocess.Popen(["adb", "shell", "am", "instrument", "-w", "-e", "class",
        "com.farfarfun.funread.BrowserParityTest", "-e", "fixture", "browser", "-e", "phase", phase,
        "-e", "sources", str(phase != "screens").lower(),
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


def exercise(origin, fixture):
    faults = []
    reference = False
    with sync_playwright() as driver:
        browser = driver.chromium.launch(channel="chrome")
        page = browser.new_page(viewport={"width": 1366, "height": 900}, locale="zh-CN", service_workers="block")

        if phase != "original":
            # Concurrent multi-megabyte font downloads can drop the emulator's ADB transport.
            network = page.context.new_cdp_session(page)
            network.send("Network.enable")
            network.send("Network.emulateNetworkConditions", {
                "offline": False, "latency": 0,
                "downloadThroughput": 6 * 1024 * 1024, "uploadThroughput": -1,
            })

        transfers = []

        def done(request):
            for index, route in enumerate(transfers):
                if route.request == request:
                    transfers.pop(index)
                    if index == 0 and transfers:
                        transfers[0].continue_()
                    return

        page.on("requestfinished", done)
        page.on("requestfailed", done)

        def intercept(route):
            if route.request.url.startswith(origin + "/"):
                path = urlsplit(route.request.url).path
                if phase == "original" and path.startswith("/flutter/"):
                    # v1.3.1 has no Flutter assets. Only supply the static site, never API responses.
                    if file := flutter_asset(Path.cwd(), path):
                        return route.fulfill(path=file)
                if phase == "upgrade" and reference:
                    if path == "/flutter/flutter_bootstrap.js":
                        # Keep the loopback document but don't start Flutter in the reference browser.
                        return route.fulfill(body="", content_type="text/javascript")
                    if path.startswith("/vue/") and path != "/vue/index.html":
                        file = (vue / path.removeprefix("/vue/")).resolve()
                        assert file.is_relative_to(vue) and file.is_file(), path
                        return route.fulfill(path=file)
                if diagnostic and path.endswith("/index-CXXNiQcN.js"):
                    response = route.fetch()
                    assert response.ok
                    return route.fulfill(body=diagnostic_bundle(response.text()), content_type="text/javascript")
                # Keep just one large response in flight over adb forward.
                if phase != "original" and path.startswith("/flutter/") and path.endswith(
                        (".wasm", "/main.dart.js", ".ttf", ".otf", ".woff2")):
                    transfers.append(route)
                    if len(transfers) > 1:
                        return
                return route.continue_()
            faults.append("External request: " + route.request.url)
            route.abort()

        def open_flutter(route):
            nonlocal reference
            reference = False
            address = origin + "/flutter/#/" + route
            if phase != "original":
                # Exercise old bookmarks against the APK itself, including its unmodified bootstrap.
                bookmark = "/uploadBook/index.html" if route == "uploadBook" else "/vue/index.html#/" + route
                page.goto(origin + bookmark if phase == "upgrade" else address)
                expect(page).to_have_url(address, timeout=15000)
                return
            # Keep a real loopback document origin for Chrome's local network checks.
            response = page.goto(origin + "/index.html")
            assert response.ok and response.url == origin + "/index.html"
            page.evaluate("url => history.replaceState(null, '', url)", address)
            page.set_content(flutter_asset(Path.cwd(), "/flutter/").read_text())
            assert page.url == address

        def open_reference(route=None):
            nonlocal reference
            reference = True
            path = "/uploadBook/index.html" if route is None else "/vue/index.html#/" + route
            response = page.goto(origin + path)
            assert response.ok
            if phase == "upgrade":
                # Reuse the device's HTTP origin so Chrome's local-network checks still apply.
                # Only comparison markup and assets come from the host. HTTP/WS calls reach the APK.
                assert 'src="flutter_bootstrap.js"' in response.text()
                html = original_uploader() if route is None else (vue / "index.html").read_text()
                page.set_content(html)
                assert page.url == origin + path

        def visible(token):
            page.wait_for_function("""token => [...document.querySelectorAll('flt-semantics')].some(n =>
                [n.textContent, n.getAttribute('aria-label')].join(' ').includes(token))""", arg=token)

        def debug(client, book_mode, attempt=1):
            flutter = client == "Flutter"
            name = "bookSource" if book_mode else "rssSource"
            title = "书源管理" if book_mode else "订阅源管理"
            address = fixture if book_mode else fixture + "/rss"
            key = "--" + fixture + "/content" if book_mode else ""
            source = (dict(bookSourceUrl=address, bookSourceName=client + " 离线书源", bookSourceType=0,
                           searchUrl=fixture + "/search/{{key}}",
                           ruleSearch=dict(checkKeyWord=key, bookList="@CSS:article", name="@CSS:b@text",
                                           author="@CSS:i@text", bookUrl="@CSS:a@href"),
                           ruleContent=dict(content="@CSS:main@html"))
                      if book_mode else dict(sourceUrl=address, sourceName=client + " 离线订阅",
                           ruleArticles="@CSS:article", ruleTitle="@CSS:b@text", ruleLink="@CSS:a@href"))
            content = json.dumps(source, ensure_ascii=False)
            page.evaluate("localStorage.removeItem('tabName')")
            page.goto("about:blank")
            if flutter:
                open_flutter(name)
            else:
                open_reference(name)
            if flutter:
                visible(title)
                page.wait_for_timeout(450)
                page.mouse.click(860, 175)
                editor = page.locator("textarea:focus").first
                editor.wait_for(state="attached")
                page.wait_for_timeout(250)
                page.keyboard.insert_text(content)
                expect(editor).to_have_value(content)
                page.mouse.click(684, 415)
            else:
                expect(page.locator(".page-title")).to_have_text(title)
                page.locator("#source-json").fill(content)
                page.locator("#source-json").blur()
                page.locator(".menu button").filter(has_text="编辑源").click()
            page.wait_for_timeout(350)
            if phase == "original" and not flutter:
                # Vue rethrows the WebSocket error event from its HTTP error interceptor.
                page.evaluate("""() => {
                    window.socketThrows = [];
                    window.addEventListener('error', ({error}) => {
                        if (error instanceof Event && error.type === 'error' && error.target instanceof WebSocket)
                            window.socketThrows.push(error.target.url);
                    });
                }""")
            sent, received, socket_errors = [], [], []
            def record(ws):
                watch_frames(ws, sent, received)
                ws.on("socketerror", lambda message: socket_errors.append(message))
            page.on("websocket", record)
            path = "/saveBookSource" if book_mode else "/saveRssSource"
            with page.expect_websocket() as socket:
                with page.expect_response(origin + path) as saved:
                    if flutter:
                        page.get_by_role("button", name="调试源", exact=True).last.click()
                    else:
                        page.locator(".menu button").filter(has_text="调试源").click()
                response = saved.value
                print(client, name, response.status, response.text()[:300], response.request.timing)
                assert response.request.post_data_json == source and response.json()["isSuccess"]
            ws = socket.value
            assert ws.url == f"ws://127.0.0.1:{port + 1}/{name}Debug"
            try:
                if not ws.is_closed():
                    ws.wait_for_event("close", timeout=20000)
            except Exception:
                if not socket_errors:
                    raise
            finally:
                page.remove_listener("websocket", record)
            if socket_errors:
                thrown = page.evaluate("window.socketThrows || []")
                evidence = json.dumps([sent, received, socket_errors, thrown, faults], ensure_ascii=False, indent=2)
                (out / f"{client}-{name}-failure-{attempt}.json").write_text(evidence)
                # The stock APK dispatches each frame independently, including close.
                if (phase == "original" and attempt < 5 and
                        (not faults or (not flutter and faults == ["Event"] and thrown == [ws.url])) and
                        sent == [dict(tag=address, key=key)] and
                        all("Data frame received after close" in error for error in socket_errors)):
                    faults.clear()
                    print("Original APK sent data after closing", client, name, attempt)
                    # Let the reference server finish closing its shared debug callback.
                    page.wait_for_timeout(200 * attempt)
                    return debug(client, book_mode, attempt + 1)
                raise AssertionError(evidence)
            (out / f"{client}-{name}.json").write_text(json.dumps([sent, received], ensure_ascii=False, indent=2))
            assert sent == [dict(tag=address, key=key)], sent
            start, end = ("开始解析正文页", "正文页解析完成") if book_mode else ("开始解析", "解析完成")
            assert any(start in frame for frame in received) and any(end in frame for frame in received), received
            assert all("<main>" not in frame and "<html>" not in frame for frame in received)
            if flutter:
                page.wait_for_function("""end => [...document.querySelectorAll('flt-semantics, textarea')]
                    .some(n => [n.textContent, n.value, n.getAttribute('aria-label')].join(' ').includes(end))""", arg=end)
            else:
                expect(page.locator("#debug-text")).to_have_value("".join(frame + "\n" for frame in received))
            page.screenshot(path=out / f"{client}-{name}.png")

        def batch(client, book_mode):
            flutter = client == "Flutter"
            prefix = "bookSource" if book_mode else "source"
            endpoint = "BookSources" if book_mode else "RssSources"
            url, name = prefix + "Url", prefix + "Name"
            base = f"{fixture}/batch/{client}/{prefix}"
            valid = {url: base, name: client + " 批量雪😀", "enabled": False}
            if book_mode:
                valid["bookSourceType"] = 0
            items = [dict(valid, **{url: base + "/blank", name: "  "}), valid]
            if flutter:
                page.mouse.click(933, 70)
            else:
                page.get_by_role("tab", name="源列表", exact=True).click()
            with page.expect_file_chooser() as choose:
                page.get_by_role("button", name="打开", exact=True).click()
            choose.value.set_files(dict(name="batch.json", mimeType="application/json",
                                        buffer=json.dumps(items, ensure_ascii=False).encode()))

            def action(label):
                if flutter:
                    page.get_by_role("button", name=label, exact=True).click()
                else:
                    page.locator(".menu button").filter(has_text=label).click()

            if flutter:
                visible(valid[name])
            else:
                expect(page.locator(".list-meta")).to_contain_text("共 2 条源")
            with page.expect_response(origin + "/save" + endpoint) as saved:
                action("推送源")
            assert saved.value.request.post_data_json == items
            response = saved.value.json()
            assert response["isSuccess"], response
            [row] = response["data"]
            assert all(row[k] == v for k, v in valid.items()), row
            expect_partial_push(page)
            page.screenshot(path=out / f"{client}-{prefix}-batch.png")
            with page.expect_response(origin + "/get" + endpoint) as pulled:
                action("拉取源")
            result = pulled.value.json()
            assert result["isSuccess"], result
            rows = result["data"]
            assert [item for item in rows if item[url].startswith(base)] == [row]
            message = f"成功拉取{len(rows)}条源"
            if flutter:
                visible(message)
            else:
                expect(page.locator(".el-message").filter(has_text=message)).to_be_visible()

        def search(client):
            flutter = client == "Flutter"
            key = client.lower()
            title = key + " 雪😀"
            page.goto("about:blank")
            if flutter:
                open_flutter("")
            else:
                open_reference("")
            if flutter:
                visible("离线山海")
                page.wait_for_timeout(400)
                page.mouse.click(117, 139)
                field = page.locator("input:focus").first
                field.wait_for(state="attached")
                page.wait_for_timeout(250)
                page.keyboard.insert_text(key)
            else:
                expect(page.locator(".book")).to_contain_text("离线山海")
                field = page.locator(".search-input input")
                field.fill(key)
            expect(field).to_have_value(key)
            sent, received = [], []
            page.once("websocket", lambda ws: watch_frames(ws, sent, received))
            with page.expect_websocket() as socket:
                page.keyboard.press("Enter")
            ws = socket.value
            assert ws.url == f"ws://127.0.0.1:{port + 1}/searchBook"
            if not ws.is_closed():
                ws.wait_for_event("close", timeout=20000)
            assert sent == [dict(key=key)], sent
            (out / f"{client}-search.json").write_text(json.dumps(received, ensure_ascii=False))
            [result] = [row for frame in received for row in json.loads(frame)]
            assert result["name"] == title and result["author"] == "甲", result
            assert result["bookUrl"] == fixture + "/book/" + key and result["origin"] == fixture, result
            if flutter:
                visible(title)
            else:
                expect(page.locator(".book")).to_contain_text(title)
            page.screenshot(path=out / f"{client}-search.png")
            wait_file("ci-browser-" + key)

        def upload(client):
            flutter = client == "flutter"
            page.goto("about:blank")
            if flutter:
                open_flutter("uploadBook")
                visible("等待选择文件")
            else:
                open_reference()
            expect(page).to_have_title("WiFi 传书 · FunRead")
            text = "\ufeff第一章 起\n" + "雪乡原野𠮷😀abc123\r\n" * 200 + "第二章 终\n"
            with page.expect_file_chooser() as choose:
                page.get_by_role("button", name="选择书籍文件", exact=True).click()
            with page.expect_response(origin + "/addLocalBook") as result:
                choose.value.set_files(dict(name=client + ".txt", mimeType="text/plain", buffer=text.encode()))
            response = result.value.json()
            assert response["isSuccess"] and response["data"] is True, response
            if flutter:
                visible("上传成功，已导入书架")
            else:
                expect(page.locator(".status-text")).to_have_text("上传成功，已导入书架")
            page.screenshot(path=out / f"{client}-upload.png")

        diagnostic = False
        page.route("**/*", intercept)
        page.on("console", lambda msg: print(msg.type, msg.text[:350]) if msg.type in ("error", "warning") else None)
        page.on("requestfailed", lambda r: print("Failed", r.url, r.failure))
        page.on("websocket", lambda ws: print("Opened", ws.url))
        page.on("pageerror", lambda error: faults.append(str(error)))
        page.on("response", lambda r: print(r.status, r.url))
        try:
            if phase != "original":
                page.goto(origin + "/")
                visible("帮助文档")
                expect(page).to_have_url(origin + "/flutter/#/navigation")
                page.goto(origin + "/help/#appHelp")
                expect(page).to_have_url(origin + "/flutter/help/appHelp.html")
                expect(page.get_by_role("heading", level=1).first).to_contain_text("趣读")
            if phase == "screens":
                page.goto(origin + "/uploadBook/")
                expect(page).to_have_url(origin + "/flutter/#/uploadBook")
                visible("等待选择文件")
                expect(page).to_have_title("WiFi 传书 · FunRead")
                page.screenshot(path=out / "upload.png")
                back = page.get_by_role("link", name="返回导航", exact=True)
                expect(back).to_have_attribute("href", "#/navigation")
                back.click()
                visible("帮助文档")
                expect(page).to_have_url(origin + "/flutter/#/navigation")
                shelf = page.get_by_role("link", name=re.compile("^网页书架"))
                expect(shelf).to_have_attribute("href", "#/")
                with page.expect_response(origin + "/getBookshelf") as initial:
                    shelf.click()
                empty = initial.value.json()
                assert not empty["isSuccess"] and empty["errorMsg"] == "还没有添加小说", empty
                # Flutter's in-document navigation can omit the root hash.
                shelf.wait_for(state="detached")
                expect(page).to_have_title("书架")
                expect(page).to_have_url(re.compile("^" + re.escape(origin) + r"/flutter/(?:#/)?$"))
            else:
                open_flutter("")
            visible("书架空空如也")
            with page.expect_response(origin + "/saveReadConfig") as result:
                page.mouse.click(239, 55)
            assert result.value.json()["isSuccess"]
            assert result.value.request.post_data_json["theme"] == 6
            assert page.evaluate("localStorage.funread_web_dark") == "1"
            wait_file("ci-browser-book")
            if phase == "original":
                open_flutter("")
            else:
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
            if phase == "upgrade":
                open_flutter("chapter")
                visible("缓存第二章😀")
                assert page.evaluate("sessionStorage.chapterIndex") == "1"
            assert not faults, faults
            if phase != "screens":
                page.goto("about:blank")
                if phase == "original":
                    with page.expect_event("pageerror") as error:
                        page.goto(origin + "/vue/index.html#/")
                    assert "Cannot access 'Be' before initialization" in str(error.value)
                    page.screenshot(path=out / "vue-unmodified.png")
                    assert len(faults) == 1, faults
                    (out / "vue-startup.txt").write_text(faults.pop())
                    diagnostic = True
                    page.reload()
                else:
                    open_reference("")
                item = page.locator(".book").filter(has_text="离线山海")
                expect(item).to_contain_text("第二章")
                expect(page.locator(".index-wrapper.night")).to_be_visible()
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
                for client in ["Flutter", "Vue"]:
                    for book_mode in [True, False]:
                        debug(client, book_mode)
                        batch(client, book_mode)
                    search(client)
                for client in ["original", "flutter"]:
                    upload(client)
                assert not faults, faults
        except Exception:
            print("Browser failure", phase, page.url, faults)
            page.screenshot(path=out / "failure.png")
            raise
        finally:
            browser.close()


ports = []
try:
    wait_file("ci-browser-port")
    metadata = adb("exec-out", "run-as", app, "cat", "files/ci-browser-port").split()
    port = int(adb("forward", "tcp:0", "tcp:" + metadata[0]))
    ports.append(port)
    if phase != "screens":
        adb("forward", "--no-rebind", f"tcp:{port + 1}", "tcp:" + metadata[1])
        ports.append(port + 1)
    exercise(f"http://127.0.0.1:{port}", metadata[2] if phase != "screens" else None)
finally:
    # A disconnected emulator can drop individual forwards. Still signal the
    # fixture and collect its output without replacing the browser traceback.
    replay_failed = sys.exc_info()[0] is not None
    failures = []
    if replay_failed:
        try:
            with (out / "device.log").open("w") as diagnostics:
                for command in [("devices", "-l"), ("forward", "--list"),
                                ("logcat", "-b", "crash", "-d", "-t", "150"),
                                ("logcat", "-d", "-t", "500", "-s", "ActivityManager:I", "lmkd:I")]:
                    print("adb", *command, file=diagnostics, flush=True)
                    try:
                        subprocess.run(["adb", *command], timeout=5, stdout=diagnostics, stderr=subprocess.STDOUT)
                    except (OSError, subprocess.SubprocessError) as error:
                        print(error, file=diagnostics)
        except OSError as error:
            failures.append(error)
    commands = [("forward", "--remove", f"tcp:{local}") for local in ports]
    commands.append(("shell", "run-as", app, "touch", "files/ci-browser-finished"))
    for command in commands:
        try:
            adb(*command)
        except (OSError, UnicodeError, subprocess.SubprocessError) as error:
            failures.append(error)
    try:
        test.wait(timeout=45)
    except (OSError, subprocess.SubprocessError) as error:
        failures.append(error)
    try:
        result = log.read_text()
        print(result, flush=True)
        if test.returncode != 0 or "OK (1 test)" not in result:
            failures.append(AssertionError(f"BrowserParityTest did not pass (exit {test.returncode})"))
    except (OSError, UnicodeError) as error:
        failures.append(error)
    for failure in failures:
        print(f"{phase} device cleanup: {failure}", file=sys.stderr)
    if failures and not replay_failed:
        raise failures[0]
