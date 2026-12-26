"""Require every selected device group even when another runner fails early."""
import json
import os
from pathlib import Path
import re

from panels import panels, reader_panels

root = Path("comparison")
modes = json.loads(os.environ["MODES"])
names = " ".join(panels.values()).split()
assert len(set(names)) == len(names), "Two device groups would overwrite the same capture"
problems = []
summary = ["## 设备回放", "", "|分组|运行结果|已采集截图|", "|---|---|---|"]
logs = []
tests = 0


def read(name):
    path = root / name
    return path.read_text(errors="replace") if path.is_file() else ""


sections = Path("docs/parity.md").read_text().split("\n## ")
entries = {
    entry for part in sections
    if part.startswith(("Android Activity", "UI 目录的 Fragment", "UI 目录的 Dialog", "浏览器页面"))
    for entry in re.findall(r"^- \[.\] \x60([^\x60]+)\x60", part, re.M)
}
pages = re.findall(r"^\|([^|\n]+)\|([^|\n]+\.dart)\|([^|\n]+)\|$", Path("docs/pages.md").read_text(), re.M)
mapped = {entry for entry, _, _ in pages}
if entries != mapped or len(pages) != len(mapped):
    problems.append(f"Page inventory mismatch {sorted(entries ^ mapped)}")
clean = set()
for entry, path, case in pages:
    if not Path(path).is_file():
        problems.append(f"{entry} missing {path}")
    if case.startswith("clean-"):
        clean.add(case)
    elif case not in names and case not in ("components", "shared"):
        problems.append(f"{entry} unknown capture {case}")

for mode in modes:
    status = read(f"{mode}.status").strip() or "missing"
    if status != "success":
        problems.append(f"{mode} {status}")
    expected = []
    for panel in panels.get(mode, "").split():
        for phase in ("original", "repeat", "warm", "upgrade"):
            if phase == "original" and panel in reader_panels and panel != "reader":
                continue
            expected.append(f"{phase}-{panel}.png")
    missing = [name for name in expected if not (root / name).is_file() or not (root / name).stat().st_size]
    if missing:
        problems.append(f"{mode} missing " + ", ".join(missing))
    count = f"{len(expected) - len(missing)}/{len(expected)}" if expected else "—"
    summary.append(f"|{mode}|{status}|{count}|")
    if mode in panels:
        text = read(f"{mode}-pixels.txt")
        logs.append(text)
        for panel in panels[mode].split():
            if f"upgrade {panel} changed " not in text:
                problems.append(f"{mode} missing comparison for {panel}")
    if mode.startswith("screens-"):
        log = read(f"{mode}.txt")
        passed = re.search(r"^OK \((\d+) tests?\)", log, re.M)
        failed = re.search(r"^Tests run: (\d+),\s+Failures: (\d+)", log, re.M)
        if passed:
            tests += int(passed[1])
        elif failed:
            tests += int(failed[1]) - int(failed[2])
            problems.append(f"{mode} failed {failed[2]}/{failed[1]}")
        else:
            problems.append(f"{mode} missing test result")

if "screens-0" in modes:
    for case in sorted(clean):
        image = root / (case + ".png")
        if not image.is_file() or not image.stat().st_size:
            problems.append(f"Missing {case}.png")
    source = next(Path("android/app/src/androidTest").rglob("ReaderScreensTest.kt"))
    total = len(re.findall(r"^\s*@Test\b", source.read_text(), re.M))
    summary.append(f"\n新装用例通过 {tests}/{total}")
    if tests != total or not tests:
        problems.append("Incomplete clean-install fixtures")
if set(panels) <= set(modes):
    summary.append(f"\n页面清单涉及 {len(mapped)} 个入口，含 {len(names)} 个新旧对照画面、{len(clean)} 个新装画面")
    for report in ("components", "source", "shared", "export", "local", "encoding", "scriptHttp",
                   "archives", "manga", "positions", "webdav", "web", "sockets", "provider",
                   "selection", "curl", "tips"):
        for phase in (("warm", "upgrade") if report in ("selection", "curl", "tips") else ("repeat", "warm", "upgrade")):
            if not (root / f"{phase}-{report}.diff").is_file():
                problems.append(f"Missing {phase}-{report}.diff")
    if not (root / "dav-upload.diff").is_file():
        problems.append("Missing dav-upload.diff")
diffs = sorted(root.glob("*.diff"))
summary.append(f"\n对照文件共 {len(diffs)} 份")
problems.extend(p.name for p in diffs if p.stat().st_size)
for path in sorted(root.glob("*.txt")):
    if path.name.endswith("-pixels.txt") or "-test." in path.name or path.name.startswith("screens-"):
        for line in path.read_text(errors="replace").splitlines():
            if re.search(r"(AssertionError|Exception:|Error:|ValueError:|FAILURES!!!|Process crashed)", line):
                problems.append(f"{path.name} {line[:280]}")
(root / "pixels.txt").write_text("".join(logs))
if problems:
    summary.extend(["", "### 需要检查", ""])
    summary.extend("- " + line for line in problems)
report = "\n".join(summary) + "\n"
(root / "summary.md").write_text(report)
with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as output:
    output.write(report)
print(report)
if problems:
    raise SystemExit(1)
