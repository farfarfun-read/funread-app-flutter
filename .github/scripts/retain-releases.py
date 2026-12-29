"""Only remove older published releases after GitHub has all four verified files."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
from urllib.parse import quote


def published(pages):
    releases = {r["id"]: r for page in pages for r in page if not r["draft"] and r["published_at"]}
    return sorted(releases.values(), key=lambda r: (r["published_at"], r["id"]), reverse=True)


def verified(release, expected):
    assets = {asset["name"]: asset["digest"] for asset in release["assets"] if asset["state"] == "uploaded"}
    return not release["draft"] and bool(release["published_at"]) and all(
        assets.get(name) == digest for name, digest in expected.items()
    )


def retain():
    api = f"repos/{os.environ['GITHUB_REPOSITORY']}/releases"

    def get(path, *args):
        return json.loads(subprocess.check_output(["gh", "api", path, *args]))

    tag = os.environ["RELEASE_TAG"]
    current = get(f"{api}/tags/{quote(tag, safe='')}")
    expected = {}
    for name in ("funread-arm64-v8a.apk", "funread-armeabi-v7a.apk", "funread-x86_64.apk", "SHA256SUMS.txt"):
        with (Path("signed") / name).open("rb") as file:
            expected[name] = "sha256:" + hashlib.file_digest(file, "sha256").hexdigest()
    if not verified(current, expected):
        raise SystemExit("发布文件未齐或 SHA-256 不一致，保留所有旧版")
    releases = published(get(f"{api}?per_page=100", "--paginate", "--slurp"))
    if current["id"] not in {r["id"] for r in releases[:12]}:
        raise SystemExit("本次发布尚未出现在最新 12 个版本中，停止清理")
    print(f"已核对 {tag} 的三个 APK 和校验文件，已发布 {len(releases)} 个版本")
    for old in releases[12:]:
        path = f"{api}/{int(old['id'])}"
        live = get(path)
        if live["draft"] or live["published_at"] != old["published_at"] or live["tag_name"] != old["tag_name"]:
            raise SystemExit("版本状态已变更，停止清理")
        print("删除旧 Release，保留 Git 标签", old["tag_name"])
        subprocess.run(["gh", "api", "--method", "DELETE", path], check=True)


if __name__ == "__main__":
    if sys.argv[1:] == ["--check"]:
        rows = [dict(id=i, published_at=f"2026-12-{i:02d}T01:00:00Z", draft=False) for i in range(1, 15)]
        assert published([rows[:12]])[12:] == []
        assert published([rows[6:], rows[:8], [dict(rows[-1], id=16, draft=True)]])[12:] == [rows[1], rows[0]]
        release = dict(rows[-1], assets=[dict(name="a", digest="sha256:123", state="uploaded")])
        assert verified(release, {"a": "sha256:123"})
        assert not verified(release, {"a": "sha256:bad"})
        assert not verified(release, {"a": "sha256:123", "b": "sha256:456"})
    elif len(sys.argv) == 1:
        retain()
    else:
        raise SystemExit("只支持 --check 或不传参数")
