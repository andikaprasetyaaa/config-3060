#!/usr/bin/env python3
"""config-3060 catalog maintenance: lint, pin, table.

  catalog.py lint [--online]      validate every slug and hardware profile
  catalog.py pin <slug>|--all     fill C3_HF_REVISION / C3_SHA256 / C3_FILE_BYTES
                                  (and the mmproj twins) from the Hugging Face API
  catalog.py table [--markdown]   print the catalog (used for docs/MODELS.md)
  catalog.py show <slug>          print one slug's merged metadata

Stdlib only. `pin` and `lint --online` need network access to huggingface.co
(or $HF_ENDPOINT).
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
import urllib.error
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import c3lib  # noqa: E402

REQUIRED = ["C3_TITLE", "C3_FAMILY", "C3_LICENSE", "C3_STATUS", "C3_TAGS",
            "C3_MIN_VRAM_MIB", "C3_MIN_MEM_GB", "C3_HF_REPO", "C3_HF_FILE",
            "C3_HF_REVISION", "C3_SHA256", "C3_FILE_BYTES", "LLAMA_ARG_CTX_SIZE"]
STATUSES = {"untested", "verified", "experimental", "deprecated"}
PICKS = {"default", "daily", "quality", "vision", "fast", "bigbrain", "battery",
         "coding", "fim", "embed", "reasoning", "longctx"}
KNOWN_C3 = set(REQUIRED) | {
    "C3_PICK", "C3_ALIAS", "C3_PORT", "C3_EXTRA_ARGS", "C3_MMPROJ_FILE",
    "C3_MMPROJ_SHA256", "C3_MMPROJ_BYTES", "C3_TIER", "C3_NOTES_URL",
    "C3_SLEEP_IDLE_SECONDS", "C3_ROUTER", "C3_MODE",
}
HW_KNOWN_C3 = {
    "C3_HW_ID", "C3_HW_NAME", "C3_HW_VRAM_MIB", "C3_HW_GPU_BW_GBPS", "C3_HW_RAM_GB",
    "C3_HW_RAM_BW_GBPS", "C3_HW_RAM_TYPE", "C3_HW_CUDA_OVERHEAD_MIB",
    "C3_HW_OTHER_VRAM_MIB", "C3_HW_TGP_W", "C3_HW_PCIE", "C3_HW_LAPTOP",
    "C3_HW_MODELS", "C3_DEFAULT_SLUG", "C3_SLEEP_IDLE_SECONDS", "C3_HW_CPU_HINT",
}
KV_TYPES = {"f32", "f16", "bf16", "q8_0", "q4_0", "q4_1", "iq4_nl", "q5_0", "q5_1"}
INT_KEYS = {"C3_MIN_VRAM_MIB", "C3_MIN_MEM_GB", "C3_FILE_BYTES", "C3_MMPROJ_BYTES",
            "C3_PORT", "LLAMA_ARG_CTX_SIZE", "LLAMA_ARG_UBATCH", "LLAMA_ARG_BATCH",
            "LLAMA_ARG_N_PARALLEL", "LLAMA_ARG_CACHE_RAM", "LLAMA_ARG_FIT_TARGET",
            "LLAMA_ARG_TOP_K", "LLAMA_ARG_CACHE_REUSE", "C3_SLEEP_IDLE_SECONDS"}


def valid_env_names() -> set:
    path = os.path.join(c3lib.ROOT, "tools", "llama_arg_env.txt")
    with open(path, encoding="utf-8") as fh:
        return {ln.strip() for ln in fh if ln.strip() and not ln.startswith("#")}


def hf_api(path: str):
    endpoint = os.environ.get("HF_ENDPOINT", "https://huggingface.co").rstrip("/")
    req = urllib.request.Request(f"{endpoint}/api/{path}",
                                 headers={"User-Agent": "config-3060-catalog/1.0"})
    tok = os.environ.get("HF_TOKEN")
    if tok:
        req.add_header("Authorization", f"Bearer {tok}")
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)


def repo_files(repo: str, revision: str = "main") -> "tuple[str, dict]":
    info = hf_api(f"models/{repo}/revision/{revision}?blobs=true")
    files = {}
    for s in info.get("siblings", []):
        lfs = s.get("lfs") or {}
        files[s["rfilename"]] = {"sha256": lfs.get("sha256"), "size": s.get("size") or lfs.get("size")}
    return info["sha"], files


# ------------------------------------------------------------------------------------ lint

def lint_slug(slug: str, path: str, env: dict, names: set, ports: dict) -> "list[str]":
    errs = []
    for k in REQUIRED:
        if not env.get(k):
            errs.append(f"missing {k}")
    for k, v in env.items():
        if k.startswith("LLAMA_ARG_") or k == "LLAMA_API_KEY":
            if k not in names:
                errs.append(f"{k} is not a llama-server env var in this build (typo?)")
        elif k.startswith("C3_"):
            if k not in KNOWN_C3:
                errs.append(f"unknown catalog key {k}")
        else:
            errs.append(f"unexpected key {k} (use LLAMA_ARG_* or C3_*)")
        if " #" in v:
            errs.append(f"{k}: value contains ' #' — inline comments are not allowed")
        if k in INT_KEYS and v and not re.fullmatch(r"-?\d+", v):
            errs.append(f"{k} must be an integer, got {v!r}")
    if env.get("C3_STATUS") and env["C3_STATUS"] not in STATUSES:
        errs.append(f"C3_STATUS must be one of {sorted(STATUSES)}")
    for p in filter(None, env.get("C3_PICK", "").split(",")):
        if p.strip() not in PICKS:
            errs.append(f"unknown C3_PICK value {p!r}")
    for k in ("C3_SHA256", "C3_MMPROJ_SHA256"):
        v = env.get(k)
        if v and not re.fullmatch(r"[0-9a-f]{64}", v):
            errs.append(f"{k} is not a sha256 hex digest")
    rev = env.get("C3_HF_REVISION")
    if rev and not re.fullmatch(r"[0-9a-f]{40}", rev):
        errs.append("C3_HF_REVISION must be a full 40-char commit id (run catalog.py pin)")
    for k in ("LLAMA_ARG_CACHE_TYPE_K", "LLAMA_ARG_CACHE_TYPE_V"):
        if env.get(k) and env[k] not in KV_TYPES:
            errs.append(f"{k}={env[k]} is not a supported KV cache type")
    if bool(env.get("C3_MMPROJ_FILE")) != bool(env.get("C3_MMPROJ_SHA256")):
        errs.append("C3_MMPROJ_FILE and C3_MMPROJ_SHA256 must be set together")
    if "LLAMA_ARG_MODEL" in env or "LLAMA_ARG_MMPROJ" in env:
        errs.append("do not set LLAMA_ARG_MODEL/LLAMA_ARG_MMPROJ in a slug; the launcher derives them")
    if "LLAMA_ARG_HOST" in env or "LLAMA_ARG_PORT" in env:
        errs.append("use C3_BIND / C3_PORT instead of LLAMA_ARG_HOST / LLAMA_ARG_PORT")
    model, variant = slug.split("/", 1)
    if not re.fullmatch(r"[a-z0-9][a-z0-9._-]*", model) or not re.fullmatch(r"[a-z0-9][a-z0-9._-]*", variant):
        errs.append("slug parts must be lowercase [a-z0-9._-]")
    return errs


def cmd_lint(args) -> int:
    names = valid_env_names()
    bad = 0
    ports = {}
    seen_alias = {}
    slugs = c3lib.slug_files()
    for slug, path in slugs:
        try:
            env = c3lib.parse_env_file(path)
        except ValueError as e:
            print(f"✗ {slug}: {e}")
            bad += 1
            continue
        errs = lint_slug(slug, path, env, names, ports)
        alias = env.get("C3_ALIAS") or slug
        if alias in seen_alias:
            errs.append(f"alias {alias!r} also used by {seen_alias[alias]}")
        seen_alias[alias] = slug
        if args.online and not errs:
            try:
                rev, files = repo_files(env["C3_HF_REPO"], env["C3_HF_REVISION"])
                f = files.get(env["C3_HF_FILE"])
                if not f:
                    errs.append(f"{env['C3_HF_FILE']} not found in {env['C3_HF_REPO']}@{rev[:10]}")
                elif f["sha256"] != env["C3_SHA256"] or str(f["size"]) != env["C3_FILE_BYTES"]:
                    errs.append("sha256/size differ from the Hub (re-pin?)")
                mm = env.get("C3_MMPROJ_FILE")
                if mm:
                    fm = files.get(mm)
                    if not fm or fm["sha256"] != env.get("C3_MMPROJ_SHA256"):
                        errs.append(f"mmproj {mm} missing or sha256 differs")
            except (urllib.error.URLError, KeyError) as e:
                errs.append(f"online check failed: {e}")
        if errs:
            bad += 1
            print(f"✗ {slug}")
            for e in errs:
                print(f"    - {e}")
        else:
            print(f"✓ {slug}")
    for pid, path in c3lib.hw_profiles():
        env = c3lib.parse_env_file(path)
        errs = []
        for k, v in env.items():
            if k.startswith("LLAMA_ARG_") and k not in names:
                errs.append(f"{k} is not a llama-server env var")
            elif k.startswith("C3_") and k not in HW_KNOWN_C3 and k not in KNOWN_C3:
                errs.append(f"unknown hardware key {k}")
            if " #" in v:
                errs.append(f"{k}: inline comment in value")
        if env.get("C3_HW_ID") != pid:
            errs.append("C3_HW_ID must equal the file name")
        ds = env.get("C3_DEFAULT_SLUG")
        if ds and not os.path.exists(c3lib.slug_path(ds)):
            errs.append(f"C3_DEFAULT_SLUG {ds} does not exist")
        if errs:
            bad += 1
            print(f"✗ profile {pid}")
            for e in errs:
                print(f"    - {e}")
        else:
            print(f"✓ profile {pid}")
    base = os.path.join(c3lib.ROOT, "profiles", "base.env")
    for k in c3lib.parse_env_file(base):
        if k.startswith("LLAMA_ARG_") and k not in names:
            print(f"✗ base.env: {k} is not a llama-server env var")
            bad += 1
    print(f"\n{len(slugs)} slugs, {bad} with problems")
    return 1 if bad else 0


# ------------------------------------------------------------------------------------ pin

def _set_line(text: str, key: str, value: str) -> str:
    pat = re.compile(rf"^{re.escape(key)}=.*$", re.M)
    if pat.search(text):
        return pat.sub(f"{key}={value}", text, count=1)
    # insert after C3_HF_FILE (or at the end of the C3 block)
    anchor = re.compile(r"^C3_HF_FILE=.*$", re.M)
    m = anchor.search(text)
    if m:
        return text[:m.end()] + f"\n{key}={value}" + text[m.end():]
    return text.rstrip("\n") + f"\n{key}={value}\n"


def cmd_pin(args) -> int:
    targets = c3lib.slug_files() if args.all else [(s, c3lib.slug_path(s)) for s in args.slugs]
    cache = {}
    rc = 0
    for slug, path in targets:
        env = c3lib.parse_env_file(path)
        repo = env["C3_HF_REPO"]
        rev_req = args.revision or "main"
        key = (repo, rev_req)
        if key not in cache:
            cache[key] = repo_files(repo, rev_req)
        rev, files = cache[key]
        f = files.get(env["C3_HF_FILE"])
        if not f or not f["sha256"]:
            print(f"✗ {slug}: {env['C3_HF_FILE']} not found (or not LFS) in {repo}")
            rc = 1
            continue
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
        text = _set_line(text, "C3_HF_REVISION", rev)
        text = _set_line(text, "C3_SHA256", f["sha256"])
        text = _set_line(text, "C3_FILE_BYTES", str(f["size"]))
        mm = env.get("C3_MMPROJ_FILE")
        if mm:
            fm = files.get(mm)
            if not fm:
                print(f"✗ {slug}: mmproj {mm} not found in {repo}")
                rc = 1
                continue
            text = _set_line(text, "C3_MMPROJ_SHA256", fm["sha256"])
            text = _set_line(text, "C3_MMPROJ_BYTES", str(fm["size"]))
        with open(path, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(text)
        print(f"✓ {slug}: {repo}@{rev[:10]} {f['size'] / 1e9:.2f} GB")
    return rc


# ------------------------------------------------------------------------------------ table

STATUS_ICON = {"untested": "🧪", "verified": "✅", "experimental": "⚗️", "deprecated": "🗑️"}


def cmd_table(args) -> int:
    rows = []
    for slug, path in c3lib.slug_files():
        env = c3lib.parse_env_file(path)
        size = int(env.get("C3_FILE_BYTES") or 0) + int(env.get("C3_MMPROJ_BYTES") or 0)
        vram = int(env.get("C3_MIN_VRAM_MIB") or 0)
        tier = "6 GB" if vram <= 6200 else ("8 GB" if vram <= 8400 else "12 GB")
        rows.append((slug, env, size, tier))
    if args.markdown:
        print("| Slug | What it is | Download | Context | Needs | Status |")
        print("|---|---|---:|---:|---|:---:|")
        for slug, env, size, tier in rows:
            mem = env.get("C3_MIN_MEM_GB")
            needs = f"{tier} VRAM" + (f", VRAM+RAM ≥ {mem} GB" if mem and int(mem) > 16 else "")
            pick = env.get("C3_PICK", "")
            star = " ⭐" if "default" in pick else ""
            print(f"| `{slug}`{star} | {env['C3_TITLE']} | {size / 1e9:.1f} GB | "
                  f"{int(env['LLAMA_ARG_CTX_SIZE']) // 1024}K | {needs} | "
                  f"{STATUS_ICON.get(env['C3_STATUS'], '?')} |")
    else:
        for slug, env, size, tier in rows:
            print(f"{slug:36s} {size / 1e9:5.1f} GB  {tier:5s}  {env['C3_STATUS']:9s} {env['C3_TITLE']}")
    return 0


def cmd_show(args) -> int:
    env = c3lib.parse_env_file(c3lib.slug_path(args.slug))
    for k, v in env.items():
        print(f"{k}={v}")
    return 0


def main(argv=None) -> int:
    c3lib.safe_stdio()
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("lint")
    p.add_argument("--online", action="store_true", help="also check files/hashes against the Hub")
    p.set_defaults(fn=cmd_lint)
    p = sub.add_parser("pin")
    p.add_argument("slugs", nargs="*")
    p.add_argument("--all", action="store_true")
    p.add_argument("--revision", help="pin to this branch/commit instead of main")
    p.set_defaults(fn=cmd_pin)
    p = sub.add_parser("table")
    p.add_argument("--markdown", action="store_true")
    p.set_defaults(fn=cmd_table)
    p = sub.add_parser("show")
    p.add_argument("slug")
    p.set_defaults(fn=cmd_show)
    args = ap.parse_args(argv)
    if args.cmd == "pin" and not (args.all or args.slugs):
        ap.error("pin needs slugs or --all")
    return args.fn(args)


if __name__ == "__main__":
    sys.exit(main())
