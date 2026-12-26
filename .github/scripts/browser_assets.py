import json
import os
import subprocess
from pathlib import Path


def build_vue_reference():
    """Build the pinned Pinia-compatible client only for playback, outside the Android tree."""
    assert os.environ["GITHUB_ACTIONS"] == "true"
    source = "c42eeb91ed29624fe749789cb5f63c7f3f74d38f:android/modules/web"
    work = Path(os.environ["RUNNER_TEMP"]) / "vue-reference"
    work.mkdir()
    archive = subprocess.check_output(["git", "archive", source])
    subprocess.run(["tar", "-x", "-C", work], input=archive, check=True)
    subprocess.run(["npx", "--yes", "--package=pnpm@9.15.9", "-c",
                    "pnpm install --frozen-lockfile && pnpm run type-check && pnpm run build-only"],
                   cwd=work, check=True)
    return (work / "dist").resolve()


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
