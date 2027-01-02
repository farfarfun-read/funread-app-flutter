"""Compare the original, a Vue reference build and Flutter with all HTTP requests intercepted."""
import json
import re
import sys
from io import BytesIO
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

from playwright.sync_api import Error as PlaywrightError, expect, sync_playwright
from PIL import Image, ImageChops
from browser_assets import build_vue_reference, diagnostic_bundle, flutter_asset, watch_frames, expect_partial_push

root = Path(sys.argv[1])
out = root / "browser"
out.mkdir(exist_ok=True)
base = "http://127.0.0.1:1122"
book = dict(name="离线山海", author="林雪", bookUrl="https://source.invalid/书?a=1&b=2",
            totalChapterNum=1, durChapterIndex=0, durChapterPos=0, durChapterTitle="第一章",
            latestChapterTitle="第一章", durChapterTime=1700000000000, lastCheckTime=1700000000000)
inline_bounds = {}
endpoint_bounds = {}
source_link_bounds = {}
source_field_bounds = {}
responses = {
    "/saveBook": "", "/deleteBook": "",
    "/deleteBookSources": "", "/deleteRssSources": "",
    "/saveBookSource": "", "/saveRssSource": "", "/getBookshelf": [book], "/getReadConfig": "{}", "/getBookSources": [], "/getRssSources": [],
    "/getChapterList": [dict(index=0, title="第一章", url="/one", bookUrl=book["bookUrl"])],
    "/getBookContent": "风吹过山谷。\n第二段，甲😀乙𠮷。", "/saveBookProgress": "", "/saveReadConfig": "",
}


def checked_link(page, name, href):
    link = page.get_by_role("link", name=name, exact=True)
    expect(link).to_have_attribute("href", href)
    # Focus and activation belong to the same node as the destination.
    expect(link.get_by_role("button")).to_have_count(0)
    return link


def replay(browser, version, checkout):
    assets = checkout if version == "current" else checkout / "android/app/src/main/assets/web/vue"
    pictures = []
    flutter = version == "flutter"
    writes = []
    errors = []
    requests = []
    snapshots = {}
    found = dict(book, name="在线雪原", bookUrl="https://source.invalid/search", respondTime=117,
                 intro="北风穿过松林。", kind="旅行,纪实,第三分类")
    active_book = book
    reject_source = False
    reject_chapter = False
    malformed_search = False
    reject_preview = False

    def serve(route):
        request = route.request
        url = urlsplit(request.url)
        path = url.path
        if request.url.startswith(base + "/"):
            if flutter and path.startswith("/flutter/"):
                if file := flutter_asset(checkout, path):
                    return route.fulfill(path=file)
            if not flutter and path.startswith("/vue/"):
                file = (assets / path[5:]).resolve()
                if file.is_relative_to(assets.resolve()) and file.is_file():
                    if version == "original-diagnostic" and file.name == "index-CXXNiQcN.js":
                        return route.fulfill(body=diagnostic_bundle(file.read_text()), content_type="text/javascript")
                    return route.fulfill(path=file)
            if flutter and path == "/offline/getReadConfig":
                return route.fulfill(status=503, body="offline")
            if path == "/reader/getReadConfig":
                return route.fulfill(json=dict(isSuccess=True, data='{"theme":3,"spacing":{"line":1}}', errorMsg=""))
            if path == "/reader/getBookshelf":
                return route.fulfill(json=dict(isSuccess=False, errorMsg="还没有添加小说"))
            if path == "/image":
                pictures.append(parse_qs(url.query))
            if path in ("/cover", "/image"):
                return route.fulfill(content_type="image/svg+xml", body=(
                    '<svg xmlns="http://www.w3.org/2000/svg" width="90" height="126">'
                    '<rect width="90" height="126" fill="#356088"/></svg>'))
            if path in responses:
                if path in ("/getChapterList", "/getBookContent"):
                    assert parse_qs(url.query)["url"] == [active_book["bookUrl"]]
                requests.append([request.method, path])
                if request.method == "POST":
                    writes.append([path, json.loads(request.post_data)])
                if reject_source and path in ("/saveBookSource", "/saveRssSource"):
                    return route.fulfill(json=dict(isSuccess=False, errorMsg="拒绝保存草稿"))
                if reject_chapter and path == "/getBookContent":
                    return route.fulfill(json=dict(isSuccess=False, errorMsg="正文暂不可用"))
                if reject_preview and path == "/saveBook":
                    return route.fulfill(json=dict(isSuccess=False, errorMsg="试读保存失败"))
                return route.fulfill(json=dict(isSuccess=True, data=responses[path], errorMsg=""))
        errors.append("Unexpected request " + request.url)
        route.abort()

    page = browser.new_page(viewport={"width": 1366, "height": 900}, locale="zh-CN",
                            timezone_id="Asia/Shanghai", service_workers="block")
    if flutter:
        page.context.grant_permissions(["clipboard-read", "clipboard-write"], origin=base)
    page.route("**/*", serve)
    commands = []
    sessions = []
    def socket(ws):
        if ws.url in ("ws://127.0.0.1:1123/bookSourceDebug", "ws://127.0.0.1:1123/rssSourceDebug"):
            def debug(message):
                command = json.loads(message)
                commands.append([ws.url, command, writes[-1]])
                sessions.append(ws)
                ws.send("开始调试 " + command["key"])
                ws.send("调试结束 😀")
            ws.on_message(debug)
            return
        if ws.url != "ws://127.0.0.1:1123/searchBook":
            errors.append("Unexpected socket " + ws.url)
            return
        def search(message):
            assert json.loads(message) == {"key": found["name"]}, message
            if malformed_search:
                ws.send(json.dumps([found, {"name": "缺少地址"}], ensure_ascii=False))
                return
            ws.send(json.dumps([book, found], ensure_ascii=False))
        ws.on_message(search)
    frames = dict(sent=[], received=[])
    page.on("websocket", lambda ws: watch_frames(ws, **frames))
    page.route_web_socket("**/*", socket)
    page.on("pageerror", lambda error: errors.append(error.stack or str(error)))
    page.set_default_timeout(10000)

    def type_field(value, *, replace=False):
        field = page.locator("input:focus, textarea:focus").first
        field.wait_for(state="attached")
        # Flutter replaces the semantics input with its editing host on focus.
        page.wait_for_timeout(250)
        if replace:
            # Select and replace on the final focused host, after Flutter has moved the caret.
            field.fill(value)
        else:
            page.keyboard.insert_text(value)
        expect(field).to_have_value(value)

    def check_endpoint_prompt():
        def open_prompt():
            if flutter:
                page.mouse.click(110, 317)
            else:
                page.locator(".setting-connect").click()
            expect(prompt).to_be_visible()
            expect(field).to_have_value("")
            expect(field).to_have_attribute("placeholder", base + "/")

        prompt = page.get_by_role("dialog")
        field = page.locator("input:focus")
        # Flutter also announces a live error. Inspect the field's visible message.
        invalid = prompt.get_by_text("输入的格式不对", exact=True)
        if flutter:
            invalid = invalid.and_(page.locator("flt-semantics > span"))
        before = requests.count(["GET", "/getReadConfig"])
        open_prompt()
        page.wait_for_timeout(400)
        box = field.bounding_box()
        assert box
        endpoint_bounds[version] = box
        expected = endpoint_bounds["original-diagnostic"]
        assert all(abs(box[key] - expected[key]) < 0.25 for key in box), (version, expected, box)
        page.screenshot(path=out / f"{version}-endpoint.png", caret="hide")
        for label in ["取消", "确定", "Close this dialog"]:
            page.keyboard.press("Tab")
            expect(page.get_by_role("button", name=label, exact=True)).to_be_focused()
        page.keyboard.press("Tab")
        expect(field).to_have_value("")
        page.keyboard.press("Enter")
        expect(invalid).to_be_visible()
        type_field("file:///rejected")
        page.keyboard.press("Enter")
        expect(invalid).to_be_visible()
        page.screenshot(path=out / f"{version}-endpoint-invalid.png", caret="hide")
        type_field(base + "/reader/", replace=True)
        expect(invalid).to_have_count(0)
        assert requests.count(["GET", "/getReadConfig"]) == before
        assert page.evaluate("localStorage.getItem('remoteUrl')") is None
        if flutter:
            # A late validation response cannot switch servers after dismissal.
            delayed = []
            check = base + "/pending/getReadConfig"
            page.route(check, lambda route: delayed.append(route))
            type_field(base + "/pending/", replace=True)
            with page.expect_request(check):
                page.keyboard.press("Enter")
            expect(prompt.get_by_role("button", name="校验中……", exact=True)).to_be_disabled()
            page.keyboard.press("Escape")
            expect(prompt).to_have_count(0)
            assert len(delayed) == 1
            delayed.pop().fulfill(json=dict(isSuccess=True, errorMsg="", data="{}"))
            page.unroute(check)
            page.wait_for_timeout(300)
            assert page.evaluate("localStorage.getItem('remoteUrl')") is None
            open_prompt()
        print(version, "connection prompt focus, keyboard order and URL validation matched")

    def check_source_controls():
        editor = page.locator("textarea:focus").first

        def check_tab_order(name):
            # Tab visits only the selected tab. Arrow keys change selection,
            # wrap around the strip and keep the new tab focused.
            basic = page.get_by_role("tab", name="基础", exact=True)
            expect(basic).to_be_visible()

            def check_field(key, field):
                box = field.bounding_box()
                assert box, key
                source_field_bounds[name, key, version] = box
                expected = source_field_bounds[name, key, "original-diagnostic"]
                assert all(abs(box[k] - expected[k]) <= 0.25 for k in expected), (name, key, expected, box)

            fields = page.locator("flt-semantics textarea" if flutter else "#source-edit textarea:visible")
            check_field("url", fields.first)
            if name == "rssSource":
                # The two-line sort URL placeholder must not collapse its newline.
                check_field("sortUrl", fields.nth(5))
                assert fields.nth(5).bounding_box()["height"] == 52
            for label in ["趣读", "书源", "订阅源"]:
                page.keyboard.press("Tab")
                expect(page.get_by_role("link", name=label, exact=True)).to_be_focused()
            page.keyboard.press("Tab")
            expect(page.get_by_role("button", name=re.compile("^切换[浅深]色模式$"))).to_be_focused()
            page.keyboard.press("Tab")
            if name == "bookSource":
                first = (page.get_by_role("button", name=re.compile("^源类型 "))
                         if flutter else page.get_by_role("combobox").first)
                expect(first).to_be_focused()
                page.keyboard.press("Tab")
            expect(editor).to_be_visible()
            basic.click()
            expect(basic).to_be_focused()
            page.keyboard.press("Tab")
            expect(page.get_by_role("button", name="推送源", exact=True)).to_be_focused()
            page.keyboard.press("Shift+Tab")
            expect(basic).to_be_focused()
            second = "搜索" if name == "bookSource" else "列表"
            previous = basic
            for arrow, label in [("ArrowRight", second), ("ArrowLeft", "基础"), ("ArrowUp", "其他"), ("ArrowDown", "基础")]:
                page.keyboard.press(arrow)
                selected = page.get_by_role("tab", name=label, exact=True)
                expect(selected).to_be_focused()
                expect(selected).to_have_attribute("aria-selected", "true")
                expect(selected).to_have_js_property("tabIndex", 0)
                expect(previous).to_have_attribute("aria-selected", "false")
                expect(previous).to_have_js_property("tabIndex", -1)
                if label == "其他":
                    # The increase/decrease buttons are not additional Tab stops.
                    page.keyboard.press("Shift+Tab")
                    number = page.locator("input:focus")
                    expect(number).to_be_visible()
                    check_field("customOrder", number)
                    for keypress, expected in [("ArrowUp", "1"), ("ArrowUp", "2"), ("ArrowDown", "1")]:
                        page.keyboard.press(keypress)
                        expect(number).to_have_value(expected)
                    page.keyboard.press("Tab")
                    expect(selected).to_be_focused()
                    print(version, name, "sort order keyboard steps matched")
                previous = selected
            print(version, name, "source tab order and arrow navigation matched")

        def check_toolbar(name):
            night = name == "rssSource"
            toggle = page.get_by_role("button", name=re.compile("^切换[浅深]色模式$"))
            switch = page.evaluate("localStorage.funread_web_dark === '1'") != night

            def switch_theme(dark):
                # This editor may have inherited the alternate endpoint from
                # the connection dialog. A theme write must follow it.
                endpoint = page.evaluate("localStorage.getItem('remoteUrl')") or base + "/"
                assert endpoint in (base + "/", base + "/reader/"), endpoint
                path = urlsplit(endpoint).path + "saveReadConfig"
                if path == "/reader/saveReadConfig":
                    responses[path] = ""
                try:
                    with page.expect_response(base + path) as saved:
                        toggle.click()
                    request = saved.value.request
                    assert request.method == "POST" and (request.post_data_json["theme"] == 6) == dark
                    assert page.evaluate("localStorage.funread_web_dark") == ("1" if dark else "0")
                finally:
                    if path == "/reader/saveReadConfig":
                        del responses[path]

            if switch:
                switch_theme(night)
            expect(toggle).to_have_accessible_name("切换浅色模式" if night else "切换深色模式")
            page.get_by_role("tab", name="基础", exact=True).click()
            page.mouse.move(15, 8)
            # The packaged glyphs must retain their original view boxes and
            # paths as well as the button positions in the accessibility tree.
            icons = page.locator(".system-button > svg" if flutter else ".menu > button svg")
            expect(icons).to_have_count(10)
            geometry = icons.evaluate_all("""nodes => nodes.map(icon => {
                const box = icon.getBoundingClientRect();
                const view = icon.viewBox.baseVal;
                return [box.x, box.y, box.width, box.height, view.width, view.height,
                    ...[...icon.querySelectorAll('path')].map(path => path.getTotalLength())];
            }).sort((a, b) => a[1] - b[1])""")
            source_field_bounds[name, "toolbar-icons", version] = geometry
            for actual, expected in zip(geometry, source_field_bounds[name, "toolbar-icons", "original-diagnostic"]):
                assert actual[2:4] == [14, 14] and len(actual) == len(expected) > 6, actual
                assert all(abs(a - b) <= 0.25 for a, b in zip(actual, expected)), (name, actual, expected)
            blue, light, outline, danger = (("5e8bff", "1e2845", "9cb9ff", "854040") if night
                                             else ("105ffa", "e8f0ff", "70a0ff", "fab6b6"))
            active = "4873e6" if night else "0d4cc9"
            red = "f78989" if night else "c45656"
            hover_blue = "7da2ff" if night else "4080ff"
            # Check both the edge and the fill. A plain button changes only
            # its border when pressed, while the other three change both.
            colors = {
                "推送源": (("bccfff" if night else "a0c0ff", light), (blue, light)),
                "清空表单": (("f56c6c",) * 2, (red,) * 2),
                "调试源": ((blue,) * 2, (active,) * 2),
                "保存源": ((hover_blue,) * 2, (active,) * 2),
            }

            def button(label):
                return page.get_by_role("button", name=label, exact=True)

            def sample(label, xs, expected):
                box = button(label).bounding_box()
                assert box and box["width"] == 108 and box["height"] == 32, box
                strip = dict(x=int(box["x"]) - 4, y=int(box["y"]) + 12, width=16, height=1)
                # Wait for the focus outline or the 100 ms color transition.
                for _ in range(6):
                    image = Image.open(BytesIO(page.screenshot(clip=strip))).convert("RGB")
                    actual = tuple(bytes(image.getpixel((x + 4, 0))).hex() for x in xs)
                    if actual == expected:
                        return
                raise AssertionError((name, label, expected, actual))

            for label in ["推送源", "拉取源", "生成源", "编辑源", "清空表单", "撤销操作", "清除历史", "调试源", "保存源", "快捷键"]:
                page.keyboard.press("Tab")
                expect(button(label)).to_be_focused()
                if label in colors:
                    sample(label, (-3, -2), (danger if label.startswith("清") else outline,) * 2)

            before = len(writes), len(commands)
            current_tab = page.get_by_role("tab", selected=True).all_text_contents()
            for label, (hover, pressed) in colors.items():
                button(label).hover()
                sample(label, (0, 7), hover)
                page.mouse.down()
                try:
                    sample(label, (0, 7), pressed)
                finally:
                    page.mouse.move(15, 8)
                    page.mouse.up()
            assert (len(writes), len(commands)) == before
            assert page.get_by_role("tab", selected=True).all_text_contents() == current_tab
            # The ten buttons wrap and shrink to content width in a narrow editor.
            page.set_viewport_size({"width": 390, "height": 900})
            expect(button("推送源")).to_have_css("width", "94px")
            for label, x, width in [("推送源", 46, 94), ("清空表单", 134, 108), ("调试源", 155, 94),
                                    ("保存源", 257, 94), ("快捷键", 148, 94)]:
                box = button(label).bounding_box()
                assert box and (box["x"], box["width"], box["height"]) == (x, width, 32), (label, box)
            page.set_viewport_size({"width": 1366, "height": 900})
            expect(button("推送源")).to_have_css("width", "108px")
            if switch:
                switch_theme(not night)
            print(version, name, "toolbar keyboard focus, hover and press matched")

        def resize_selection(value):
            page.keyboard.press("Control+a")
            for width in (900, 1366):
                page.set_viewport_size({"width": width, "height": 900})
                # Wait for the source column to move above or beside the JSON editor.
                page.wait_for_function("""width => {
                    const field = document.activeElement;
                    return field.tagName === "TEXTAREA" &&
                        (field.getBoundingClientRect().width > width / 2) === (width <= 900);
                }""", arg=width)
                expect(editor).to_have_value(value)
                expect(editor).to_have_js_property("selectionStart", 0)
                expect(editor).to_have_js_property("selectionEnd", len(value))

        def generated_source(name, key, index):
            page.get_by_role("button", name="生成源", exact=True).click()
            expect(page.get_by_role("tab", name="编辑源", exact=True)).to_have_attribute("aria-selected", "true")
            # Returning from a stacked editor must clear its vertical scroll
            # offset in the browser's hit-test layer as well as on the canvas.
            output = page.locator("flt-semantics textarea").last if flutter else page.locator("#source-json")
            box = output.bounding_box()
            assert box and abs(box["x"] - 747) <= 1 and abs(box["y"] - 93) <= 1, box
            assert abs(box["width"] - 599) <= 1 and abs(box["height"] - 790) <= 1, box
            assert output.evaluate("field => document.elementFromPoint(860, 175) === field")
            page.mouse.click(860, 175)
            expect(editor).to_have_value(re.compile(f'"{key}": {index}'))
            generated = editor.input_value()
            source = json.loads(generated)
            assert source[key] == index, generated
            assert source["customOrder"] == 1, generated
            assert source["bookSourceUrl" if name == "bookSource" else "sourceUrl"] == "跨屏编辑", generated
            return generated

        for name, title, key in [("bookSource", "书源管理", "bookSourceType"),
                                 ("rssSource", "订阅源管理", "articleStyle")]:
            page.goto("about:blank")
            page.goto(base + ("/flutter/#/" if flutter else "/vue/index.html#/") + name)
            expect(page).to_have_title(title)
            check_tab_order(name)
            check_toolbar(name)
            page.locator("flt-semantics textarea" if flutter else "#source-edit textarea:visible").first.click()
            type_field("跨屏编辑", replace=True)
            resize_selection("跨屏编辑")
            if name == "rssSource":
                page.get_by_role("tab", name="其他", exact=True).click()
            control = (page.get_by_role("button", name=re.compile(r"^(源类型|列表样式) "))
                       if flutter else page.locator("#source-edit .el-select__wrapper:visible"))
            role = "menuitemradio" if flutter else "option"
            option = page.get_by_role(role, name="音频" if name == "bookSource" else "大图", exact=True)
            # An unselected menu starts before the first option. Escape cancels a pending change.
            for keys in [("ArrowDown", "ArrowDown", "Enter"), ("ArrowUp", "Escape")]:
                control.click()
                expect(option).to_be_visible()
                for keypress in keys:
                    page.keyboard.press(keypress)
                expect(option).to_be_hidden()
            resize_selection(generated_source(name, key, 1))
            control.click()
            expect(option).to_be_visible()
            expect(option).to_have_attribute("aria-checked" if flutter else "aria-selected", "true")
            third = page.get_by_role(role, name="图片" if name == "bookSource" else "双列", exact=True)
            third.click(trial=True)
            box = third.bounding_box()
            assert box and abs(box["y"] - 222) <= 1 and abs(box["height"] - 34) <= 1, box
            page.mouse.click(220, 235)
            expect(option).to_be_hidden()
            generated_source(name, key, 2)
            page.set_viewport_size({"width": 1366, "height": 235})
            control.click()
            option.click(trial=True)
            box = option.bounding_box()
            assert box and abs(box["x"] - 627) <= 1, box
            page.keyboard.press("Escape")
            expect(option).to_be_hidden()
            page.set_viewport_size({"width": 1366, "height": 900})
            print(version, name, "source layout, selection and dropdown matched")

    def check_editor_history():
        # The editor reports damaged bindings as soon as it opens, without
        # needing a keystroke or a visit to the shortcut dialog.
        previous = page.evaluate("""() => {
            const saved = localStorage.getItem('funread_web_hotkeys')
            localStorage.setItem('funread_web_hotkeys', '{broken')
            return saved
        }""")
        page.goto("about:blank")
        routes = base + ("/flutter/#/" if flutter else "/vue/index.html#/")
        page.goto(routes + "bookSource")
        expect(page).to_have_title("书源管理")
        page.wait_for_function("""() => [...document.querySelectorAll('flt-semantics, .el-message')]
            .some(n => [n.textContent, n.getAttribute('aria-label')].join(' ').includes('快捷键配置错误'))""")
        assert page.evaluate("localStorage.getItem('funread_web_hotkeys')") is None
        if previous is not None:
            page.evaluate("saved => localStorage.setItem('funread_web_hotkeys', saved)", previous)
        print(version, "broken shortcut settings reported and removed")
        debug = page.get_by_role("tab", name="调试源", exact=True)
        debug.click()
        expect(debug).to_have_attribute("aria-selected", "true")
        keyword = (page.get_by_role("textbox", name="搜索书名、作者", exact=True)
                   if flutter else page.get_by_placeholder("搜索书名、作者"))
        keyword.click()
        type_field("纸上春风")

        def check_mode(book_mode):
            expect(page).to_have_url(routes + ("bookSource" if book_mode else "rssSource"))
            expect(page).to_have_title("书源管理" if book_mode else "订阅源管理")
            expect(debug).to_have_attribute("aria-selected", "true")
            if book_mode:
                page.mouse.click(860, 109)
                expect(page.locator("input:focus").first).to_have_value("纸上春风")

        for book_mode in [False, True]:
            label = "书源" if book_mode else "订阅源"
            checked_link(page, label, "#/bookSource" if book_mode else "#/rssSource").click()
            check_mode(book_mode)
        length = page.evaluate("history.length")
        for move in [page.go_back, page.go_forward]:
            for book_mode in [False, True]:
                move(wait_until="commit")
                check_mode(book_mode)
                assert page.evaluate("history.length") == length
        for book_mode in [False, True]:
            label = "书源" if book_mode else "订阅源"
            link = checked_link(page, label, "#/bookSource" if book_mode else "#/rssSource")
            link.focus()
            expect(link).to_be_focused()
            page.keyboard.press("Enter")
            check_mode(book_mode)
        print(version, "editor back, forward and debug keyword matched")

    def check_shortcut_chords():
        def button(label):
            if flutter:
                return page.get_by_role("button", name=label, exact=True)
            group = ".menu" if label == "快捷键" else ".el-dialog:visible"
            return page.locator(group + " button").filter(has_text=label)

        button("快捷键").click()
        edit = button("编辑")
        expect(edit).to_have_count(9)
        save = button("保存")
        keys = [("Shift", "Control", "g"), ("Numpad1",), ("NumpadEnter",), ("a", "b")]
        for i, chord in enumerate(keys):
            edit.nth(i).click()
            expect(save).to_be_disabled()
            for key in chord:
                page.keyboard.down(key)
            for key in reversed(chord):
                page.keyboard.up(key)
            page.keyboard.press("Escape")
            expect(save).to_be_enabled()
        save.click()
        expect(edit).to_have_count(0)
        saved = page.evaluate("JSON.parse(localStorage.funread_web_hotkeys)")
        assert saved[:4] == [["⇧", "⌃", "G"], ["end"], ["enter"], ["A", "B"]], saved
        form = "flt-semantics textarea" if flutter else "#source-edit textarea:visible"
        page.locator(form).first.click()
        type_field("即刻生成", replace=True)
        page.get_by_role("tab", name="调试源", exact=True).click()
        page.mouse.click(860, 24)
        page.keyboard.press("NumpadEnter")
        expect(page.get_by_role("tab", name="编辑源", exact=True)).to_have_attribute("aria-selected", "true")
        page.mouse.click(865, 159)
        # Flutter can select the tab before its focused editing host receives the JSON.
        editor = page.locator("textarea:focus").first
        expect(editor).to_have_value(re.compile(r'"bookSourceUrl"\s*:\s*"即刻生成"'))
        generated = editor.input_value()
        assert json.loads(generated)["bookSourceUrl"] == "即刻生成", generated
        print(version, "shortcut chords and keypad source generation matched")

        # Temporarily visiting the shelf preserves the form and its independently
        # generated JSON. The new field value has not been generated or saved.
        page.locator(form).first.click()
        type_field("未保存地址", replace=True)
        checked_link(page, "趣读", "#/")
        if flutter:
            page.mouse.click(37, 26)
        else:
            page.locator(".brand-link").click()
        expect(page).to_have_title("书架")
        checked_link(page, "书源管理", "#/bookSource").click()
        expect(page).to_have_title("书源管理")
        page.locator(form).first.click()
        expect(page.locator("textarea:focus").first).to_have_value("未保存地址")
        page.mouse.click(865, 159)
        expect(page.locator("textarea:focus").first).to_have_value(generated)
        print(version, "source draft and generated JSON survived a shelf visit")

    def check_illustrated_reader():
        # One image placeholder, the indent and each UTF-16 code unit count.
        # Release the image only after the previously saved paragraph is visible.
        illustrated = dict(book, name="普通插图", bookUrl="file:///本地/插图集.epub", durChapterPos=18)
        body = '首段😀\n　　<img src="99" >\n一二三\n读到第四段\n' + "\n".join(f"测试段{i}。" for i in range(52))
        fixture = {
            "/getBookshelf": [illustrated], "/getReadConfig": '{"jumpDuration":0}',
            "/getChapterList": [dict(index=0, title="第一章", url="/one", bookUrl=illustrated["bookUrl"])],
            "/getBookContent": body,
        }
        image = BytesIO()
        Image.new("RGB", (540, 600), (203, 37, 55)).save(image, format="PNG")
        pending = []
        released = False

        def serve_illustrated(route):
            url = urlsplit(route.request.url)
            query = parse_qs(url.query)
            if url.path == "/image" and query.get("path") == ["badge.png"]:
                assert query == dict(path=["badge.png"], url=[illustrated["bookUrl"]], width=["24"]), query
                return route.fulfill(content_type="image/png", body=image.getvalue())
            if url.path == "/image":
                assert query == dict(path=["99"], url=[illustrated["bookUrl"]], width=["800"]), query
                if released:
                    return route.fulfill(content_type="image/png", body=image.getvalue())
                pending.append(route)
                return
            if url.path not in fixture:
                return route.fallback()
            if url.path in ("/getChapterList", "/getBookContent"):
                assert query["url"] == [illustrated["bookUrl"]], query
            return route.fulfill(json=dict(isSuccess=True, data=fixture[url.path], errorMsg=""))

        def expect_line(text, position):
            visible = """([text, position]) => {
                const recent = JSON.parse(localStorage.getItem('readingRecent'))
                if (sessionStorage.chapterPos !== String(position) || recent?.chapterPos !== position) return false
                return [...document.querySelectorAll('flt-semantics, div[data-chapterpos]')].some(e => {
                    const box = e.getBoundingClientRect()
                    return e.textContent === text && box.height > 0 && box.y <= 24 && box.bottom > 0
                })
            }"""
            reader.wait_for_function(visible, arg=[text, position])
            # Vue restores the scroll offset in requestAnimationFrame and
            # publishes progress via IntersectionObserver. Require the same
            # position after a paint before releasing an image or turning a page.
            reader.evaluate("() => new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done)))")
            assert reader.evaluate(visible, [text, position]), (version, text, position)

        reader = browser.new_page(viewport={"width": 1366, "height": 900}, locale="zh-CN", service_workers="block")
        reader.on("pageerror", lambda error: errors.append(error.stack or str(error)))
        reader.route("**/*", serve)
        reader.route(base + "/**", serve_illustrated)
        reader.route_web_socket("**/*", socket)
        try:
            reader.goto(base + ("/flutter/#/" if flutter else "/vue/index.html#/"))
            if flutter:
                reader.wait_for_function("""title => [...document.querySelectorAll('flt-semantics')]
                    .some(n => n.getBoundingClientRect().x > 280 &&
                        [n.textContent, n.getAttribute('aria-label')].some(s => s?.split('\\n')[0] === title))""",
                    arg=illustrated["name"])
                reader.mouse.click(470, 83)
            else:
                reader.locator(".book").filter(has_text=illustrated["name"]).click()
            expect_line("读到第四段", 18)
            for _ in range(100):
                if pending:
                    break
                reader.wait_for_timeout(50)
            assert len(pending) == 1, pending
            released = True
            pending.pop().fulfill(content_type="image/png", body=image.getvalue())
            reader.wait_for_function("""() => [...document.images].some(e => e.naturalWidth === 540 &&
                Math.abs(e.getBoundingClientRect().height - 600) < 1)""")
            expect_line("读到第四段", 18)
            for key, i, pos in [("ArrowDown", 15, 120), ("ArrowDown", 31, 232), ("ArrowDown", 35, 260),
                                ("ArrowUp", 20, 155), ("ArrowUp", 4, 48)]:
                reader.keyboard.press(key)
                expect_line(f"测试段{i}。", pos)
                if flutter and i == 15:
                    for width, height in [(390, 844), (1366, 900)]:
                        reader.set_viewport_size({"width": width, "height": height})
                        reader.wait_for_function("""width => [...document.images].some(e => e.naturalWidth === 540 &&
                            Math.abs(e.getBoundingClientRect().width - width) < 1)""", arg=min(540, width - 42))
                        expect_line("测试段15。", 120)
            print(version, "delayed illustration, UTF-16 progress and page turns matched")
            for visit in range(2):
                if visit:
                    reader.go_forward(wait_until="commit")
                    expect_line("测试段4。", 48)
                latest = f"更新第{visit + 1}次"
                fixture["/getBookshelf"] = [dict(illustrated, latestChapterTitle=latest)]
                with reader.expect_request(base + "/saveBookProgress") as saved:
                    reader.go_back(wait_until="commit")
                progress = json.loads(saved.value.post_data)
                assert progress["name"] == illustrated["name"] and progress["durChapterPos"] == 48, progress
                expect(reader).to_have_title("书架")
                reader.wait_for_function("""title => [...document.querySelectorAll('flt-semantics, .book')]
                    .some(n => [n.textContent, n.getAttribute('aria-label')].some(s => s?.includes(title)))""",
                    arg=latest)
            print(version, "chapter progress and shelf refresh after browser navigation matched")

            # The minimum text size exposes baseline padding in an HTML image host.
            fixture["/getReadConfig"] = '{"fontSize":12,"spacing":{"line":0.4}}'
            fixture["/getBookContent"] = '甲<img src="badge.png">乙'
            reader.evaluate("sessionStorage.chapterPos = '0'")
            reader.goto("about:blank")
            reader.goto(base + ("/flutter/#/chapter" if flutter else "/vue/index.html#/chapter"))
            badge = reader.locator('img[src*="badge.png"]')
            expect(badge).to_have_count(1)
            badge.wait_for(state="visible")
            reader.wait_for_function("""() => document.querySelector('img[src*="badge.png"]')?.naturalWidth === 540""")
            bounds = badge.bounding_box()
            assert bounds and abs(bounds["height"] - 12) < 0.1, bounds
            inline_bounds[version] = bounds
            expected = inline_bounds["original-diagnostic"]
            assert all(abs(bounds[key] - expected[key]) < 0.25 for key in bounds), (expected, bounds)
            print(version, "inline image bounds matched", bounds)
        finally:
            if sys.exc_info()[0] is not None and not reader.is_closed() and reader.url.startswith(base + "/"):
                state = reader.evaluate("""() => ({
                    position: sessionStorage.chapterPos, recent: localStorage.readingRecent, scroll: scrollY,
                    lines: [...document.querySelectorAll('flt-semantics, div[data-chapterpos]')]
                        .filter(e => e.textContent && e.textContent.length < 32)
                        .map(e => [e.textContent, e.getBoundingClientRect().y]),
                    images: [...document.images].map(e => [e.naturalWidth, e.getBoundingClientRect().toJSON()])
                })""")
                (out / f"{version}-illustrated.json").write_text(json.dumps(state, ensure_ascii=False, indent=2))
            reader.close()

    def check_pdf_reader():
        # Different page colors let us check the decoded, visible image as well
        # as session storage and the progress sent to the Android service.
        colors = [(207, 45, 55), (28, 124, 79), (56, 108, 209), (164, 71, 196)]
        images = {}
        for width, height in [(800, 1130), (640, 904)]:
            for number, color in enumerate(colors):
                data = BytesIO()
                Image.new("RGB", (width, height), color).save(data, format="PNG")
                images[width, number] = data.getvalue()

        def serve_pdf(route):
            url = urlsplit(route.request.url)
            query = parse_qs(url.query)
            if url.path == "/image":
                number = int(query["path"][0])
                assert 0 <= number < len(colors), query
                assert query == dict(path=[str(number)], url=[pdf["bookUrl"]], width=[str(image_width)]), query
                requested.add(number)
                return route.fulfill(content_type="image/png", body=images[image_width, number])
            if url.path not in fixture:
                return route.fallback()
            if url.path in ("/getChapterList", "/getBookContent"):
                assert query["url"] == [pdf["bookUrl"]], query
            if url.path == "/getBookContent":
                assert query["index"] == ["0"], query
            return route.fulfill(json=dict(isSuccess=True, data=fixture[url.path], errorMsg=""))

        def expect_page(number, position):
            reader.wait_for_function("""([number, pos, count, width]) => {
                const current = JSON.parse(localStorage.getItem('readingRecent'))
                const pages = [...document.images].filter(image => new URL(image.src, location.href).pathname === '/image')
                if (pages.length !== count || !pages.every(image => image.naturalWidth === width)) return false
                return current?.chapterIndex === 0 && current.chapterPos === pos &&
                    sessionStorage.chapterPos === String(pos) && pages.some(image => {
                        const area = image.getBoundingClientRect()
                        return area.width <= innerWidth && area.top <= innerHeight / 2 && area.bottom > innerHeight / 2 &&
                            new URL(image.src).searchParams.get('path') === String(number)
                    })
            }""", arg=[number, position, len(colors), image_width])
            size = reader.viewport_size
            point = dict(x=size["width"] // 2, y=size["height"] // 2, width=1, height=1)
            pixel = Image.open(BytesIO(reader.screenshot(clip=point))).convert("RGB").getpixel((0, 0))
            assert pixel == colors[number], (number, position, pixel)

        for heading, second, third in [(5, 7, 9), (0, 2, 4), (None, 7, 9), (None, 2, 4)]:
            image_width = 800
            pdf = dict(book, name="离线画册", author="", bookUrl="file:///本地/画 册.pdf",
                       durChapterTitle="分段_0", latestChapterTitle="分段_0", durChapterPos=second)
            row = dict(index=0, title="分段_0", url="pdf_0", bookUrl=pdf["bookUrl"])
            if heading is not None:
                row["pdfHeadingLength"] = heading
            requested = set()
            fixture = {
                "/getBookshelf": [pdf], "/getReadConfig": '{"jumpDuration":0}',
                "/getChapterList": [row],
                "/getBookContent": "\n".join(f'　　<img src="{i}" >' for i in range(len(colors))),
            }
            reader = browser.new_page(viewport={"width": 1366, "height": 900}, locale="zh-CN", service_workers="block")
            reader.on("pageerror", lambda error: errors.append(error.stack or str(error)))
            reader.route("**/*", serve)
            reader.route(base + "/**", serve_pdf)
            try:
                reader.goto(base + "/flutter/#/")
                reader.wait_for_function("""() => [...document.querySelectorAll('flt-semantics')]
                    .some(n => n.getBoundingClientRect().x > 280 &&
                        [n.textContent, n.getAttribute('aria-label')].some(s => s?.split('\\n')[0] === '离线画册'))""")
                reader.mouse.click(470, 83)
                expect(reader).to_have_title("离线画册 | 分段_0")
                expect_page(1, second)
                assert requested == set(range(len(colors))), requested
                with reader.expect_request(base + "/saveBookProgress") as saved:
                    reader.keyboard.press("ArrowDown")
                expect_page(2, third)
                progress = json.loads(saved.value.post_data)
                assert progress["name"] == pdf["name"] and progress["author"] == pdf["author"], progress
                assert progress["durChapterIndex"] == 0 and progress["durChapterTitle"] == "分段_0", progress
                assert progress["durChapterPos"] == third, progress
                reader.reload()
                expect_page(2, third)
                reader.set_viewport_size({"width": 390, "height": 844})
                expect_page(2, third)
                reader.keyboard.press("ArrowUp")
                expect_page(1, second)
                reader.keyboard.press("ArrowUp")
                expect_page(0, 0)
                if heading == 5:
                    # This desktop width changes the requested image size. The
                    # third page must stay centered once the fresh images decode.
                    reader.keyboard.press("ArrowDown")
                    expect_page(1, second)
                    reader.keyboard.press("ArrowDown")
                    expect_page(2, third)
                    image_width = 640
                    reader.set_viewport_size({"width": 780, "height": 1200})
                    expect_page(2, third)
                print("PDF image, progress and resume matched", heading, second, third)
            finally:
                reader.close()

    def wait_for_card(title):
        # InkWell merges all four book lines into one accessible name.
        page.wait_for_function(r"""title => [...document.querySelectorAll('flt-semantics')]
            .some(n => n.getBoundingClientRect().x > 280 &&
                [n.textContent, n.getAttribute('aria-label')].some(s => s?.split('\n')[0] === title))""", arg=title)

    def shelf_layouts():
        def check_details(layout):
            card = page.locator(".shelf-info" if flutter else ".book .info").first
            expect(card).to_be_visible()
            # The author shares a line with either count and date or search
            # categories. Keep the remaining two lines in the same positions.
            selectors = (".title,.author,.detail,.tag,.chapter" if flutter
                         else ".name,.author,.size,.date,.el-tag,.intro,.dur-chapter,.last-chapter")
            fields = card.evaluate("""(info, selectors) => Array.from(info.querySelectorAll(selectors), field => {
                const box = field.getBoundingClientRect()
                return [field.dataset.systemLabel ?? field.textContent.trim(), box.x, box.y, box.width, box.height]
            })""", selectors)
            assert len(fields) == 6, (version, layout, fields)
            source_field_bounds["shelf-info", layout, version] = fields
            for actual, expected in zip(fields, source_field_bounds["shelf-info", layout, "original-diagnostic"]):
                assert actual[0] == expected[0] and all(abs(a - b) <= 0.25 for a, b in zip(actual[1:], expected[1:])), (
                    version, layout, actual, expected)

        check_details("desktop")
        checked_link(page, "FunRead GitHub", "https://github.com/farfarfun-read/funread-android" if flutter else "https://github.com/farfarfun-read/funread-app")
        checked_link(page, "书源管理", "#/bookSource")
        checked_link(page, "订阅源", "#/rssSource")
        page.mouse.move(470, 83)
        page.wait_for_timeout(350)
        page.screenshot(path=out / f"{version}-shelf-hover.png")
        page.mouse.move(0, 0)
        for width in [390, 750]:
            page.set_viewport_size({"width": width, "height": 844})
            page.wait_for_timeout(400)
            check_details(width)
            page.screenshot(path=out / f"{version}-shelf-{width}.png")
        page.set_viewport_size({"width": 1366, "height": 900})
        page.wait_for_timeout(400)
        if flutter:
            page.mouse.click(117, 139)
            type_field(found["name"])
            page.keyboard.press("Enter")
            wait_for_card(found["name"])
            text = page.locator("flt-semantics").evaluate_all(
                "nodes => nodes.map(n => [n.textContent, n.getAttribute('aria-label')].join(' ')).join(' ')")
        else:
            field = page.locator(".search-input input")
            field.fill(found["name"])
            field.press("Enter")
            expect(page.locator(".book")).to_have_count(1)
            expect(page.locator(".book .name")).to_have_text(found["name"])
            text = page.locator(".book").inner_text()
        assert all(value in text for value in ["旅行", "纪实", found["intro"]]), text
        assert "第三分类" not in text and book["name"] not in text, text
        page.mouse.move(0, 0)
        page.wait_for_timeout(400)
        check_details("search")
        print(version, "shelf and search labels matched at desktop and mobile widths")
        page.screenshot(path=out / f"{version}-shelf-search.png", caret="hide")
        if flutter:
            page.mouse.click(117, 139)
            page.wait_for_timeout(250)
            page.keyboard.press("Control+a")
            page.keyboard.press("Backspace")
            wait_for_card(book["name"])
        else:
            field.fill("")
            expect(page.locator(".book .name")).to_have_text(book["name"])
        page.mouse.click(20, 400)
        page.mouse.move(0, 0)
        page.wait_for_timeout(300)

    def check_catalog_filter():
        page.mouse.click(910, 34)
        type_field("没有这一章", replace=True)
        missing = page.get_by_text("未找到匹配章节", exact=True)
        expect(missing).to_be_visible()
        box = missing.bounding_box()
        assert box and abs(box["y"] - 191) < 1, box
        type_field(" 第一 ", replace=True)
        expect(missing).to_be_hidden()
        page.mouse.click(1230, 300)
        expect(page.locator("input:focus")).to_have_count(0)
        page.wait_for_timeout(400)
        page.mouse.click(244, 32)
        expect(page.get_by_text("(1/1)", exact=True)).to_be_visible()
        page.wait_for_timeout(400)
        page.mouse.click(910, 34)
        expect(page.locator("input:focus").first).to_have_value(" 第一 ")
        page.wait_for_timeout(400)
        print(version, "catalog empty state and reopened query matched")

    def reader_menus():
        for label, suffix, token, y in [("目录", "catalog", "(1/1)", 32), ("设置", "settings", "无限加载", 91)]:
            if flutter:
                page.mouse.click(244, y)
                page.wait_for_function("""token => [...document.querySelectorAll('flt-semantics')]
                    .some(n => [n.textContent, n.getAttribute('aria-label')].join(' ').includes(token))""", arg=token)
            else:
                page.locator(".tool-bar .tool-icon").filter(has_text=label).click()
                expect(page.locator(".el-popover:visible").filter(has_text=token)).to_have_count(1)
            page.mouse.move(0, 0)
            page.wait_for_timeout(400)
            page.screenshot(path=out / f"{version}-chapter-{suffix}.png")
            if suffix == "catalog":
                check_catalog_filter()
            page.mouse.click(1230, 300)
            if not flutter:
                expect(page.locator(".el-popover:visible").filter(has_text=token)).to_have_count(0)
            page.wait_for_timeout(400)

        page.set_viewport_size({"width": 390, "height": 844})
        page.mouse.move(0, 0)
        page.wait_for_timeout(450)
        if not flutter and not page.locator(".tool-bar.bar-hidden").count():
            page.mouse.click(215, 371)
            page.wait_for_timeout(300)
        page.screenshot(path=out / f"{version}-chapter-mobile.png")
        page.mouse.click(215, 371)
        page.wait_for_timeout(350)
        page.screenshot(path=out / f"{version}-chapter-mobile-tools.png")
        page.mouse.click(117, 32)
        if flutter:
            expect(page.get_by_role("button", name="宋体", exact=True)).to_be_visible()
        else:
            expect(page.locator(".el-drawer:visible")).to_contain_text("正文字体")
        page.mouse.move(0, 0)
        page.wait_for_timeout(450)
        page.screenshot(path=out / f"{version}-chapter-mobile-settings.png")
        page.mouse.click(193, 105)
        page.wait_for_timeout(400)
        page.set_viewport_size({"width": 1366, "height": 900})
        page.wait_for_timeout(350)

    def reading_controls(original):
        # The width control moves its own popover. Apply it last, then undo it first.
        before = len(writes)
        with page.expect_response(base + "/saveReadConfig") as changed:
            for y in [245, 299, 353, 407, 515, 461]:
                page.mouse.click(605, y)
        updated = dict(original, fontSize=20, readWidth=880, jumpDuration=100,
                       spacing=dict(letter=.01, line=.9, paragraph=1.1))
        assert changed.value.request.post_data_json == updated
        with page.expect_response(base + "/saveReadConfig") as restored:
            page.mouse.click(383, 461)
            page.wait_for_timeout(100)
            for y in [245, 299, 353, 407, 515]:
                page.mouse.click(425, y)
        assert restored.value.request.post_data_json == original
        assert writes[before:] == [["/saveReadConfig", updated], ["/saveReadConfig", original]]
        before = len(writes)
        page.mouse.click(460, 193)
        type_field("离线字体")

        def download_font(url):
            page.get_by_role("button", name="保存", exact=True).click()
            page.get_by_role("button", name="网络下载", exact=True).click()
            type_field(url)
            page.get_by_role("button", name="确定", exact=True).click()

        download_font("file:///missing.ttf")
        page.wait_for_function("""() => [...document.querySelectorAll('flt-semantics')]
            .some(n => [n.textContent, n.getAttribute('aria-label')].join(' ').includes('请输入有效的 http/https 字体链接'))""")
        assert len(writes) == before, writes[before:]
        page.get_by_role("button", name="取消", exact=True).click()
        page.wait_for_timeout(350)
        with page.expect_request(base + "/saveReadConfig") as font:
            download_font(base + "/flutter/assets/fonts/ReaderIcons.ttf")
        assert font.value.post_data_json == dict(original, font=-1, customFontName="离线字体")
        with page.expect_request(base + "/saveReadConfig") as preset:
            page.get_by_role("button", name="宋体", exact=True).click()
        assert preset.value.post_data_json == dict(original, customFontName="离线字体")

    def source_help(name):
        if flutter:
            page.mouse.click(1020, 70)
            page.wait_for_function("""() => [...document.querySelectorAll('flt-semantics')]
                .some(n => [n.textContent, n.getAttribute('aria-label')].join(' ').includes('常用正则提示'))""")
        else:
            page.get_by_role("tab", name="帮助信息", exact=True).click()
            expect(page.locator(".tips-title")).to_have_text("常用正则提示")
            expect(page.locator(".help-links a")).to_have_count(11)
        for topic, label in [
            ("appHelp", "APP帮助文档"), ("ruleHelp", "书源制作教程"), ("jsHelp", "js变量和函数"),
            ("xpathHelp", "xpath语法教程"), ("regexHelp", "正则表达式教程"), ("txtTocRuleHelp", "txt目录正则说明"),
            ("debugHelp", "书源调试说明"), ("httpTTSHelp", "在线朗读规则"),
            ("webDavBookHelp", "WebDav书籍简明使用教程"), ("webDavHelp", "WebDav备份教程"),
        ]:
            checked_link(page, label, f"help/{topic}.html" if flutter else f"/help/#{topic}")
        checked_link(page, "正则表达式在线验证工具", "https://regexr-cn.com/")
        page.mouse.move(0, 0)
        page.wait_for_timeout(350)
        page.screenshot(path=out / f"{version}-{name}-help.png", caret="hide")
        # The link's hit area ends with the label. Hovering draws an accent
        # underline, including on the padding beside the icon and the text.
        first = page.get_by_role("link", name="APP帮助文档", exact=True)
        first.hover()
        page.wait_for_timeout(250)
        box = first.bounding_box()
        assert box
        line = Image.open(BytesIO(first.screenshot())).convert("RGB")
        for x in (1, line.width // 2, line.width - 2):
            assert line.getpixel((x, line.height - 1)) == (16, 95, 250), (version, name, x, box)
        page.mouse.move(0, 0)

        # At 280px both mode links wrap but remain reachable beside the theme button.
        page.set_viewport_size({"width": 280, "height": 900})
        page.wait_for_function("""() => document.querySelector('a[href="#/bookSource"]')
            ?.getBoundingClientRect().height > 30""")
        modes = [page.get_by_role("link", name=label, exact=True).bounding_box() for label in ("书源", "订阅源")]
        assert all(modes)
        source_link_bounds[name, version] = [box, *modes]
        for expected, current in zip(source_link_bounds[name, "original-diagnostic"], [box, *modes]):
            assert all(abs(current[key] - expected[key]) < 0.25 for key in current), (name, expected, current)
        page.set_viewport_size({"width": 1366, "height": 900})
        page.wait_for_function("""() => document.querySelector('a[href="#/bookSource"]')
            ?.getBoundingClientRect().height < 30""")

        if flutter:
            # Capture the real link action without opening a second browser or any public URL.
            page.evaluate("""() => {
                window.previousOpen = window.open
                window.helpLinks = []
                window.open = (url, target, features) => {
                    window.helpLinks.push([new URL(url, document.baseURI).href, target, features])
                    return null
                }
            }""")
            page.mouse.click(821, 113)
            page.wait_for_function("window.helpLinks.length === 1")
            assert page.evaluate("window.helpLinks") == [
                [base + "/flutter/help/appHelp.html", "_blank", "noopener,noreferrer"]]
            page.evaluate("() => { window.open = window.previousOpen; delete window.previousOpen }")
            page.mouse.click(776, 70)
        else:
            page.get_by_role("tab", name="编辑源", exact=True).click()
        page.wait_for_timeout(300)

    def check_shortcuts():
        def button(label):
            if flutter:
                return page.get_by_role("button", name=label, exact=True)
            if label == "快捷键":
                return page.locator(".menu button").filter(has_text=label)
            return page.locator(".el-dialog:visible button").filter(has_text=label)

        def stored():
            return page.evaluate("JSON.parse(localStorage.getItem('funread_web_hotkeys'))")

        button("快捷键").click()
        dialog = page.get_by_role("dialog")
        expect(dialog).to_have_accessible_name("快捷键设置")
        expect(dialog).to_have_attribute("aria-modal", "true")
        edit = button("编辑")
        expect(edit).to_have_count(9)
        edit.nth(2).click()
        save = button("保存")
        expect(save).to_be_disabled()
        page.keyboard.press("Control+g")
        expect(dialog).to_have_accessible_name(re.compile(r"^快捷键设置\s*/\s*录入中$"))
        page.wait_for_timeout(250)
        page.screenshot(path=out / f"{version}-hotkeys.png")
        # A narrow overlay wraps the shortcut keys and the action labels.
        # Switching back must leave the recording intact.
        for width in [390, 1366]:
            page.set_viewport_size({"width": width, "height": 900})
            page.wait_for_function("""width => document.querySelector('[role="dialog"][aria-modal="true"]')
                ?.getBoundingClientRect().width === width""", arg=width)
            expect(edit).to_have_count(9)
            expect(save).to_be_disabled()
            notice = page.locator('[flt-semantics-identifier="web-notice"]' if flutter else ".el-message").filter(
                has_text="按ESC键或者点击空白处结束录入")
            expect(notice).to_have_css("height", "52px" if width == 390 else "40px")
            # Wait for the existing slide-in transition to reach its final top.
            page.wait_for_function("node => Math.abs(node.getBoundingClientRect().top - 16) < 0.1",
                                   arg=notice.element_handle())
            rect = notice.bounding_box()
            source_field_bounds["hotkey-notice", width, version] = rect
            reference = source_field_bounds["hotkey-notice", width, "original-diagnostic"]
            assert rect and reference and all(abs(rect[k] - reference[k]) <= .25 for k in rect), (width, rect, reference)
            if width == 390:
                assert rect["width"] == 195
            boxes = [control.bounding_box() for control in (save, edit.first, edit.nth(2), edit.last)]
            source_field_bounds["hotkeys", width, version] = boxes
            expected = source_field_bounds["hotkeys", width, "original-diagnostic"]
            for before, after in zip(expected, boxes):
                assert before and after and all(abs(before[k] - after[k]) <= 0.25 for k in before), (width, before, after)
        page.keyboard.press("Escape")
        expect(dialog).to_have_accessible_name("快捷键设置")
        expect(save).to_be_enabled()
        save.click()
        expect(edit).to_have_count(0)
        expect(button("快捷键")).to_be_focused()
        saved = stored()
        assert saved == [[], [], ["⌃", "G"], [], [], [], [], [], []], saved
        button("快捷键").click()
        edit.nth(2).click()
        expect(save).to_be_disabled()
        page.keyboard.press("Alt+u")
        page.mouse.click(40, 140)
        expect(save).to_be_enabled()
        page.mouse.click(40, 140)
        expect(edit).to_have_count(0)
        assert stored() == saved
        page.wait_for_function("""() => ['BODY', 'FLUTTER-VIEW'].includes(document.activeElement.tagName)""")
        button("快捷键").click()
        expect(dialog).to_have_accessible_name("快捷键设置")
        expect(edit).to_have_count(9)
        page.keyboard.press("Escape")
        expect(edit).to_have_count(0)
        expect(button("快捷键")).to_be_focused()
        assert stored() == saved
        print(version, "shortcut dialog title, resize, save and cancellation matched")
        # A previous recording notice would shift the following push result down by one row.
        page.wait_for_function("""() => ![...document.querySelectorAll('flt-semantics, .el-message')]
            .some(n => [n.textContent, n.getAttribute('aria-label')].join(' ').includes('点击空白处结束录入'))""")
        page.wait_for_timeout(250)

    def check_push(name, first, second):
        endpoint = "/saveBookSources" if name == "bookSource" else "/saveRssSources"
        responses[endpoint] = [second]
        with page.expect_request(base + endpoint) as pushed:
            if flutter:
                page.get_by_role("button", name="推送源", exact=True).click()
            else:
                page.locator(".menu button").filter(has_text="推送源").click()
        assert pushed.value.post_data_json == [first, second]
        expect_partial_push(page)
        page.wait_for_timeout(350)
        if not flutter:
            expect(page.locator("#source-list .error .source-name")).to_have_text("离线雪😀")
        bounds = page.evaluate("""() => [...document.querySelectorAll('flt-semantics, .el-message')]
            .filter(n => [n.textContent, n.getAttribute('aria-label')].join(' ').includes('共计: 2 条'))
            .map(n => n.getBoundingClientRect().toJSON())""")
        assert any(0 < box["height"] <= 40 and box["width"] > 500 and box["bottom"] < 133 for box in bounds), bounds
        page.screenshot(path=out / f"{version}-{name}-push.png")
        # A lingering RSS result must never satisfy the following book-source check.
        page.wait_for_function("""() => ![...document.querySelectorAll('flt-semantics, .el-message')]
            .some(n => [n.textContent, n.getAttribute('aria-label')].join(' ').includes('共计: 2 条'))""")

    def retry_push(name, items):
        endpoint = "/saveBookSources" if name == "bookSource" else "/saveRssSources"
        for accepted, edge in [([], (245, 108, 108)), (items, (16, 95, 250))]:
            responses[endpoint] = accepted
            with page.expect_request(base + endpoint) as pushed:
                page.get_by_role("button", name="推送源", exact=True).click()
            assert pushed.value.post_data_json == items
            page.wait_for_function("""count => [...document.querySelectorAll('flt-semantics')]
                .some(n => [n.textContent, n.getAttribute('aria-label')].join(' ').includes('失败: ' + count + ' 条'))""",
                arg=len(items) - len(accepted))
            page.wait_for_timeout(300)
            screenshot = out / f"flutter-{name}-accepted-{len(accepted)}.png"
            page.screenshot(path=screenshot)
            assert Image.open(screenshot).convert("RGB").getpixel((1130, 190)) == edge

    def check_order(name, item):
        # The sort order comes from the selected source, not its position in the list.
        if flutter:
            page.mouse.click(442 if name == "bookSource" else 268, 70)
            plus = page.get_by_role("button", name="增大排序编号", exact=True)
            minus = page.get_by_role("button", name="减小排序编号", exact=True)
        else:
            page.locator("#source-edit").get_by_role("tab", name="其他", exact=True).click()
            control = page.locator("#source-edit .el-input-number:visible").last
            plus = control.locator(".el-input-number__increase")
            minus = control.locator(".el-input-number__decrease")
        plus.click()
        minus.click()
        plus.click()
        page.wait_for_timeout(250)
        page.screenshot(path=out / f"{version}-{name}-order.png")
        if flutter:
            page.get_by_role("button", name="生成源", exact=True).click()
            page.wait_for_timeout(300)
            page.mouse.click(860, 175)
            editor = page.locator("textarea:focus").first
        else:
            page.locator(".menu button").filter(has_text="生成源").click()
            editor = page.locator("#source-json")
        expect(editor).to_have_value(re.compile("https://second.invalid"))
        generated = json.loads(editor.input_value())
        assert generated == dict(item, customOrder=8), generated
        if flutter:
            page.mouse.click(933, 70)
            page.wait_for_timeout(250)

    def check_debug(name, item, key, *, enter=False, switched=False):
        book_mode = name == "bookSource"
        save = "/saveBookSource" if book_mode else "/saveRssSource"
        address = item["bookSourceUrl" if book_mode else "sourceUrl"]
        previous = len(commands)
        with page.expect_request(base + save) as saved:
            if enter:
                if flutter:
                    page.mouse.click(865, 110)
                    type_field(key)
                    page.keyboard.press("Enter")
                else:
                    page.locator("#debug-key").fill(key)
                    page.locator("#debug-key").press("Enter")
            elif flutter:
                page.get_by_role("button", name="调试源", exact=True).last.click()
            else:
                page.locator(".menu button").filter(has_text="调试源").click()
        assert saved.value.post_data_json == item, saved.value.post_data
        output = f"开始调试 {key}\n调试结束 😀\n"
        if flutter:
            page.wait_for_function("""value => [...document.querySelectorAll('flt-semantics, textarea')]
                .some(n => [n.textContent, n.value, n.getAttribute('aria-label')].includes(value))""", arg=output)
        else:
            expect(page.locator("#debug-text")).to_have_value(output)
            expect(page.locator("#debug-key")).to_have_count(int(book_mode))
        assert commands[previous:] == [[f"ws://127.0.0.1:1123/{name}Debug",
                                        dict(tag=address, key=key), [save, item]]], commands
        page.wait_for_function("""() => ![...document.querySelectorAll('flt-semantics, .el-message')]
            .some(n => [n.textContent, n.getAttribute('aria-label')].join(' ').includes('已成功保存到'))""")
        page.mouse.move(0, 0)
        page.wait_for_timeout(350)
        suffix = "-enter" if enter else "-switch" if switched else ""
        page.screenshot(path=out / f"{version}-{name}-debug{suffix}.png", caret="hide")
        if not enter:
            count = len(writes)
            if flutter:
                page.get_by_role("button", name="调试源", exact=True).last.click()
            else:
                page.locator(".menu button").filter(has_text="调试源").click()
            page.wait_for_timeout(300)
            assert len(writes) == count and len(commands) == previous + 1
        # Keep the old session open so that restarting or selecting a new source must replace it.
        if flutter and not switched:
            return
        sessions[-1].close(code=1000, reason="调试结束")
        page.wait_for_timeout(200)

    def capture(name, route):
        expect(page).to_have_url(base + "/vue/index.html#" + route)
        expect(page.locator(".el-loading-mask")).to_have_count(0)
        page.mouse.move(0, 0)
        page.evaluate("""async () => {
            await document.fonts.ready
            await Promise.all(Array.from(document.images, image => image.decode()))
            await new Promise(requestAnimationFrame)
            await Promise.allSettled(document.getAnimations()
                .filter(animation => Number.isFinite(animation.effect.getComputedTiming().endTime))
                .map(animation => animation.finished))
            await new Promise(requestAnimationFrame)
        }""")
        text = page.locator("#app").inner_text()
        assert text.strip()
        snapshots[name] = dict(title=page.title(), route=route, text=text)
        path = out / f"{version}-{name}.png"
        if name == "shelf":
            # Rounded borders can repaint after the loading layer leaves the compositor.
            previous = page.screenshot(animations="disabled", caret="hide")
            stable = 0
            for _ in range(8):
                page.wait_for_timeout(400)
                frame = page.screenshot(path=path, animations="disabled", caret="hide")
                stable = stable + 1 if frame == previous else 0
                if stable == 2:
                    return
                previous = frame
            raise AssertionError(f"{version} shelf did not settle")
        page.screenshot(path=path, animations="disabled", caret="hide")

    try:
        if flutter:
            page.set_default_timeout(30000)
            page.goto(base + "/flutter/#/chapter")
            wait_for_card(book["name"])
            expect(page).to_have_url(re.compile(re.escape(base) + r"/flutter/(?:#/)?$"))
            assert not writes and not any(path in ("/getChapterList", "/getBookContent") for _, path in requests)
            page.goto("about:blank")
            page.goto(base + "/flutter/#/")
            def frame(name, token):
                for _ in range(150):
                    labels = page.locator("flt-semantics, flt-semantics input, flt-semantics textarea").evaluate_all(
                        "nodes => nodes.map(n => [n.textContent, n.getAttribute('aria-label')].join(' ')).join(' ')")
                    if token in labels:
                        break
                    page.wait_for_timeout(100)
                assert token in labels, [token, labels, errors]
                page.wait_for_timeout(400)
                page.screenshot(path=out / f"flutter-{name}.png", animations="disabled", caret="hide")
                before = Image.open(out / f"original-diagnostic-{name}.png").convert("RGB")
                after = Image.open(out / f"flutter-{name}.png").convert("RGB")
                diff = ImageChops.difference(before, after)
                r, g, b = diff.split()
                changed = before.width * before.height - ImageChops.lighter(r, ImageChops.lighter(g, b)).histogram()[0]
                print(name, "Flutter changed pixels", changed, "bounds", diff.getbbox())
                # Sidebar, tag interiors, editor divider and active tab underlines.
                if name in ("shelf", "night", "bookSource", "rssSource"):
                    points = ([(1000, 48), (24, 88), (753, 88), (629, 455), (629, 575), (641, 561)] if name.endswith("Source")
                              else [(279, 10), (36, 139), (35, 220), (36, 310)])
                    if name == "rssSource":
                        # The category placeholder must display both lines of the example.
                        assert after.crop((99, 383, 201, 399)).convert("L").getextrema()[0] < 200
                    for point in points:
                        assert before.getpixel(point) == after.getpixel(point), (name, point, before.getpixel(point), after.getpixel(point))
                if name == "chapter":
                    for section, rect in [("paper", (8, 16, 205, 850)), ("content", (300, 275, 1000, 875)),
                                          ("tools", (217, 65, 225, 118)), ("arrows", (1093, 815, 1100, 852))]:
                        x, y, right, bottom = rect
                        patch = before.crop(rect)
                        def compare(dx, dy):
                            sample = after.crop((x + dx, y + dy, right + dx, bottom + dy))
                            channels = ImageChops.difference(patch, sample).split()
                            delta = ImageChops.lighter(channels[0], ImageChops.lighter(channels[1], channels[2]))
                            return delta.width * delta.height - delta.histogram()[0], delta.getextrema(), dx, dy
                        best = min(compare(dx, dy) for dx in range(-3, 4) for dy in range(-3, 4))
                        exact = compare(0, 0)
                        print(section, "exact", exact, "closest offset", best)
                        if exact[0]:
                            errors.append(f"{section} texture differs at {exact[0]} pixels")
                diff.save(out / f"flutter-{name}-diff.png")
                snapshots[name] = dict(title=page.title(), url=page.url, labels=labels, changed=changed)

            frame("shelf", book["name"])
            shelf_layouts()
            for theme in [6, 0]:
                with page.expect_request(base + "/saveReadConfig") as setting:
                    page.mouse.click(239, 55)
                page.mouse.move(0, 0)
                assert setting.value.post_data_json["theme"] == theme
                assert page.evaluate("localStorage.funread_web_dark") == ("1" if theme == 6 else "0")
                if theme == 6:
                    frame("night", book["name"])
            page.mouse.click(470, 83)
            frame("chapter", "第二段，甲😀乙𠮷。")
            assert page.url.endswith("#/chapter")
            assert page.evaluate("sessionStorage.getItem('bookUrl')") == book["bookUrl"]
            assert page.evaluate("JSON.parse(localStorage.readingRecent).chapterIndex") == 0
            reader_menus()
            with page.expect_request(base + "/saveBookProgress") as progress:
                page.go_back()
            actual = json.loads(progress.value.post_data)
            for field in ("name", "author", "durChapterIndex", "durChapterPos", "durChapterTitle"):
                assert actual[field] == book[field], actual
            responses["/getBookContent"] = ('甲<img src="inline.png">乙\n\n'
                '<img src="full.png">\n<img src="javascript:void(0)">')
            page.goto("about:blank")
            page.goto(base + "/flutter/#/chapter")
            for _ in range(120):
                if len(pictures) >= 2:
                    break
                page.wait_for_timeout(100)
            assert sorted(pictures, key=lambda row: row["path"]) == [
                {"path": ["full.png"], "url": [book["bookUrl"]], "width": ["800"]},
                {"path": ["inline.png"], "url": [book["bookUrl"]], "width": ["36"]},
            ], pictures
            page.goto("about:blank")
            responses["/getChapterList"].append(dict(index=1, title="第二章", url="/two", bookUrl=book["bookUrl"]))
            responses["/getReadConfig"] = json.dumps(dict(infiniteLoading=True, jumpDuration=0))
            responses["/getBookContent"] = "短章"
            responses["/getChapterList"].append(dict(index=2, title="第三章", url="/three", bookUrl=book["bookUrl"]))
            count = requests.count(["GET", "/getBookContent"])
            page.goto(base + "/flutter/#/chapter")
            page.wait_for_function("""() => [...document.querySelectorAll('flt-semantics')]
                .some(n => [n.textContent, n.getAttribute('aria-label')].join(' ').includes('第三章'))""")
            assert requests.count(["GET", "/getBookContent"]) == count + 3
            expect(page).to_have_title("离线山海 | 第一章")
            assert page.evaluate("JSON.parse(localStorage.readingRecent).chapterIndex") == 0
            assert page.evaluate("sessionStorage.chapterPos") == "0"
            page.goto("about:blank")
            responses["/getChapterList"].pop()
            responses["/getBookContent"] = "\n".join(f"长章{i}😀𠮷" for i in range(22))
            # On a cold navigation the document keeps its shelf title until the first chapter arrives.
            with page.expect_response(lambda r: "/getBookContent?" in r.url and "index=0" in r.url) as opened:
                page.goto(base + "/flutter/#/chapter")
            assert opened.value.ok
            expect(page).to_have_title("离线山海 | 第一章")
            # Both chapters have the same body. Wait for each copy to be laid out,
            # since the next page turn is clamped to the current scroll extent.
            last_line = page.get_by_text(responses["/getBookContent"].splitlines()[-1], exact=True)
            expect(last_line).to_have_count(1)
            with page.expect_response(base + "/saveBookProgress") as progress:
                with page.expect_request(lambda r: "/getBookContent?" in r.url and "index=1" in r.url):
                    page.keyboard.press("ArrowDown")
            expect(last_line).to_have_count(2)
            recent = "JSON.parse(localStorage.readingRecent)"
            first = page.evaluate(recent)
            assert first["chapterIndex"] == 0 and first["chapterPos"] > 0, first
            assert json.loads(progress.value.request.post_data)["durChapterPos"] == first["chapterPos"]
            ends = []
            pos = -1
            for line in responses["/getBookContent"].splitlines():
                pos += len(line.encode("utf-16-le")) // 2 + 1
                ends.append(pos)
            assert first["chapterPos"] in ends, first
            assert writes[-1][0] == "/saveBookProgress" and writes[-1][1]["durChapterIndex"] == 0
            # The first turn stops at the old bottom. The second leaves 100px of overlap.
            page.keyboard.press("ArrowDown")
            page.wait_for_function("""previous => {
                const current = JSON.parse(localStorage.readingRecent)
                return current.chapterIndex !== previous.chapterIndex || current.chapterPos > previous.chapterPos
            }""", arg=first)
            page.keyboard.press("ArrowDown")
            page.wait_for_function(recent + ".chapterIndex === 1")
            expect(page).to_have_title("离线山海 | 第二章")
            for y, index in [(213, 0), (273, 1)]:
                page.mouse.click(244, y)
                page.wait_for_timeout(1100)
                assert page.evaluate(recent + ".chapterIndex") == index
                if index == 0:
                    assert page.evaluate(recent + ".chapterPos") == 0
            for key, index in [("ArrowLeft", 0), ("ArrowRight", 1)]:
                with page.expect_request(base + "/saveBookProgress") as progress:
                    page.keyboard.press(key)
                saved = json.loads(progress.value.post_data)
                assert saved["durChapterIndex"] == index and saved["durChapterPos"] == 0, saved
                page.wait_for_timeout(250)
            # The last-chapter notice must leave both controls immediately clickable.
            page.mouse.click(1113, 875)
            page.wait_for_function("""() => [...document.querySelectorAll('flt-semantics')]
                .some(n => n.getBoundingClientRect().top < 60 &&
                  [n.textContent, n.getAttribute('aria-label')].join(' ').includes('本章是最后一章'))""")
            for y, index in [(833, 0), (875, 1)]:
                with page.expect_request(base + "/saveBookProgress") as progress:
                    page.mouse.click(1113, y)
                saved = json.loads(progress.value.post_data)
                assert saved["durChapterIndex"] == index and saved["durChapterPos"] == 0, saved
                expect(page).to_have_title("离线山海 | " + ("第一章" if index == 0 else "第二章"))
                page.wait_for_timeout(150)
            page.mouse.click(244, 91)
            page.wait_for_timeout(400)
            page.screenshot(path=out / "flutter-settings.png")
            with page.expect_response(base + "/saveReadConfig") as setting:
                page.get_by_role("button", name="宋体", exact=True).click()
            assert setting.value.request.post_data_json == dict(theme=0, font=1, fontSize=18, readWidth=800,
                infiniteLoading=True, customFontName="", jumpDuration=0, spacing=dict(paragraph=1, line=.8, letter=0))
            saves = sum(path == "/saveReadConfig" for path, _ in writes)
            with page.expect_request(base + "/saveReadConfig") as setting:
                page.get_by_role("button", name="关闭", exact=True).click()
                assert page.evaluate("""() => {
                    const fetch = window.fetch
                    let sent = false
                    window.fetch = (url, options) => {
                        if (String(url).endsWith('/saveReadConfig')) sent = options.keepalive === true
                        return fetch.call(window, url, options)
                    }
                    Object.defineProperty(document, 'hidden', {value: true, configurable: true})
                    document.dispatchEvent(new Event('visibilitychange'))
                    delete document.hidden
                    window.fetch = fetch
                    document.dispatchEvent(new Event('visibilitychange'))
                    return sent
                }""")
            assert setting.value.post_data_json["infiniteLoading"] is False
            page.wait_for_timeout(600)
            assert sum(path == "/saveReadConfig" for path, _ in writes) == saves + 1
            reading_controls(setting.value.post_data_json)
            page.mouse.click(1230, 300)
            page.wait_for_timeout(350)
            page.mouse.click(244, 33)
            page.wait_for_timeout(350)
            page.screenshot(path=out / "flutter-catalog.png")
            page.mouse.click(910, 34)
            type_field(" 第一 ")
            page.wait_for_function("""() => Array.from(document.querySelectorAll('flt-semantics'))
                .some(n => (n.getAttribute('aria-label') || n.textContent).includes('(1/2)'))""")
            with page.expect_request(base + "/saveBookProgress") as progress:
                # With just one match the chapter spans the entire row.
                page.mouse.click(900, 82)
            assert json.loads(progress.value.post_data)["durChapterIndex"] == 0
            page.set_viewport_size({"width": 390, "height": 844})
            page.wait_for_timeout(450)
            page.mouse.click(215, 371)
            page.wait_for_timeout(300)
            page.mouse.click(40, 32)
            page.wait_for_timeout(350)
            page.screenshot(path=out / "flutter-mobile-catalog.png")
            with page.expect_request(base + "/saveBookProgress") as progress:
                page.mouse.click(100, 121)
            assert json.loads(progress.value.post_data)["durChapterIndex"] == 1
            page.wait_for_timeout(400)
            page.mouse.click(117, 32)
            for label, theme in [("夜间", 6), ("主题1", 0)]:
                with page.expect_request(base + "/saveReadConfig") as setting:
                    page.get_by_role("button", name=label, exact=True).click()
                assert setting.value.post_data_json["theme"] == theme
                assert setting.value.post_data_json["font"] == 1
                assert setting.value.post_data_json["infiniteLoading"] is False
                assert page.evaluate("localStorage.funread_web_dark") == ("1" if theme == 6 else "0")
            page.mouse.click(193, 105)
            page.wait_for_timeout(350)
            with page.expect_request(base + "/saveBookProgress") as progress:
                page.mouse.click(60, 805)
            assert json.loads(progress.value.post_data)["durChapterIndex"] == 0
            expect(page).to_have_title("离线山海 | 第一章")
            page.wait_for_timeout(350)
            page.keyboard.press("ArrowDown")
            page.wait_for_function(recent + ".chapterPos > 0")
            saved = page.evaluate(recent)
            assert saved["chapterIndex"] == 0 and saved["chapterPos"] in ends, saved
            assert int(page.evaluate("sessionStorage.chapterPos")) == saved["chapterPos"]
            responses["/getReadConfig"] = json.dumps(setting.value.post_data_json)
            # A failed cold reopen must keep the last successful UTF-16 position.
            page.goto("about:blank")
            page.wait_for_timeout(250)
            reject_chapter = True
            before = len(writes)
            page.goto(base + "/flutter/#/chapter")
            retry = page.get_by_role("button", name="重试加载章节", exact=True)
            expect(retry).to_be_visible()
            page.screenshot(path=out / "flutter-chapter-retry.png")
            assert page.evaluate(recent) == saved
            assert len(writes) == before
            reject_chapter = False
            with page.expect_request(base + "/saveBookProgress") as progress:
                retry.click()
            resumed = json.loads(progress.value.post_data)
            assert resumed["durChapterIndex"] == 0 and resumed["durChapterPos"] == saved["chapterPos"], resumed
            page.wait_for_timeout(400)
            assert page.evaluate(recent) == saved
            page.screenshot(path=out / "flutter-chapter-resumed.png")
            page.goto("about:blank")
            page.set_viewport_size({"width": 1366, "height": 900})
            page.add_init_script("""if (location.protocol === 'http:' && !localStorage.getItem('funread_web_hotkeys'))
                localStorage.setItem('funread_web_hotkeys',
                JSON.stringify([[],[],['ctrl','g'],[],[],[],[],[],[]]))""")
            for name, title, y in [("bookSource", "书源管理", 169), ("rssSource", "订阅源管理", 118)]:
                page.goto("about:blank")
                page.goto(base + "/flutter/#/" + name)
                expect(page).to_have_title(title)
                page.wait_for_timeout(700)
                page.mouse.click(180, y)
                type_field("离线编辑测试")
                frame(name, title)
                assert page.url.endswith("#/" + name)
                source_help(name)
                if name == "bookSource":
                    check_shortcuts()
                page.keyboard.press("Control+g")
                page.wait_for_timeout(300)
                page.evaluate("navigator.clipboard.writeText('')")
                page.mouse.click(860, 175)
                editor = page.locator("textarea:focus").first
                editor.wait_for(state="attached")
                expect(editor).to_have_value(re.compile("离线编辑测试"))
                generated = editor.input_value()
                page.keyboard.press("Control+a")
                expect(editor).to_have_js_property("selectionStart", 0)
                expect(editor).to_have_js_property("selectionEnd", len(generated))
                page.keyboard.press("Control+c")
                clipboard = page.evaluate("navigator.clipboard.readText()")
                assert clipboard == generated, clipboard
                copied = json.loads(clipboard)
                prefix = "bookSource" if name == "bookSource" else "source"
                assert copied.get(prefix + "Url") == "离线编辑测试", copied
                item = {prefix + "Url": "https://fixture.invalid", prefix + "Name": "离线雪😀",
                        "header": " ", "customOrder": 7, "enabled": False}
                if name == "bookSource":
                    item.update(bookSourceType=0, ruleSearch={"name": "h2", "author": "  "})
                type_field(json.dumps(item, ensure_ascii=False), replace=True)
                page.mouse.click(684, 415)
                page.wait_for_timeout(300)
                with page.expect_request(base + ("/saveBookSource" if name == "bookSource" else "/saveRssSource")) as saved:
                    page.mouse.click(684, 615)
                assert saved.value.response().json()["isSuccess"]
                del item["header"]
                if name == "bookSource":
                    del item["ruleSearch"]["author"]
                assert saved.value.post_data_json == item, saved.value.post_data
                check_debug(name, item, "我的" if name == "bookSource" else "")
                if name == "bookSource":
                    check_debug(name, item, "春日", enter=True)
                page.mouse.click(933, 70)
                page.wait_for_timeout(350)
                second = dict(item, **{prefix + "Url": "https://second.invalid", prefix + "Name": "其他"})
                with page.expect_file_chooser() as choose:
                    page.get_by_role("button", name="打开", exact=True).click()
                choose.value.set_files(dict(name="fixture.json", mimeType="application/json",
                                            buffer=json.dumps([item, second], ensure_ascii=False).encode()))
                page.wait_for_timeout(400)
                history = page.evaluate("localStorage.getItem('history')")
                primary = page.get_by_role("checkbox", name="离线雪😀 https://fixture.invalid")
                other = page.get_by_role("checkbox", name="其他 https://second.invalid")
                primary.click()
                other.click()
                expect(primary).to_be_checked()
                expect(other).to_be_checked()
                edit = page.get_by_role("button", name="编辑 其他", exact=True)
                assert edit.bounding_box()["x"] >= other.bounding_box()["x"] + other.bounding_box()["width"] - 1
                edit.click()
                page.wait_for_timeout(300)
                page.mouse.click(180, y)
                address_field = page.locator("textarea:focus").first
                address_field.wait_for(state="attached")
                page.wait_for_timeout(250)
                expect(address_field).to_have_value("https://second.invalid")
                expect(primary).to_be_checked()
                expect(other).to_be_checked()
                assert page.evaluate("localStorage.getItem('history')") == history
                page.wait_for_timeout(250)
                page.screenshot(path=out / f"flutter-{name}-list.png")
                check_push(name, item, second)
                check_order(name, second)
                check_debug(name, dict(second, customOrder=8), "春日" if name == "bookSource" else "", switched=True)
                page.mouse.click(933, 70)
                page.wait_for_timeout(250)
                retry_push(name, [item, second])
                page.mouse.click(833, 109)
                type_field("离线雪")
                page.wait_for_function("""() => Array.from(document.querySelectorAll('flt-semantics'))
                    .some(n => (n.getAttribute('aria-label') || n.textContent).includes('匹配 1 条'))""")
                with page.expect_download() as exported:
                    page.get_by_role("button", name="导出", exact=True).click()
                assert exported.value.suggested_filename.startswith("BookSource_" if name == "bookSource" else "RssSource_")
                exported_rows = json.loads(exported.value.path().read_text())
                assert exported_rows == [item], exported_rows
                endpoint = "/deleteBookSources" if name == "bookSource" else "/deleteRssSources"
                with page.expect_request(base + endpoint, timeout=5000) as deleted:
                    page.get_by_role("button", name="删除", exact=True).click()
                assert deleted.value.post_data_json == [item]
                page.wait_for_timeout(300)
                for target in ["订阅源" if name == "bookSource" else "书源", "书源" if name == "bookSource" else "订阅源"]:
                    checked_link(page, target, "#/bookSource" if target == "书源" else "#/rssSource").click()
                    expect(page).to_have_title(target + "管理")
                    page.wait_for_timeout(450)
                page.mouse.click(833, 109)
                search_input = page.locator("input:focus").first
                expect(search_input).to_have_value("离线雪")
                page.keyboard.press("Control+a")
                page.keyboard.press("Backspace")
                expect(other).to_be_checked()
                with page.expect_download() as remaining:
                    page.get_by_role("button", name="导出", exact=True).click()
                assert json.loads(remaining.value.path().read_text()) == [second]
                before = len(writes)
                with page.expect_file_chooser() as choose:
                    page.get_by_role("button", name="打开", exact=True).click()
                choose.value.set_files(dict(name="incomplete.txt", mimeType="text/plain",
                                            buffer=json.dumps([item, {}]).encode()))
                page.wait_for_function("""() => [...document.querySelectorAll('flt-semantics')]
                    .some(n => [n.textContent, n.getAttribute('aria-label')].join(' ').includes('上传的源格式错误'))""")
                expect(other).to_be_checked()
                expect(primary).to_have_count(0)
                page.get_by_role("button", name="清空", exact=True).click()
                expect(other).to_have_count(0)
                expect(page.get_by_role("button", name="导出", exact=True)).to_be_disabled()
                endpoint = "/getBookSources" if name == "bookSource" else "/getRssSources"
                responses[endpoint] = [item, second]
                with page.expect_request(base + endpoint) as pulled:
                    page.get_by_role("button", name="拉取源", exact=True).click()
                assert pulled.value.method == "GET" and len(writes) == before
                expect(primary).not_to_be_checked()
                expect(other).not_to_be_checked()
                with page.expect_download() as all_rows:
                    page.get_by_role("button", name="导出", exact=True).click()
                assert json.loads(all_rows.value.path().read_text()) == [item, second]
                page.evaluate("localStorage.removeItem('tabName')")
            page.set_viewport_size({"width": 390, "height": 844})
            for name, title, y in [("bookSource", "书源管理", 169), ("rssSource", "订阅源管理", 118)]:
                page.goto("about:blank")
                page.goto(base + "/flutter/#/" + name)
                expect(page).to_have_title(title)
                page.wait_for_timeout(700)
                page.mouse.click(180, y)
                type_field("窄屏编辑")
                page.screenshot(path=out / f"flutter-{name}-mobile.png")
                page.keyboard.press("Control+g")
                page.mouse.move(5, 600)
                page.mouse.wheel(0, 1400)
                page.wait_for_timeout(500)
                page.screenshot(path=out / f"flutter-{name}-mobile-json.png")
                page.mouse.click(112, 235)
                editor = page.locator("textarea:focus").first
                expect(editor).to_have_value(re.compile("窄屏编辑"))
                key = "bookSourceUrl" if name == "bookSource" else "sourceUrl"
                assert json.loads(editor.input_value())[key] == "窄屏编辑"
            page.set_viewport_size({"width": 1366, "height": 900})
            responses["/getReadConfig"] = json.dumps(dict(theme=3, font=1, spacing=dict(line=1.2)))
            page.evaluate("localStorage.funread_web_dark = '1'")
            for name, title, theme in [("bookSource", "书源管理", 3), ("rssSource", "订阅源管理", 6)]:
                page.goto("about:blank")
                count = len(requests)
                page.goto(base + "/flutter/#/" + name)
                expect(page).to_have_title(title)
                page.wait_for_timeout(450)
                assert requests[count:] == [], requests[count:]
                with page.expect_response(base + "/saveReadConfig") as setting:
                    page.mouse.click(1334, 24)
                config = setting.value.request.post_data_json
                assert config["theme"] == theme and config["font"] == 1 and config["spacing"]["line"] == 1.2, config
                assert page.evaluate("localStorage.funread_web_dark") == ("1" if theme == 6 else "0")
                before = len(writes)
                page.get_by_role("button", name="保存源", exact=True).click()
                page.wait_for_function("""() => [...document.querySelectorAll('flt-semantics')]
                    .some(n => [n.textContent, n.getAttribute('aria-label')].join(' ').includes('请检查<必填>项是否全部填写'))""")
                assert len(writes) == before
                book_mode = name == "bookSource"
                prefix = "bookSource" if book_mode else "source"
                draft = {prefix + "Url": "https://draft.invalid", prefix + "Name": "未保存", "header": "   "}
                if book_mode:
                    draft["bookSourceType"] = 0
                y = 169 if book_mode else 118
                page.mouse.click(860, 175)
                type_field("{")
                page.mouse.click(180, y)
                page.wait_for_function("""() => [...document.querySelectorAll('flt-semantics')]
                    .some(n => [n.textContent, n.getAttribute('aria-label')].join(' ').includes('粘贴的源格式错误'))""")
                # Flutter can emit the warning before Chrome has replaced the editing host.
                editor = page.locator("textarea:focus").first
                editor.wait_for(state="attached")
                page.wait_for_timeout(250)
                expect(editor).to_have_value("")
                page.mouse.click(860, 175)
                expect(editor).to_have_value("{")
                type_field(json.dumps(draft, ensure_ascii=False), replace=True)
                page.mouse.click(180, y)
                page.wait_for_timeout(250)
                page.mouse.click(860, 175)
                expect(editor).to_have_value(json.dumps(draft, indent=4, ensure_ascii=False))
                page.mouse.click(684, 415)
                page.wait_for_timeout(250)
                page.mouse.click(180, y)
                expect(editor).to_have_value(draft[prefix + "Url"])
                draft[prefix + "Url"] += "/edited"
                type_field(draft[prefix + "Url"], replace=True)
                reject_source = True
                with page.expect_response(base + ("/saveBookSource" if book_mode else "/saveRssSource")) as rejected:
                    page.get_by_role("button", name="保存源", exact=True).click()
                reject_source = False
                assert rejected.value.request.post_data_json == {k: v for k, v in draft.items() if k != "header"}
                page.wait_for_function("""() => [...document.querySelectorAll('flt-semantics')]
                    .some(n => [n.textContent, n.getAttribute('aria-label')].join(' ').includes('拒绝保存草稿'))""")
                page.get_by_role("button", name="生成源", exact=True).click()
                page.mouse.click(860, 175)
                expect(editor).to_have_value(json.dumps(draft, indent=4, ensure_ascii=False))
                assert len(writes) == before + 1
                # A successful retry should still leave subsequent edits alone.
                endpoint = base + ("/saveBookSource" if book_mode else "/saveRssSource")
                page.evaluate("""endpoint => {
                    const fetch = window.fetch
                    const gate = new Promise(resolve => { window.finishSave = resolve })
                    window.fetch = async (url, options) => {
                        const response = await fetch.call(window, url, options)
                        if (String(url) === endpoint) {
                            window.fetch = fetch
                            await gate
                        }
                        return response
                    }
                }""", endpoint)
                with page.expect_response(endpoint) as retry:
                    page.get_by_role("button", name="保存源", exact=True).click()
                assert retry.value.json()["isSuccess"]
                assert retry.value.request.post_data_json == rejected.value.request.post_data_json
                expect(page.get_by_role("button", name="保存源", exact=True)).to_be_disabled()
                page.mouse.click(180, y)
                expect(editor).to_have_value(draft[prefix + "Url"])
                draft[prefix + "Url"] += "/newer"
                type_field(draft[prefix + "Url"], replace=True)
                page.evaluate("window.finishSave()")
                page.wait_for_function("""() => [...document.querySelectorAll('flt-semantics')]
                    .some(n => [n.textContent, n.getAttribute('aria-label')].join(' ').includes('已成功保存到'))""")
                page.get_by_role("button", name="生成源", exact=True).click()
                page.mouse.click(860, 175)
                expect(editor).to_have_value(json.dumps(draft, indent=4, ensure_ascii=False))
                assert len(writes) == before + 2
                for action in ["清空表单", "撤销操作", "生成源"]:
                    page.get_by_role("button", name=action, exact=True).click()
                page.mouse.click(860, 175)
                expect(editor).to_have_value(json.dumps(draft, indent=4, ensure_ascii=False))
                page.get_by_role("button", name="清除历史", exact=True).click()
                assert page.evaluate("JSON.parse(localStorage.history)") == {"new": [], "old": []}
                assert len(writes) == before + 2
            page.evaluate("localStorage.funread_web_dark = '0'")
            active_book = found
            responses["/getBookContent"] = "搜索试读正文"
            responses["/getReadConfig"] = "{}"
            responses["/getChapterList"] = [dict(index=0, title="第一章", url="/one", bookUrl=found["bookUrl"])]
            for keep in [False, True]:
                page.goto("about:blank")
                page.goto(base + "/flutter/#/")
                expect(page).to_have_title("书架")
                wait_for_card(book["name"])
                page.mouse.click(117, 139)
                type_field(found["name"])
                page.keyboard.press("Enter")
                wait_for_card(found["name"])
                with page.expect_request(base + "/saveBook") as added:
                    page.mouse.click(470, 83)
                assert added.value.post_data_json == found
                expect(page).to_have_title("在线雪原 | 第一章")
                if keep:
                    # A temporary book is already present on the device. Resume it after a fresh start.
                    responses["/getBookshelf"] = [{k: v for k, v in found.items() if k != "respondTime"}]
                    page.goto("about:blank")
                    with page.expect_response(base + "/getBookshelf"):
                        page.goto(base + "/flutter/#/")
                    wait_for_card(found["name"])
                    page.get_by_role("button", name=found["name"], exact=True).click()
                    expect(page).to_have_title("在线雪原 | 第一章")
                    assert page.evaluate("sessionStorage.isSeachBook") == "true"
                    assert sum(path == "/saveBook" for path, _ in writes) == 2
                    responses["/getBookshelf"] = [book]
                page.wait_for_timeout(350)
                page.mouse.click(244, 153)
                page.screenshot(path=out / "flutter-keep.png")
                with page.expect_request(base + ("/saveBookProgress" if keep else "/deleteBook")) as action:
                    page.get_by_role("button", name="确认" if keep else "否", exact=True).click()
                payload = json.loads(action.value.post_data)
                assert payload["name"] == found["name"] and payload["author"] == found["author"]
                if not keep:
                    assert payload["bookUrl"] == found["bookUrl"] and payload["isSeachBook"] is True
                expect(page).to_have_title("书架")
                assert page.evaluate("sessionStorage.getItem('isSeachBook')") is None
            assert len([entry for entry in writes if entry[0] == "/deleteBook"]) == 1
            # A removed recent book searches by name. A malformed batch must not expose partial cards.
            wait_for_card(book["name"])
            before = len(writes)
            malformed_search = True
            page.get_by_role("button", name=found["name"], exact=True).click()
            retry = page.get_by_role("button", name="后端数据错误 · 重新搜索", exact=True)
            expect(retry).to_be_visible()
            assert len(writes) == before
            malformed_search = False
            retry.click()
            wait_for_card(found["name"])
            # A rejected preview must retain the results and leave chapter history alone.
            recent = page.evaluate("localStorage.readingRecent")
            count = requests.count(["GET", "/getChapterList"])
            reject_preview = True
            with page.expect_response(base + "/saveBook") as rejected:
                page.mouse.click(470, 83)
            reject_preview = False
            assert rejected.value.request.post_data_json == found
            page.wait_for_function("""() => [...document.querySelectorAll('flt-semantics')]
                .some(n => [n.textContent, n.getAttribute('aria-label')].join(' ').includes('试读保存失败'))""")
            wait_for_card(found["name"])
            assert page.evaluate("localStorage.readingRecent") == recent
            assert requests.count(["GET", "/getChapterList"]) == count
            assert writes[before:] == [["/saveBook", found]]
            check_endpoint_prompt()
            for prefix in ("/offline", "/reader"):
                type_field(base + prefix, replace=True)
                with page.expect_response(base + prefix + "/getReadConfig") as checked:
                    page.keyboard.press("Enter")
                if prefix == "/offline":
                    assert checked.value.status == 503
                    page.wait_for_timeout(300)
                    assert page.evaluate("localStorage.getItem('remoteUrl')") is None
                    page.locator("input").filter(visible=True).last.focus()
                else:
                    assert checked.value.ok
                    page.wait_for_function("""() => [...document.querySelectorAll('flt-semantics')]
                        .some(n => n.textContent.includes('书架空空如也'))""")
                    assert page.evaluate("localStorage.remoteUrl") == base + "/reader/"
            check_source_controls()
            check_editor_history()
            check_shortcut_chords()
            check_illustrated_reader()
            check_pdf_reader()
            assert not errors, errors
            return snapshots
        if version == "original":
            for route in ["/", "/chapter", "/bookSource", "/rssSource"]:
                page.goto("about:blank")
                with page.expect_event("pageerror") as error:
                    page.goto(base + "/vue/index.html#" + route)
                assert "Cannot access 'Be' before initialization" in str(error.value)
                assert not page.locator("#app").inner_text() and not requests
                name = route[1:] or "shelf"
                page.screenshot(path=out / f"{version}-{name}.png")
                snapshots[name] = str(error.value)
            return snapshots
        page.goto(base + "/vue/index.html#/")
        item = page.locator(".book").filter(has_text=book["name"])
        expect(item).to_contain_text(book["author"])
        capture("shelf", "/")
        shelf_layouts()
        page.locator(".theme-toggle-btn").click()
        expect(page.locator(".index-wrapper.night")).to_be_visible()
        assert page.evaluate("localStorage.funread_web_dark") == "1"
        capture("night", "/")
        page.locator(".theme-toggle-btn").click()
        expect(page.locator(".index-wrapper.day")).to_be_visible()
        assert page.evaluate("localStorage.funread_web_dark") == "0"
        item.click()
        expect(page.get_by_text("第二段，甲😀乙𠮷。", exact=True)).to_be_visible()
        assert page.evaluate("sessionStorage.getItem('bookUrl')") == book["bookUrl"]
        capture("chapter", "/chapter")
        reader_menus()
        page.go_back()
        expect(page.locator(".recent-book")).to_contain_text(book["name"])
        page.locator('a[href$="/bookSource"]').click()
        for name, title in [("bookSource", "书源管理"), ("rssSource", "订阅源管理")]:
            expect(page.locator(".page-title")).to_have_text(title)
            field = page.locator("#source-edit textarea:visible").first
            field.fill("离线编辑测试")
            expect(field).to_have_value("离线编辑测试")
            capture(name, "/" + name)
            source_help(name)
            if name == "bookSource":
                check_shortcuts()
                page.locator('.mode-tab[href$="/rssSource"]').click()
        for name, prefix in [("rssSource", "source"), ("bookSource", "bookSource")]:
            if name == "bookSource":
                page.locator('.mode-tab[href$="/bookSource"]').click()
                expect(page.locator(".page-title")).to_have_text("书源管理")
            page.get_by_role("tab", name="编辑源", exact=True).click()
            source = {prefix + "Url": "https://fixture.invalid", prefix + "Name": "离线雪😀",
                      "customOrder": 7, "enabled": False}
            if name == "bookSource":
                source.update(bookSourceType=0, ruleSearch={"name": "h2"})
            page.locator("#source-json").fill(json.dumps(source, ensure_ascii=False))
            page.locator("#source-json").blur()
            page.locator(".menu button").filter(has_text="编辑源").click()
            check_debug(name, source, "我的" if name == "bookSource" else "")
            if name == "bookSource":
                check_debug(name, source, "春日", enter=True)
            page.get_by_role("tab", name="源列表", exact=True).click()
            second = dict(source, **{prefix + "Url": "https://second.invalid", prefix + "Name": "其他"})
            with page.expect_file_chooser() as choose:
                page.get_by_role("button", name="打开", exact=True).click()
            choose.value.set_files(dict(name="fixture.json", mimeType="application/json",
                                        buffer=json.dumps([source, second], ensure_ascii=False).encode()))
            rows = page.locator("#source-list .el-checkbox")
            expect(rows).to_have_count(2)
            if name == "bookSource":
                # Vue reuses the mounted selection when the second list contains the same URLs.
                expect(page.locator(".list-meta")).to_contain_text("已选 2 条")
                for row in rows.all():
                    row.locator(".source-name").click()
            expect(page.locator("#source-list .el-checkbox.is-checked")).to_have_count(0)
            for row in rows.all():
                row.locator(".source-name").click()
            expect(page.locator(".list-meta")).to_contain_text("已选 2 条")
            rows.last.locator("button").click()
            expect(page.locator(".list-meta")).to_contain_text("已选 2 条")
            expect(page.locator("#source-edit textarea:visible").first).to_have_value("https://second.invalid")
            page.wait_for_timeout(250)
            page.screenshot(path=out / f"{version}-{name}-list.png")
            check_push(name, source, second)
            if name == "bookSource":
                check_order(name, second)
        page.locator(".brand-link").click()
        expect(item).to_be_visible()
        if version == "current":
            # A cold hash entry must work without first mounting the shelf.
            for route, locator, expected in [
                ("chapter", ".chapter", "第二段，甲😀乙𠮷。"),
                ("bookSource", ".page-title", "书源管理"),
                ("rssSource", ".page-title", "订阅源管理"),
            ]:
                page.goto("about:blank")
                page.goto(base + "/vue/index.html#/" + route)
                expect(page.locator(locator)).to_contain_text(expected)
                page.screenshot(path=out / f"{version}-{route}-direct.png")
        check_source_controls()
        check_editor_history()
        check_shortcut_chords()
        check_illustrated_reader()
        page.goto("about:blank")
        page.goto(base + "/vue/index.html#/")
        expect(page.locator(".setting-connect")).to_contain_text("已连接")
        check_endpoint_prompt()
        with page.expect_response(base + "/reader/getBookshelf"):
            page.keyboard.press("Enter")
        assert page.evaluate("localStorage.remoteUrl") == base + "/reader/"
        assert not errors, errors
        return snapshots
    finally:
        failed = sys.exc_info()[0] is not None
        if failed or len(snapshots) != (4 if version == "original" else 5):
            try:
                page.screenshot(path=out / f"{version}-error.png")
                (out / f"{version}-semantics.txt").write_text(page.locator("flt-semantics, textarea").evaluate_all(
                    "nodes => nodes.map(n => [n.tagName,n === document.activeElement ? 'focused' : '',"
                    "n.getAttribute('aria-label'),n.value,n.textContent].join(' ')).join('\\n')"))
            except PlaywrightError as capture_error:
                # A stalled page can reject screenshots. Preserve the original
                # failure and still write the intercepted requests below.
                if not failed:
                    raise
                print(version, "error capture failed", capture_error, file=sys.stderr)
        (out / f"{version}.json").write_text(json.dumps(
            dict(url=page.url, pages=snapshots, requests=requests, writes=writes, commands=commands, frames=frames, images=pictures, errors=errors), ensure_ascii=False, indent=2))
        page.close()


def help_documents(browser):
    original = root / "original/android/app/src/main/assets/web/help"
    documents = sorted(file.stem for file in (original / "md").glob("*.md"))
    assert len(documents) == 16
    faults = []
    page = browser.new_page(viewport={"width": 1366, "height": 900}, service_workers="block", locale="zh-CN")
    page.on("pageerror", lambda error: faults.append(str(error)))

    def serve(route):
        url = route.request.url
        path = urlsplit(url).path
        if url == base + "/index.html":
            return route.fulfill(path=original.parent / "index.html")
        if url.startswith(base + "/help/"):
            file = (original / path.removeprefix("/help/")).resolve()
            if file.is_relative_to(original) and file.is_file():
                return route.fulfill(path=file)
        if url.startswith(base + "/flutter/"):
            file = flutter_asset(Path.cwd(), path)
            if file and (not path.startswith("/flutter/help/") or file.suffix in (".html", ".css")):
                return route.fulfill(path=file)
        faults.append(url)
        route.abort()

    page.route("**/*", serve)
    try:
        page.goto(base + "/index.html")
        page.get_by_role("link", name="帮助文档", exact=True).click()
        expect(page).to_have_url(base + "/help/index.html")
        page.wait_for_load_state("networkidle")
        assert page.locator("#mdviewer").inner_html() == ""
        page.screenshot(path=out / "original-help-index.png")
        page.goto(base + "/flutter/#/navigation")
        expect(page).to_have_title("趣读 · FunRead Web 服务")
        page.wait_for_function("""() => Array.from(document.querySelectorAll('flt-semantics'))
            .some(e => (e.textContent + ' ' + e.getAttribute('aria-label')).includes('帮助文档'))""")
        link = page.locator('flt-semantics[aria-label="帮助文档"]').or_(page.get_by_text("帮助文档", exact=True))
        box = link.first.bounding_box()
        assert box, "Missing help link"
        page.mouse.click(box["x"] + box["width"] / 2, box["y"] + box["height"] / 2)
        expect(page).to_have_url(base + "/flutter/help/index.html")
        expect(page.get_by_role("heading", level=1)).to_have_text("FunRead 帮助文档")
        assert page.locator("script").count() == 0
        links = page.locator("#mdviewer a")
        assert sorted(links.evaluate_all("nodes => nodes.map(n => n.getAttribute('href'))")) == [
            topic + ".html" for topic in documents]
        page.screenshot(path=out / "flutter-help-index.png")
        page.locator('a[href="appHelp.html"]').click()
        expect(page.get_by_role("heading", level=1).first).to_contain_text("趣读")
        page.go_back()
        expect(links).to_have_count(len(documents))
        for topic in documents:
            page.goto(base + "/help/index.html#" + topic)
            page.wait_for_function("document.querySelector('#mdviewer').childElementCount > 0", timeout=10000)
            expected = page.locator("#mdviewer").inner_html()
            page.goto(base + "/flutter/help/" + topic + ".html")
            expect(page).to_have_title("FunRead 帮助文档")
            assert page.locator("script").count() == 0
            actual = page.locator("#mdviewer").inner_html()
            assert actual == expected, (topic, len(expected), len(actual))
            assert not faults, faults
            print("Offline help HTML matched", topic)
    finally:
        page.close()


def check_navigation_links(page, flutter):
    project = "https://github.com/farfarfun-read/funread-android"
    for name, old, current in [
        ("网页书架", "vue/index.html", "#/"),
        ("书源管理", "vue/index.html#/bookSource", "#/bookSource"),
        ("订阅源管理", "vue/index.html#/rssSource", "#/rssSource"),
        ("WiFi 传书", "uploadBook/index.html", "#/uploadBook"),
        ("帮助文档", "help/index.html", "help/index.html"),
        ("FunRead GitHub", "https://github.com/farfarfun-read/funread-app", project),
        ("farfarfun", "https://github.com/farfarfun", "https://github.com/farfarfun"),
    ]:
        link = page.get_by_role("link", name=re.compile("^" + re.escape(name)))
        expect(link).to_have_attribute("href", current if flutter else old)
        page.keyboard.press("Tab")
        expect(link).to_be_focused()
    if flutter:
        # The semantic anchor and the Flutter tap must not both navigate.
        page.evaluate("""() => {
            window.opened = []
            window.open = (...args) => { window.opened.push(args); return null }
        }""")
        page.get_by_role("link", name="FunRead GitHub", exact=True).click()
        page.wait_for_function("window.opened.length > 0")
        assert page.evaluate("window.opened") == [[project, "_blank", "noopener,noreferrer"]]
        expect(page).to_have_url(base + "/flutter/#/navigation")
    print("Flutter" if flutter else "v1.3.1", "navigation destinations and keyboard order matched")


def upload(browser, flutter):
    version = "flutter" if flutter else "original"
    page = browser.new_page(viewport={"width": 1366, "height": 900}, locale="zh-CN", service_workers="block")
    page.set_default_timeout(12000)
    faults, requests = [], []
    page.on("pageerror", lambda error: faults.append(str(error)))
    page.add_init_script("""
        localStorage.setItem('remoteUrl', 'https://remote.invalid/');
        window.forms = [];
        window.fileClicks = 0;
        document.addEventListener('click', event => {
            if (event.target instanceof HTMLInputElement && event.target.type === 'file') window.fileClicks++;
        }, true);
        const send = XMLHttpRequest.prototype.send;
        XMLHttpRequest.prototype.send = function(body) {
            if (body instanceof FormData) {
                const file = body.get('fileData');
                window.forms.push([body.get('fileName'), file.name, file.size, Array.from(body.keys())]);
                if (window.holdUpload) {
                    window.holdUpload = false;
                    window.reportProgress = (loaded, total) => this.upload.dispatchEvent(
                        new ProgressEvent('progress', {loaded, total, lengthComputable: true}));
                    window.releaseUpload = () => send.call(this, body);
                    return;
                }
            }
            return send.apply(this, arguments);
        }
    """)

    def serve(route):
        request = route.request
        path = urlsplit(request.url).path
        if request.url.startswith(base + "/"):
            if flutter and path.startswith("/flutter/"):
                if file := flutter_asset(Path.cwd(), path):
                    return route.fulfill(path=file)
            if not flutter and path == "/index.html":
                return route.fulfill(path=root / "original/android/app/src/main/assets/web/index.html")
            if not flutter and path == "/uploadBook/index.html":
                return route.fulfill(path=root / "original/android/app/src/main/assets/web/uploadBook/index.html")
            if path == "/addLocalBook":
                requests.append(request.method)
                assert request.headers["content-type"].startswith("multipart/form-data; boundary=")
                if len(requests) == 1:
                    return route.fulfill(json=dict(isSuccess=False, errorMsg="无法保存"))
                if len(requests) == 2:
                    return route.fulfill(status=502, body="<html/>")
                if len(requests) == 5:
                    return route.abort("failed")
                return route.fulfill(json=dict(isSuccess=True, data=True))
        faults.append(request.url)
        route.abort()

    page.route("**/*", serve)
    def visible(text):
        page.wait_for_function("""text => Array.from(document.querySelectorAll('flt-semantics, .page, main.container'))
            .some(e => (e.textContent + ' ' + e.getAttribute('aria-label')).includes(text))""", arg=text)

    try:
        page.goto(base + ("/flutter/#/navigation" if flutter else "/index.html"))
        expect(page).to_have_title("趣读 · FunRead Web 服务")
        for token in ("书源管理", "订阅源管理", "网页书架", "WiFi 传书", "帮助文档", "FunRead GitHub"):
            visible(token)
        for width, theme in [(390, "dark"), (1366, "light")]:
            page.set_viewport_size({"width": width, "height": 900})
            page.emulate_media(color_scheme=theme)
            page.wait_for_timeout(450)
            page.screenshot(path=out / f"{version}-navigation-{width}.png")
        check_navigation_links(page, flutter)
        if flutter:
            page.mouse.click(399, 592)
        else:
            page.locator('a[href="uploadBook/index.html"]').click()
        expect(page).to_have_title("WiFi 传书 · FunRead")
        visible("等待选择文件")
        page.wait_for_timeout(350)
        page.screenshot(path=out / f"{version}-upload.png")
        for level, title in enumerate(("WiFi 传书", "拖拽电子书文件到此处，或点击选择文件", "传输列表"), start=1):
            expect(page.get_by_role("heading", name=title, level=level, exact=True)).to_be_visible()
        # Decorative panels and the drop zone description must not introduce Tab stops.
        back = checked_link(page, "返回导航", "#/navigation" if flutter else "../index.html")
        for role, name in [
            ("link", "返回导航"),
            ("button", "选择或拖拽电子书文件上传"),
            ("button", "选择书籍文件"),
        ]:
            page.keyboard.press("Tab")
            expect(page.get_by_role(role, name=name, exact=True)).to_be_focused()
        # The disabled clear button is inside the clickable drop zone.
        page.mouse.click(750, 320)
        assert page.evaluate("window.fileClicks") == 0
        files = [dict(name=name, mimeType="text/plain", buffer=b"x" * size)
                 for name, size in [("雨.txt", 37), ("bad.epub", 1024), ("book.txt", 1048576)]]
        with page.expect_file_chooser() as choose:
            page.get_by_role("button", name="选择书籍文件", exact=True).click()
        assert choose.value.is_multiple()
        choose.value.set_files(files)
        visible("共 3 项 · 成功 1 · 失败 2")
        for token in ["上传失败：无法保存", "响应解析错误 (HTTP 502)", "上传成功，已导入书架", "37 B", "1.0 KB", "1.00 MB"]:
            visible(token)
        for width, scheme, suffix in [(1366, "light", ""), (390, "dark", "-390")]:
            page.set_viewport_size({"width": width, "height": 900})
            page.emulate_media(color_scheme=scheme)
            page.wait_for_timeout(350)
            page.screenshot(path=out / f"{version}-upload-list{suffix}.png", full_page=True)
            assert page.evaluate("document.documentElement.scrollWidth") == width, (version, width)
        page.set_viewport_size({"width": 1366, "height": 900})
        page.emulate_media(color_scheme="light")
        page.wait_for_timeout(350)
        page.get_by_role("button", name="清空已完成", exact=True).click()
        visible("等待选择文件")
        page.wait_for_timeout(250)
        def drop(x, y):
            page.evaluate("""([x, y]) => {
                const data = new DataTransfer();
                data.items.add(new File(['snow'], 'drop.txt', {type: 'text/plain'}));
                for (const type of ['dragenter','dragover','drop']) {
                    document.elementFromPoint(x, y).dispatchEvent(new DragEvent(type, {
                        bubbles:true, cancelable:true, clientX:x, clientY:y, dataTransfer:data
                    }));
                }
            }""", [x, y])

        drop(12, 165)
        assert page.evaluate("window.forms.length") == 3
        drop(520, 165)
        visible("共 1 项 · 成功 1")
        visible("drop.txt")
        assert requests == ["POST"] * 4
        # Pause at send() while clearing completed rows. Only the first new upload may have started.
        page.evaluate("window.holdUpload = true")
        with page.expect_file_chooser() as more:
            page.get_by_role("button", name="选择书籍文件", exact=True).click()
        more.value.set_files(files[:2])
        visible("共 3 项 · 成功 1 · 进行中/等待 2")
        visible("等待上传…")
        page.evaluate("window.reportProgress(3, 4)")
        visible("正在上传 75%")
        page.evaluate("window.reportProgress(4, 4)")
        visible("正在上传 99%")
        page.get_by_role("button", name="清空已完成", exact=True).click()
        visible("共 2 项 · 成功 0 · 进行中/等待 2")
        page.mouse.click(750, 320)
        assert page.evaluate("window.fileClicks") == 2
        assert page.evaluate("window.forms.length") == 5
        assert requests == ["POST"] * 4
        page.evaluate("window.releaseUpload()")
        visible("共 2 项 · 成功 1 · 失败 1")
        visible("网络错误，请检查手机端 Web 服务是否开启")
        visible("上传成功，已导入书架")
        assert requests == ["POST"] * 6
        # Dropping another book during an upload must append it without opening a concurrent request.
        page.evaluate("window.holdUpload = true")
        drop(520, 165)
        visible("共 3 项 · 成功 1 · 失败 1 · 进行中/等待 1")
        with page.expect_file_chooser() as again:
            page.get_by_role("button", name="选择书籍文件", exact=True).click()
        again.value.set_files(files[:1])
        visible("共 4 项 · 成功 1 · 失败 1 · 进行中/等待 2")
        # A busy queue must still keep its summary to the right of the heading
        # when both lines wrap on narrow displays.
        page.set_viewport_size({"width": 320, "height": 900})
        page.wait_for_function("""() => {
            const title = document.querySelector('h3')
            const summary = Array.from(document.querySelectorAll('.queue-summary, flt-semantics'))
                .find(e => e.textContent.startsWith('共 4 项 · '))
            if (!title || !summary) return false
            const a = title.getBoundingClientRect(), b = summary.getBoundingClientRect()
            return b.right <= 280 && a.right <= b.left + 1 && Math.abs(a.y + a.height / 2 - b.y - b.height / 2) < 1
        }""")
        page.set_viewport_size({"width": 1366, "height": 900})

        assert page.evaluate("window.forms.length") == 7
        assert requests == ["POST"] * 6
        page.evaluate("window.releaseUpload()")
        visible("共 4 项 · 成功 3 · 失败 1")
        forms = page.evaluate("window.forms")
        # Return from the picker to the drop zone. Cancelling either keyboard
        # action must leave the upload queue and keyboard focus intact.
        zone = page.get_by_role("button", name="选择或拖拽电子书文件上传", exact=True)
        page.keyboard.press("Shift+Tab")
        expect(zone).to_be_focused()
        page.on("filechooser", lambda chooser: chooser.set_files([]))
        for key in ("Enter", "Space"):
            clicks = page.evaluate("window.fileClicks")
            page.keyboard.press(key)
            assert page.evaluate("window.fileClicks") == clicks + 1
            expect(zone).to_be_focused()
        assert page.evaluate("window.forms") == forms
        back.click()
        expect(page).to_have_url(base + ("/flutter/#/navigation" if flutter else "/index.html"))
        expect(page).to_have_title("趣读 · FunRead Web 服务")
        visible("网页书架")
        assert requests == ["POST"] * 8
        assert forms == [
            [name, name, size, ["fileName", "fileData"]]
            for name, size in [("雨.txt", 37), ("bad.epub", 1024), ("book.txt", 1048576), ("drop.txt", 4),
                              ("雨.txt", 37), ("bad.epub", 1024), ("drop.txt", 4), ("雨.txt", 37)]]
        assert not faults, faults
    except Exception:
        try:
            print(faults, requests, page.evaluate("window.forms"))
            page.screenshot(path=out / f"{version}-upload-error.png")
        except PlaywrightError as capture_error:
            print(version, "upload error capture failed", capture_error, file=sys.stderr)
        raise
    finally:
        page.close()


reference = build_vue_reference()
with sync_playwright() as playwright:
    # Use complete CPU raster tiles for repeatable antialiasing after the loading overlay fades.
    browser = playwright.chromium.launch(channel="chrome", args=[
        "--disable-partial-raster", "--disable-gpu-rasterization",
    ])
    replay(browser, "original", root / "original")
    print("v1.3.1 fails before rendering. Compare its diagnostic copy with the Vue reference and Flutter.")
    original = replay(browser, "original-diagnostic", root / "original")
    current = replay(browser, "current", reference)
    replay(browser, "flutter", Path.cwd())
    help_documents(browser)
    upload(browser, False)
    upload(browser, True)
    for name in ("navigation-390", "navigation-1366", "upload", "upload-list", "upload-list-390",
                 "bookSource-list", "rssSource-list", "bookSource-push", "rssSource-push",
                 "bookSource-debug", "rssSource-debug", "bookSource-debug-enter",
                 "bookSource-help", "rssSource-help", "hotkeys",
                 "chapter-catalog", "chapter-settings", "chapter-mobile", "chapter-mobile-tools",
                 "chapter-mobile-settings", "shelf-hover", "shelf-390", "shelf-750", "shelf-search"):
        baseline = "original-diagnostic" if "Source-" in name or name == "hotkeys" or name.startswith(("chapter-", "shelf-")) else "original"
        before = Image.open(out / f"{baseline}-{name}.png").convert("RGB")
        after = Image.open(out / f"flutter-{name}.png").convert("RGB")
        if before.size != after.size:
            print(name, "different page sizes", before.size, after.size)
            continue
        diff = ImageChops.difference(before, after)
        if name == "hotkeys":
            # The last action must remain inside the dialog while recording a shortcut.
            assert before.getpixel((683, 528)) == after.getpixel((683, 528)) == (255, 255, 255)
        if name in ("chapter-catalog", "chapter-settings"):
            # Verify the paper starts at the inner edge of each desktop popover.
            rect = (310 if name == "chapter-catalog" else 700, 120, 1030, 575)
            assert diff.crop(rect).getbbox() is None, (name, "popover texture differs")
        if name in ("chapter-mobile", "chapter-mobile-tools"):
            assert diff.crop((12, 270, 380, 730)).getbbox() is None, (name, "page texture differs")
        if name == "chapter-mobile-tools":
            for rect in [(3, 11, 17, 54), (109, 779, 280, 829)]:
                assert diff.crop(rect).getbbox() is None, (name, rect, "toolbar texture differs")
        if name == "chapter-mobile-settings":
            # Narrow drawers place the seven themes vertically, before the three font choices.
            assert diff.crop((220, 362, 354, 448)).getbbox() is None, (name, "settings layout differs")
        if name in ("shelf-390", "shelf-750"):
            # At and below 750px the book covers a full row, including the right side.
            for point in [(14, 300), (before.width - 15, 300), (before.width - 30, 300), (48, 302)]:
                assert before.getpixel(point) == after.getpixel(point), (name, point)
        if name == "shelf-hover":
            assert before.getpixel((490, 34)) == after.getpixel((490, 34)) == (16, 95, 250)
        if name.endswith("Source-push"):
            # Failed source border, active source border and fill are independent.
            for point in [(1130, 190), (1130, 236), (1130, 245)]:
                assert before.getpixel(point) == after.getpixel(point), (name, point, before.getpixel(point), after.getpixel(point))
        if name.endswith("Source-debug"):
            rows = [93, 124, 129, 878] if name == "bookSource-debug" else [93, 842]
            for y in rows:
                assert before.getpixel((1213, y)) == after.getpixel((1213, y)) == (220, 223, 230), (name, y)
        if name.startswith("upload-list"):
            mobile = name.endswith("-390")
            middle = 164 if mobile else 500
            positions = [71, 449, 509, 550, 645, 740] if mobile else [95, 427, 487, 528, 623, 718]
            for y in positions:
                point = (middle, y)
                assert before.getpixel(point) == after.getpixel(point), (name, point, before.getpixel(point), after.getpixel(point))
        red, green, blue = diff.split()
        changed = ImageChops.lighter(red, ImageChops.lighter(green, blue))
        print(name, "Flutter changed pixels", before.width * before.height - changed.histogram()[0], "bounds", diff.getbbox())
        diff.save(out / f"flutter-{name}-diff.png")
    browser.close()
    assert original == current, "Page content changed"
    failures = []
    for name in original:
        before = Image.open(out / f"original-diagnostic-{name}.png").convert("RGB")
        after = Image.open(out / f"current-{name}.png").convert("RGB")
        diff = ImageChops.difference(before, after)
        red, green, blue = diff.split()
        changed = ImageChops.lighter(red, ImageChops.lighter(green, blue))
        count = before.width * before.height - changed.histogram()[0]
        print(name, "Vue reference vs original diagnostic changed pixels", count, "bounds", diff.getbbox())
        if count:
            diff.save(out / f"{name}-diff.png")
            failures.append(name)
    assert not failures, failures
