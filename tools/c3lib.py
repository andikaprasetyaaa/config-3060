"""Shared helpers for the config-3060 Python tools (stdlib only, Python 3.8+).

The env-file rules here are the single definition every launcher follows
(bash: scripts/lib/common.sh, PowerShell: windows/lib/Config3060.psm1):

  * one KEY=VALUE per line, KEY matches [A-Za-z_][A-Za-z0-9_]*
  * a line whose first non-blank character is '#' is a comment
  * no inline comments: '#' inside a value is part of the value
  * one pair of matching outer quotes ('...' or "...") is stripped
  * no escapes, no variable expansion
  * an empty value means "unset this key" when files are merged
"""
from __future__ import annotations

import os
import re
import sys
from collections import OrderedDict

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KEY_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")


def safe_stdio() -> None:
    """Print '?' for characters the console cannot show instead of crashing.

    On Windows, output piped into PowerShell uses the ANSI code page (cp1252 and others), which has no '≈' or emoji.
    """
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(errors="replace")  # type: ignore[attr-defined]
        except (AttributeError, ValueError):
            pass


def parse_env_text(text: str, origin: str = "<text>") -> "OrderedDict[str, str]":
    out: "OrderedDict[str, str]" = OrderedDict()
    text = text.lstrip("\ufeff")  # files saved by Windows Notepad start with a BOM
    for lineno, raw in enumerate(text.splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if "=" not in line:
            raise ValueError(f"{origin}:{lineno}: expected KEY=VALUE, got {raw!r}")
        key, val = line.split("=", 1)
        key = key.strip()
        if not KEY_RE.match(key):
            raise ValueError(f"{origin}:{lineno}: invalid key {key!r}")
        val = val.strip()
        if len(val) >= 2 and val[0] == val[-1] and val[0] in ("'", '"'):
            val = val[1:-1]
        out[key] = val
    return out


def parse_env_file(path: str) -> "OrderedDict[str, str]":
    with open(path, encoding="utf-8-sig") as fh:
        return parse_env_text(fh.read(), path)


def slug_files() -> "list[tuple[str, str]]":
    """Return [(slug, path)] for every models/<model>/<variant>.env, sorted."""
    base = os.path.join(ROOT, "models")
    out = []
    for model in sorted(os.listdir(base)):
        mdir = os.path.join(base, model)
        if not os.path.isdir(mdir):
            continue
        for fn in sorted(os.listdir(mdir)):
            if fn.endswith(".env"):
                out.append((f"{model}/{fn[:-4]}", os.path.join(mdir, fn)))
    return out


def slug_path(slug: str) -> str:
    model, _, variant = slug.partition("/")
    if not variant:
        raise ValueError(f"slug must look like <model>/<variant>, got {slug!r}")
    return os.path.join(ROOT, "models", model, variant + ".env")


def hw_profiles() -> "list[tuple[str, str]]":
    base = os.path.join(ROOT, "profiles", "hardware")
    return [(fn[:-4], os.path.join(base, fn)) for fn in sorted(os.listdir(base)) if fn.endswith(".env")]


def load_hw_profile(pid: str) -> "OrderedDict[str, str]":
    path = os.path.join(ROOT, "profiles", "hardware", pid + ".env")
    if not os.path.exists(path):
        known = ", ".join(p for p, _ in hw_profiles())
        raise ValueError(f"unknown hardware profile {pid!r} (known: {known})")
    return parse_env_file(path)


def config_dir() -> str:
    if os.environ.get("C3_CONFIG_DIR"):
        return os.environ["C3_CONFIG_DIR"]
    if sys.platform == "win32":
        return os.path.join(os.environ.get("APPDATA", os.path.expanduser("~")), "config-3060")
    return os.path.join(os.environ.get("XDG_CONFIG_HOME", os.path.expanduser("~/.config")), "config-3060")


def settings() -> "OrderedDict[str, str]":
    """User settings saved by `c3060 settings set` (config dir/settings.env)."""
    path = os.path.join(config_dir(), "settings.env")
    return parse_env_file(path) if os.path.exists(path) else OrderedDict()


def default_model_dir() -> str:
    if sys.platform == "win32":
        base = os.environ.get("LOCALAPPDATA", os.path.expanduser("~"))
        return os.path.join(base, "config-3060", "models")
    base = os.environ.get("XDG_DATA_HOME", os.path.expanduser("~/.local/share"))
    return os.path.join(base, "config-3060", "models")


def model_dir() -> str:
    return os.environ.get("C3_MODEL_DIR") or settings().get("C3_MODEL_DIR") or default_model_dir()


def repo_dirname(repo: str) -> str:
    """Hugging Face repo id -> folder name under the model dir (owner__name)."""
    return repo.replace("/", "__")


def human_bytes(n: float) -> str:
    for unit, div in (("GiB", 1 << 30), ("MiB", 1 << 20), ("KiB", 1 << 10)):
        if abs(n) >= div:
            return f"{n / div:.2f} {unit}"
    return f"{int(n)} B"
