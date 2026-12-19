#!/usr/bin/env python3
"""AegisOS structural validation suite.

Checks (no Nix binary required):
  1. bash -n on every scripts/*.sh
  2. JSON parse on *.json + dotfiles/waybar/config.jsonc (kept strict-JSON)
  3. TOML parse on dotfiles/satty/config.toml
  4. XML parse on dotfiles/Thunar/uca.xml
  5. Full lexer-level balance check on every *.nix (brackets, braces,
     parens, "..." strings, '' ...'' strings, ${} interpolation, comments)
  6. Brace balance on *.css / *.rasi / hypr* conf
  7. Cross-reference: every relative path referenced from .nix exists
"""

from __future__ import annotations

import json
import pathlib
import re
import subprocess
import sys
import tomllib
import xml.etree.ElementTree as ET

ROOT = pathlib.Path(__file__).resolve().parent.parent
errors: list[str] = []
checked = {"nix": 0, "sh": 0, "json": 0, "toml": 0, "xml": 0, "csslike": 0, "conf": 0}


def err(path: pathlib.Path, msg: str) -> None:
    errors.append(f"{path.relative_to(ROOT)}: {msg}")


def find_real_bash() -> str:
    """Locate a working bash (avoids the WSL stub at System32/bash)."""
    candidates = [
        r"C:\Program Files\Git\bin\bash.exe",
        r"C:\Program Files (x86)\Git\bin\bash.exe",
        "/usr/bin/bash",
        "/bin/bash",
        "bash",
    ]
    for cand in candidates:
        try:
            r = subprocess.run(
                [cand, "-c", "echo ok"], capture_output=True, text=True, timeout=15
            )
        except (OSError, subprocess.TimeoutExpired):
            continue
        if r.returncode == 0 and "ok" in r.stdout:
            return cand
    raise RuntimeError("no working bash found")


def to_bash_path(p: pathlib.Path) -> str:
    """Convert C:\\foo\\bar to /c/foo/bar for MSYS/Git bash."""
    s = str(p)
    m = re.match(r"^([A-Za-z]):[\\/](.*)$", s)
    if m:
        return f"/{m.group(1).lower()}/{m.group(2).replace(chr(92), '/')}"
    return s


# ----------------------------------------------------------------------------
# Nix lexer-level balance checker
# ----------------------------------------------------------------------------

def check_nix(path: pathlib.Path) -> None:
    src = path.read_text(encoding="utf-8")
    # stack entries: ("{"|"["|"(", line) or ("interp", line) for ${ ... }
    stack: list[tuple[str, int]] = []
    i, line, n = 0, 1, len(src)
    mode = "code"  # code | str | indstr
    str_return_stack: list[str] = []  # modes to return to after } closes interp

    pairs = {"}": "{", "]": "[", ")": "("}

    while i < n:
        c = src[i]
        nxt = src[i + 1] if i + 1 < n else ""

        if c == "\n":
            line += 1
            i += 1
            continue

        if mode == "code":
            if c == "#":
                while i < n and src[i] != "\n":
                    i += 1
                continue
            if c == "/" and nxt == "*":
                depth = 1
                i += 2
                while i < n and depth:
                    if src[i] == "\n":
                        line += 1
                    elif src[i] == "/" and i + 1 < n and src[i + 1] == "*":
                        depth += 1
                        i += 1
                    elif src[i] == "*" and i + 1 < n and src[i + 1] == "/":
                        depth -= 1
                        i += 1
                    i += 1
                if depth:
                    err(path, f"unterminated /* */ comment from line {line}")
                continue
            if c == '"':
                mode = "str"
                i += 1
                continue
            if c == "'" and nxt == "'":
                mode = "indstr"
                i += 2
                continue
            if c in "{[(":
                stack.append((c, line))
                i += 1
                continue
            if c in "}])":
                if c == "}" and stack and stack[-1][0] == "interp":
                    stack.pop()
                    mode = str_return_stack.pop()
                    i += 1
                    continue
                if not stack:
                    err(path, f"unmatched '{c}' at line {line}")
                    return
                top, tl = stack.pop()
                if pairs[c] != top:
                    err(path, f"mismatched '{c}' at line {line} (opened '{top}' at line {tl})")
                    return
                i += 1
                continue
            i += 1
            continue

        # inside "..." string
        if mode == "str":
            if c == "\\":
                i += 2
                continue
            if c == '"':
                mode = "code"
                i += 1
                continue
            if c == "$" and nxt == "{":
                stack.append(("interp", line))
                str_return_stack.append("str")
                mode = "code"
                i += 2
                continue
            i += 1
            continue

        # inside '' ...'' string
        if mode == "indstr":
            if c == "'" and nxt == "'":
                third = src[i + 2] if i + 2 < n else ""
                if third == "'":  # ''' escape -> literal '
                    i += 3
                    continue
                if third == "$":  # ''$ escape -> literal $
                    i += 3
                    continue
                mode = "code"  # real terminator
                i += 2
                continue
            if c == "$" and nxt == "{":
                stack.append(("interp", line))
                str_return_stack.append("indstr")
                mode = "code"
                i += 2
                continue
            i += 1
            continue

    if mode != "code":
        err(path, f"unterminated string (mode={mode})")
    if stack:
        top, tl = stack[-1]
        err(path, f"unclosed '{top}' opened at line {tl}")
    checked["nix"] += 1


# ----------------------------------------------------------------------------
# Brace-balance for CSS / rasi / hypr conf (comment-aware)
# ----------------------------------------------------------------------------

def check_braces(path: pathlib.Path, line_comment: str | None = None) -> None:
    src = path.read_text(encoding="utf-8")
    src = re.sub(r"/\*.*?\*/", "", src, flags=re.S)
    if line_comment:
        src = re.sub(rf"{re.escape(line_comment)}[^\n]*", "", src)
    src = re.sub(r'"(?:\\.|[^"\\])*"', '""', src)  # neutralize quoted text
    depth = 0
    for ln, text in enumerate(src.splitlines(), start=1):
        for ch in text:
            if ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
            if depth < 0:
                err(path, f"unbalanced '}}' at line {ln}")
                return
    if depth != 0:
        err(path, f"brace imbalance: depth {depth} at EOF")
    checked["csslike"] += 1


# ----------------------------------------------------------------------------
# Cross-reference check: relative path literals in .nix must exist
# ----------------------------------------------------------------------------

PATH_RE = re.compile(r"(\.\./\.\./(?:scripts|dotfiles|tools)/[A-Za-z0-9._/\-]+)")
MODULE_SH_RE = re.compile(r"readFile\s+(\./[A-Za-z0-9._\-]+\.sh)")
ISO_PATH_RE = re.compile(r"\./\.\./\.\./(?:scripts|README\.md)[A-Za-z0-9._/\-]*")


def check_refs(path: pathlib.Path) -> None:
    src = path.read_text(encoding="utf-8")
    for m in PATH_RE.finditer(src):
        target = (path.parent / m.group(1)).resolve()
        if not target.exists():
            err(path, f"referenced path missing: {m.group(1)}")
    for m in ISO_PATH_RE.finditer(src):
        target = (path.parent / m.group(0)).resolve()
        if not target.exists():
            err(path, f"referenced path missing: {m.group(0)}")
    if path.suffix == ".nix":
        for m in MODULE_SH_RE.finditer(src):
            target = (path.parent / m.group(1)).resolve()
            if not target.exists():
                err(path, f"readFile target missing: {m.group(1)}")


# ----------------------------------------------------------------------------
# Generic delimiter balancer for QML (and other C-like sources).
# Handles () {} [] outside "..." / '...' strings and // + /* */ comments.
# ---------------------------------------------------------------------------

def check_balanced(path: pathlib.Path, line_comment: str | None = None) -> None:
    src = path.read_text(encoding="utf-8")
    i, line, n = 0, 1, len(src)
    stack: list[tuple[str, int]] = []
    pairs = {"}": "{", "]": "[", ")": "("}
    while i < n:
        c = src[i]
        nxt = src[i + 1] if i + 1 < n else ""
        if c == "\n":
            line += 1
            i += 1
            continue
        if line_comment and src.startswith(line_comment, i):
            while i < n and src[i] != "\n":
                i += 1
            continue
        if c == "/" and nxt == "*":
            end = src.find("*/", i + 2)
            if end == -1:
                err(path, f"unterminated /* */ comment at line {line}")
                return
            line += src.count("\n", i, end)
            i = end + 2
            continue
        if c in "\"'":
            quote = c
            i += 1
            while i < n:
                if src[i] == "\\":
                    i += 2
                    continue
                if src[i] == "\n":
                    err(path, f"unterminated string at line {line}")
                    return
                if src[i] == quote:
                    break
                i += 1
            i += 1
            continue
        if c in "{[(":
            stack.append((c, line))
            i += 1
            continue
        if c in "}])":
            if not stack or stack[-1][0] != pairs[c]:
                err(path, f"mismatched '{c}' at line {line}")
                return
            stack.pop()
            i += 1
            continue
        i += 1
    if stack:
        top, tl = stack[-1]
        err(path, f"unclosed '{top}' opened at line {tl}")


def main() -> int:
    nix_files = sorted(ROOT.rglob("*.nix"))
    sh_files = sorted(set(
        list(ROOT.glob("scripts/*.sh"))
        + list(ROOT.rglob("tools/**/*.sh"))
        + list(ROOT.rglob("modules/**/*.sh"))
    ))
    json_files = [
        ROOT / "dotfiles/waybar/config.jsonc",
        ROOT / "dotfiles/aegis/shell-layout.json",
        ROOT / "dotfiles/fastfetch/config.jsonc",
    ]
    toml_files = [
        ROOT / "dotfiles/satty/config.toml",
        ROOT / "dotfiles/starship.toml",
    ] + sorted(
        ROOT.rglob("*/pyproject.toml")
    )
    py_files = sorted(set(
        list(ROOT.rglob("services/**/*.py"))
        + list(ROOT.rglob("tools/**/*.py"))
        + list(ROOT.glob("scripts/*.py"))
    ))
    qml_files = sorted(ROOT.rglob("dotfiles/quickshell/**/*.qml"))

    for p in nix_files:
        check_nix(p)
        check_refs(p)

    bash = find_real_bash()
    for p in sh_files:
        r = subprocess.run([bash, "-n", to_bash_path(p)], capture_output=True, text=True)
        if r.returncode != 0:
            err(p, f"bash -n: {r.stderr.strip()}")
        checked["sh"] += 1

    for p in json_files:
        try:
            json.loads(p.read_text(encoding="utf-8"))
        except json.JSONDecodeError as e:
            err(p, f"JSON: {e}")
        checked["json"] += 1

    for p in toml_files:
        try:
            tomllib.loads(p.read_text(encoding="utf-8"))
        except tomllib.TOMLDecodeError as e:
            err(p, f"TOML: {e}")
        checked["toml"] += 1

    try:
        ET.parse(ROOT / "dotfiles/Thunar/uca.xml")
    except ET.ParseError as e:
        err(ROOT / "dotfiles/Thunar/uca.xml", f"XML: {e}")
    checked["xml"] += 1

    # Python byte-compile gate for the daemon + tools.
    checked["py"] = 0
    import py_compile
    for p in py_files:
        try:
            py_compile.compile(str(p), doraise=True)
        except py_compile.PyCompileError as e:
            err(p, f"py_compile: {e.msg}")
        checked["py"] += 1

    for p in (ROOT / "dotfiles").rglob("*"):
        if p.suffix in (".css", ".rasi"):
            check_braces(p)
    for p in sorted((ROOT / "dotfiles/hypr").glob("*.conf")):
        check_braces(p, line_comment="#")
        checked["conf"] += 1

    # QML delimiter balance.
    checked["qml"] = 0
    for p in qml_files:
        check_balanced(p, line_comment="//")
        checked["qml"] += 1

    # Hyprland 0.55 migration regressions and Aero Snap package wiring.
    from check_hyprland_config import check_repository as check_hyprland_repository
    errors.extend(check_hyprland_repository(ROOT))
    checked["hyprland"] = 1

    from check_quickshell_config import check_repository as check_quickshell_repository
    errors.extend(check_quickshell_repository(ROOT))
    checked["quickshell"] = 1

    from check_windows_shell import check_repository as check_windows_shell_repository
    errors.extend(check_windows_shell_repository(ROOT))
    checked["windowsShell"] = 1

    from check_boot_splash import check_repository as check_boot_splash_repository
    errors.extend(check_boot_splash_repository(ROOT))
    checked["bootSplash"] = 1

    total = sum(checked.values())
    print(f"EleutheriaOS validation — {total} files checked {checked}")
    if errors:
        print(f"\nFAIL ({len(errors)} problem(s)):")
        for e in errors:
            print(f"  ✗ {e}")
        return 1
    print("PASS — zero structural errors.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
