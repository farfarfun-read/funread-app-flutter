import json
import os
import subprocess
from tempfile import TemporaryDirectory
from pathlib import Path


def build_vue_reference():
    """Build the pinned Pinia-compatible client only for playback, outside the Android tree."""
    assert os.environ["GITHUB_ACTIONS"] == "true"
    revision = "c42eeb91ed29624fe749789cb5f63c7f3f74d38f"
    root = Path(os.environ["RUNNER_TEMP"]).resolve()
    output = root / f"vue-reference-{revision}"
    if (output / "index.html").is_file():
        return output
    # Publish only a complete build, so later emulator phases can reuse it after a retry.
    with TemporaryDirectory(dir=root) as folder:
        archive = subprocess.check_output(["git", "archive", revision + ":android/modules/web"])
        subprocess.run(["tar", "-x", "-C", folder], input=archive, check=True)
        subprocess.run(["npx", "--yes", "--package=pnpm@9.15.9", "-c",
                        "pnpm install --frozen-lockfile && pnpm run type-check && pnpm run build-only"],
                       cwd=folder, check=True)
        (Path(folder) / "dist").rename(output)
    return output


def original_uploader():
    # A screens-only run does not create an Android v1.3.1 worktree.
    source = "576786196d75cdc2494b056fa1424dea5e490630:android/app/src/main/assets/web/uploadBook/index.html"
    return subprocess.check_output(["git", "show", source]).decode("utf-8")


def flutter_asset(checkout, path):
    folder = (Path(checkout) / "browser/build/web").resolve()
    file = (folder / (path.removeprefix("/flutter/") or "index.html")).resolve()
    if file.is_relative_to(folder) and file.is_file():
        return file


def diagnostic_bundle(code):
    # Defer the circular Pinia lookup only in the diagnostic browser context.
    assert code.count("d=Be(P),we=") == 1 and code.count("d.setConnect") == 6
    return code.replace("d=Be(P),we=", "d=()=>Be(P),we=").replace("d.setConnect", "d().setConnect")


def watch_frames(ws, sent, received):
    ws.on("framesent", lambda frame: sent.append(json.loads(frame)))
    ws.on("framereceived", lambda frame: received.append(frame))


def expect_partial_push(page):
    page.wait_for_function("""() => Array.from(document.querySelectorAll('flt-semantics, .el-message'))
            .some(n => ['共计: 2 条', '成功: 1 条', '失败: 1 条', '推送失败的源将用红色字体标注!']
               .every(s => [n.textContent, n.getAttribute('aria-label')].join(' ').includes(s)))""")
