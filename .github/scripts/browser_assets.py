from pathlib import Path


def flutter_asset(checkout, path):
    folder = (Path(checkout) / "browser/build/web").resolve()
    file = (folder / (path.removeprefix("/flutter/") or "index.html")).resolve()
    if file.is_relative_to(folder) and file.is_file():
        return file


def diagnostic_bundle(code):
    # Defer the circular Pinia lookup only in the diagnostic browser context.
    assert code.count("d=Be(P),we=") == 1 and code.count("d.setConnect") == 6
    return code.replace("d=Be(P),we=", "d=()=>Be(P),we=").replace("d.setConnect", "d().setConnect")
