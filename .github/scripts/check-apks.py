"""Check the Flutter split outputs before making them available to devices."""
import os
from pathlib import Path
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile

mode = os.environ["BUILD_MODE"]
output = Path("build/app/outputs/flutter-apk")
abis = {"arm64-v8a": (2, 183)}  # ELF class, e_machine
if mode == "release":
    abis.update({"armeabi-v7a": (1, 40), "x86_64": (2, 62)})
expected = {output / f"app-{abi}-app-{mode}.apk": abi for abi in abis}
actual = set(output.glob("*.apk"))
if actual != set(expected):
    raise SystemExit(f"Expected {list(expected)}, got {actual}")


def check_arm64(path, apk, names):
    tools = Path(os.environ["ANDROID_HOME"]) / "build-tools/36.0.0"
    permissions = subprocess.check_output([tools / "aapt2", "dump", "permissions", path], text=True)
    if "android.permission.CAMERA" not in permissions or "android.permission.RECORD_AUDIO" in permissions:
        raise SystemExit(f"Unexpected scanner permissions in {path}")
    if mode == "debug":
        subprocess.run([tools / "apksigner", "verify", path], check=True)
    web = "assets/web/flutter/"
    required = [
        "index.html", "help/appHelp.html", "help/jsHelp.html", "help/css/highlight.min.css",
        "flutter_bootstrap.js", "flutter_service_worker.js", "main.dart.js",
        "assets/fonts/NotoSansCJKsc-Regular.otf", "assets/fonts/NotoSerifCJKsc-Regular.otf",
        "assets/fonts/NotoColorEmoji.ttf",
    ]
    for root in ("canvaskit/", "canvaskit/chromium/"):
        required.extend((root + "canvaskit.js", root + "canvaskit.wasm"))
    for file in required:
        if web + file not in names:
            raise SystemExit(f"Missing offline web asset {file}")
    for name in names:
        if name.startswith(web + "canvaskit/") and (
            name.endswith(".js.symbols") or name.startswith(
                (web + "canvaskit/skwasm", web + "canvaskit/wimp", web + "canvaskit/webparagraph/canvaskit")
            )
        ):
            raise SystemExit(f"Unexpected renderer or debug symbols in {name}")
        if name.startswith("assets/com.farfarfun.funread.data.AppDatabase"):
            raise SystemExit(f"Obsolete Android database schema {name}")
        if name.endswith(".dex"):
            dex = apk.read(name)
            for retired in (b"Lcom/farfarfun/funread/ui/", b"Lcom/farfarfun/funread/model/NativeCore;",
                            b"Lcom/farfarfun/funread/App;", b"Lcom/script/rhino/", b"Lorg/mozilla/javascript/",
                            b"Lorg/chromium/net/CronetEngine;", b"Lio/flutter/plugins/camerax/CameraAndroidCameraxPlugin;"):
                if retired in dex:
                    raise SystemExit(f"Unexpected Android dependency {retired!r}")
    for file in ("image_funread.png", "image_rss.jpg", "image_rss_article.jpg"):
        if "assets/flutter_assets/assets/" + file not in names or any(
            n.startswith("res/drawable") and n.endswith("/" + file) for n in names
        ):
            raise SystemExit(f"Missing or duplicated image {file}")
    for table in ("s2t", "t2s"):
        file = f"assets/chinese/{table}.txt"
        if apk.read("assets/flutter_assets/" + file) != Path(file).read_bytes():
            raise SystemExit(f"Changed conversion table {file}")
    if any(f"{root}/{table}.txt" in names for root in ("tc", "assets/chinese")
           for table in ("s2t", "t2s", "t2hk", "t2tw")):
        raise SystemExit("Duplicate conversion tables in the runtime classpath")
    api = apk.read("lib/arm64-v8a/libfunread_app_engine.so")
    if b"Java_com_farfarfun_funread_" in api:
        raise SystemExit("Obsolete JVM bindings in the API")
    for symbol in (b"funread_json", b"funread_free", b"funread_scan"):
        if symbol + b"\0" not in api:
            raise SystemExit(f"Missing native binding {symbol!r}")


for path, abi in expected.items():
    if tag := os.environ.get("RELEASE_TAG"):
        version = tag[1:].removeprefix(".") if tag.startswith(("v", "V")) else tag
        aapt = Path(os.environ["ANDROID_HOME"]) / "build-tools/36.0.0/aapt2"
        package = subprocess.check_output([aapt, "dump", "badging", path], text=True).splitlines()[0]
        if f"versionName='{version}'" not in package or "name='com.farfarfun.funread.flutter'" not in package:
            raise SystemExit(f"Unexpected release package for {tag}: {package}")
        print(abi, package)
    with ZipFile(path) as apk:
        names = set(apk.namelist())
        libraries = {n for n in names if n.startswith("lib/") and n.endswith(".so")}
        prefix = f"lib/{abi}/"
        for file in ("libarchive-jni.so", "libflutter.so", "libfunread_app_engine.so"):
            if prefix + file not in libraries:
                raise SystemExit(f"Missing {prefix}{file}")
        if mode == "release" and prefix + "libapp.so" not in libraries:
            raise SystemExit(f"Missing Flutter AOT library for {abi}")
        for name in sorted(libraries):
            if not name.startswith(prefix) or name.endswith(("/libfunread_core.so", "/libfunread_app_core.so",
                                                            "/libVkLayer_khronos_validation.so")):
                raise SystemExit(f"Unexpected {name} in {path}")
            with apk.open(name) as lib:
                header = lib.read(20)
            if (len(header) != 20 or header[:4] != b"\x7fELF" or header[5] != 1
                    or (header[4], int.from_bytes(header[18:20], "little")) != abis[abi]):
                raise SystemExit(f"Wrong ELF architecture for {name}")
            if mode == "debug" and apk.getinfo(name).compress_type != ZIP_DEFLATED:
                raise SystemExit(f"Uncompressed debug native library {name}")
        if abi == "arm64-v8a":
            check_arm64(path, apk, names)
        print(f"{path.name}: {path.stat().st_size:,} bytes, {len(libraries)} native libraries, {abi} only")
