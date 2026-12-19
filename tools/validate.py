#!/usr/bin/env python3
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MOD = ROOT / "mod" / "herve-brun.vise-youtube"


def fail(message):
    raise ValueError(message)


def main():
    required = [
        MOD / "mod.json",
        MOD / "scripts" / "vise_youtube_runtime.luau",
        MOD / "scripts" / "vise_youtube" / "sdk" / "vise-youtube.js",
        MOD / "scripts" / "vise_youtube" / "sdk" / "vise-youtube.css",
        MOD / "scripts" / "vise_youtube" / "sdk" / "youtube-bridge.js",
        MOD / "scripts" / "vise_youtube" / "apps" / "youtube" / "app.json",
        MOD / "scripts" / "vise_youtube" / "apps" / "youtube" / "index.html",
        MOD / "scripts" / "vise_youtube" / "apps" / "youtube" / "icon.png",
        ROOT / "host" / "Cargo.toml",
        ROOT / "host" / "Cargo.lock",
        ROOT / "host" / "src" / "main.rs",
        ROOT / "host" / "src" / "youtube.rs",
        ROOT / "plugin" / "src" / "vise_youtube.c",
        ROOT / "installer" / "install.ps1",
        ROOT / "installer" / "Install.cmd",
    ]
    for path in required:
        if not path.is_file():
            fail(f"missing required file: {path.relative_to(ROOT)}")

    manifest = json.loads((MOD / "mod.json").read_text(encoding="utf-8"))
    if manifest["id"] != "herve-brun.vise-youtube":
        fail("unexpected mod id")
    if manifest["entry"] != "plugins/vise-youtube.asi":
        fail("unexpected plugin entry")
    if manifest["framework"]["id"] != "vise":
        fail("the mod must target VISE")

    app = json.loads((MOD / "scripts" / "vise_youtube" / "apps" / "youtube" / "app.json").read_text(encoding="utf-8"))
    if app.get("url") != "https://m.youtube.com/":
        fail("unexpected YouTube URL")
    if app.get("label") != "YouTube":
        fail("unexpected app label")

    for path in ROOT.glob("**/*.json"):
        if ".git" not in path.parts and "target" not in path.parts:
            json.loads(path.read_text(encoding="utf-8-sig"))

    plugin = (ROOT / "plugin" / "src" / "vise_youtube.c").read_text(encoding="utf-8")
    for match in re.finditer(r'view\("((?:\\.|[^"\\])*)",\s*(\d+)\)', plugin):
        literal, expected = match.group(1), int(match.group(2))
        value = json.loads(f'"{literal}"')
        actual = len(value.encode("utf-8"))
        if actual != expected:
            fail(f"plugin string length mismatch for {value!r}: {actual} != {expected}")

    for path in [ROOT / "host" / "src", MOD / "scripts"]:
        for file in path.rglob("*"):
            if file.is_file() and file.suffix in {".rs", ".luau", ".js", ".css"}:
                text = file.read_text(encoding="utf-8")
                if "app.phone-kit" in text or "phone_kit." in text:
                    fail(f"upstream identifier left in {file.relative_to(ROOT)}")

    print("source validation passed")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, KeyError, json.JSONDecodeError) as error:
        print(f"validation failed: {error}", file=sys.stderr)
        sys.exit(1)
