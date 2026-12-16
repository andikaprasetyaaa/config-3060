#!/usr/bin/env python3
"""config-3060 docs check — every relative link and #anchor in the Markdown files must resolve.

Run: python3 tests/check_docs.py
"""
from __future__ import annotations

import glob
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LINK_RE = re.compile(r"\]\(([^)\s]+)\)|(?:src|href)=\"([^\"]+)\"")
FENCE_RE = re.compile(r"^(```|~~~)")


def github_anchor(heading: str) -> str:
    """Approximate GitHub's heading ids: drop links and punctuation, lowercase, spaces to hyphens."""
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", heading)  # [text](url) -> text
    text = text.strip().lower()
    text = re.sub(r"[^\w\- ]", "", text)  # \w is Unicode-aware, so CJK headings keep their characters
    return text.replace(" ", "-")


def anchors(path: str, cache: "dict[str, set[str]]") -> "set[str]":
    if path not in cache:
        found: "set[str]" = set()
        seen: "dict[str, int]" = {}
        in_fence = False
        with open(path, encoding="utf-8") as fh:
            for line in fh:
                if FENCE_RE.match(line.strip()):
                    in_fence = not in_fence
                    continue
                m = None if in_fence else re.match(r"^#{1,6}\s+(.*?)\s*#*\s*$", line)
                if m:
                    base = github_anchor(m.group(1))
                    n = seen.get(base, 0)
                    seen[base] = n + 1
                    found.add(base if n == 0 else f"{base}-{n}")
        cache[path] = found
    return cache[path]


def main() -> int:
    files = sorted(glob.glob(os.path.join(ROOT, "*.md")) + glob.glob(os.path.join(ROOT, "docs", "*.md")))
    cache: "dict[str, set[str]]" = {}
    problems = 0
    for f in files:
        rel = os.path.relpath(f, ROOT)
        in_fence = False
        with open(f, encoding="utf-8") as fh:
            lines = fh.readlines()
        for lineno, line in enumerate(lines, 1):
            if FENCE_RE.match(line.strip()):
                in_fence = not in_fence
                continue
            if in_fence:
                continue
            for m in LINK_RE.finditer(line):
                target = m.group(1) or m.group(2)
                if re.match(r"^(https?:|mailto:)", target):
                    continue
                path_part, _, anchor = target.partition("#")
                dest = os.path.normpath(os.path.join(os.path.dirname(f), path_part)) if path_part else f
                if not os.path.exists(dest):
                    print(f"{rel}:{lineno}: missing file {target}")
                    problems += 1
                elif anchor and dest.endswith(".md") and anchor not in anchors(dest, cache):
                    print(f"{rel}:{lineno}: no heading #{anchor} in {os.path.relpath(dest, ROOT)}")
                    problems += 1
    print(f"{len(files)} Markdown files, {problems} broken link(s)")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
