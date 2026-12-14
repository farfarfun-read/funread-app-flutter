"""Compare both packaged sites on the same browser with all HTTP requests intercepted."""
import json
import sys
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

from playwright.sync_api import expect, sync_playwright

root = Path(sys.argv[1])
out = root / "browser"
out.mkdir(exist_ok=True)
base = "http://127.0.0.1:1122"
book = dict(name="离线山海", author="林雪", bookUrl="https://source.invalid/书?a=1&b=2",
            totalChapterNum=1, durChapterIndex=0, durChapterPos=0, durChapterTitle="第一章",
            latestChapterTitle="第一章", durChapterTime=1700000000000, lastCheckTime=1700000000000)
responses = {
    "/getBookshelf": [book], "/getReadConfig": "{}", "/getBookSources": [], "/getRssSources": [],
    "/getChapterList": [dict(index=0, title="第一章", url="/one", bookUrl=book["bookUrl"])],
    "/getBookContent": "风吹过山谷。\n第二段，甲😀乙𠮷。", "/saveBookProgress": "", "/saveReadConfig": "",
}


def replay(browser, version, checkout):
    assets = checkout / "android/app/src/main/assets/web/vue"
    errors = []
    requests = []
    snapshots = {}

    def serve(route):
        request = route.request
        url = urlsplit(request.url)
        path = url.path
        if request.url.startswith(base + "/"):
            if path.startswith("/vue/"):
                file = (assets / path[5:]).resolve()
                if file.is_relative_to(assets.resolve()) and file.is_file():
                    return route.fulfill(path=file)
            if path == "/cover":
                return route.fulfill(content_type="image/svg+xml", body=(
                    '<svg xmlns="http://www.w3.org/2000/svg" width="90" height="126">'
                    '<rect width="90" height="126" fill="#356088"/></svg>'))
            if path in responses:
                if path in ("/getChapterList", "/getBookContent"):
                    assert parse_qs(url.query)["url"] == [book["bookUrl"]]
                requests.append([request.method, path])
                return route.fulfill(json=dict(isSuccess=True, data=responses[path], errorMsg=""))
        errors.append("Unexpected request " + request.url)
        route.abort()

    page = browser.new_page(viewport={"width": 1366, "height": 900}, locale="zh-CN",
                            timezone_id="Asia/Shanghai", service_workers="block")
    page.route("**/*", serve)
    page.route_web_socket("**/*", lambda ws: None)
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.set_default_timeout(10000)

    def capture(name, route):
        expect(page).to_have_url(base + "/vue/index.html#" + route)
        page.evaluate("document.fonts.ready")
        page.mouse.move(0, 0)
        text = page.locator("#app").inner_text()
        assert text.strip()
        snapshots[name] = dict(title=page.title(), route=route, text=text)
        page.screenshot(path=out / f"{version}-{name}.png", animations="disabled", caret="hide")

    try:
        page.goto(base + "/vue/index.html#/")
        item = page.locator(".book").filter(has_text=book["name"])
        expect(item).to_contain_text(book["author"])
        capture("shelf", "/")
        page.locator(".theme-toggle-btn").click()
        expect(page.locator(".index-wrapper.night")).to_be_visible()
        capture("night", "/")
        page.locator(".theme-toggle-btn").click()
        item.click()
        expect(page.get_by_text("第二段，甲😀乙𠮷。", exact=True)).to_be_visible()
        assert page.evaluate("sessionStorage.getItem('bookUrl')") == book["bookUrl"]
        capture("chapter", "/chapter")
        page.go_back()
        expect(page.locator(".recent-book")).to_contain_text(book["name"])
        page.locator('a[href$="/bookSource"]').click()
        for name, title in [("bookSource", "书源管理"), ("rssSource", "订阅源管理")]:
            expect(page.locator(".page-title")).to_have_text(title)
            field = page.locator("#source-edit textarea:visible").first
            field.fill("离线编辑测试")
            expect(field).to_have_value("离线编辑测试")
            capture(name, "/" + name)
            if name == "bookSource":
                page.locator('.mode-tab[href$="/rssSource"]').click()
        page.locator(".brand-link").click()
        expect(item).to_be_visible()
        assert not errors, errors
        return snapshots
    finally:
        if len(snapshots) != 5:
            page.screenshot(path=out / f"{version}-error.png")
        (out / f"{version}.json").write_text(json.dumps(
            dict(pages=snapshots, requests=requests, errors=errors), ensure_ascii=False, indent=2))
        page.close()


with sync_playwright() as playwright:
    browser = playwright.chromium.launch(channel="chrome")
    original = replay(browser, "original", root / "original")
    current = replay(browser, "current", Path.cwd())
    browser.close()
    assert original == current, "Page content changed"
    for name in original:
        assert (out / f"original-{name}.png").read_bytes() == (out / f"current-{name}.png").read_bytes(), name
        print(name, "text and screenshot match")
