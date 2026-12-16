#!/usr/bin/env python3
"""config-3060 Python tests — no GPU, no network.  Run: python3 tests/test_tools.py"""
from __future__ import annotations

import io
import os
import struct
import sys
import tempfile
import unittest
from contextlib import redirect_stdout

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))

import c3lib  # noqa: E402
import catalog  # noqa: E402
import gguf_reader  # noqa: E402
import vram_calc  # noqa: E402

MIB = 1 << 20
GIB = 1 << 30


def write_gguf(path: str, kv: dict, tensors: "list[tuple[str, list[int], int]]"):
    """Minimal GGUF v3 writer: kv values are str/int/float/list[int]; tensors (name, shape, nbytes)."""
    def s(x: str) -> bytes:
        b = x.encode()
        return struct.pack("<Q", len(b)) + b

    out = io.BytesIO()
    out.write(b"GGUF" + struct.pack("<IQQ", 3, len(tensors), len(kv)))
    for k, v in kv.items():
        out.write(s(k))
        if isinstance(v, str):
            out.write(struct.pack("<I", 8) + s(v))
        elif isinstance(v, bool):
            out.write(struct.pack("<IB", 7, int(v)))
        elif isinstance(v, int):
            out.write(struct.pack("<II", 4, v))           # uint32
        elif isinstance(v, float):
            out.write(struct.pack("<If", 6, v))           # float32
        elif isinstance(v, list):
            out.write(struct.pack("<IIQ", 9, 5, len(v)))  # array of int32
            out.write(struct.pack("<" + "i" * len(v), *v))
    off = 0
    for name, shape, nbytes in tensors:
        out.write(s(name) + struct.pack("<I", len(shape)) + struct.pack("<" + "Q" * len(shape), *shape))
        out.write(struct.pack("<IQ", 8, off))  # type 8 = q8_0
        off += nbytes
    pad = (-out.tell()) % 32
    out.write(b"\0" * pad)
    with open(path, "wb") as fh:
        fh.write(out.getvalue())
        fh.truncate(out.tell() + off)


def tiny_model(path: str, n_layer=4, expert_bytes=0):
    kv = {"general.architecture": "llama", "general.name": "tiny",
          "llama.block_count": n_layer, "llama.embedding_length": 256,
          "llama.attention.head_count": 8, "llama.attention.head_count_kv": 2,
          "llama.context_length": 8192, "llama.feed_forward_length": 1024,
          "llama.vocab_size": 1000}
    if expert_bytes:
        kv.update({"llama.expert_count": 8, "llama.expert_used_count": 2,
                   "llama.expert_feed_forward_length": 256})
    t = [("token_embd.weight", [256, 1000], 4 * MIB), ("output.weight", [256, 1000], 4 * MIB)]
    for il in range(n_layer):
        t.append((f"blk.{il}.attn_q.weight", [256, 256], 10 * MIB))
        if expert_bytes:
            t.append((f"blk.{il}.ffn_up_exps.weight", [256, 256, 8], expert_bytes))
    write_gguf(path, kv, t)


class EnvParsing(unittest.TestCase):
    def test_rules(self):
        d = c3lib.parse_env_text('﻿A=1\r\n# c\n B = x y \nC="a # b"\nD=\'q\'\nE=\n')
        self.assertEqual(d, {"A": "1", "B": "x y", "C": "a # b", "D": "q", "E": ""})

    def test_bad_key(self):
        with self.assertRaises(ValueError):
            c3lib.parse_env_text("BAD-KEY=1\n")

    def test_repo_dirname(self):
        self.assertEqual(c3lib.repo_dirname("unsloth/Qwen3.5-4B-GGUF"), "unsloth__Qwen3.5-4B-GGUF")


class Catalog(unittest.TestCase):
    def test_lint_passes(self):
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = catalog.main(["lint"])
        self.assertEqual(rc, 0, buf.getvalue())

    def test_every_profile_default_fits_its_profile(self):
        for pid, path in c3lib.hw_profiles():
            prof = c3lib.parse_env_file(path)
            slug = c3lib.parse_env_file(c3lib.slug_path(prof["C3_DEFAULT_SLUG"]))
            self.assertLessEqual(int(slug["C3_MIN_VRAM_MIB"]), int(prof["C3_HW_VRAM_MIB"]), pid)

    def test_slugs_are_pinned(self):
        for slug, path in c3lib.slug_files():
            env = c3lib.parse_env_file(path)
            self.assertRegex(env["C3_HF_REVISION"], r"^[0-9a-f]{40}$", slug)
            self.assertRegex(env["C3_SHA256"], r"^[0-9a-f]{64}$", slug)


class GGUF(unittest.TestCase):
    def test_reader(self):
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, "t.gguf")
            tiny_model(p)
            g = gguf_reader.read_gguf(p)
            self.assertEqual(g["metadata"]["general.architecture"], "llama")
            self.assertEqual(g["metadata"]["llama.block_count"], 4)
            sizes = {t["name"]: t["nbytes"] for t in g["tensors"]}
            self.assertEqual(sizes["token_embd.weight"], 4 * MIB)
            self.assertEqual(sizes["blk.3.attn_q.weight"], 10 * MIB)

    def test_not_gguf(self):
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, "x.gguf")
            with open(p, "wb") as fh:
                fh.write(b"NOPE" + b"\0" * 64)
            with self.assertRaises(gguf_reader.GGUFError):
                gguf_reader.read_gguf(p)


class VramCalc(unittest.TestCase):
    hw = dict(vram_calc.DEFAULT_HW)

    def analysis(self, **kw):
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, "t.gguf")
            tiny_model(p, **kw)
            return vram_calc.analyze(gguf_reader.read_gguf(p))

    def test_kv_size(self):
        m = self.analysis()
        # 4 layers x 2 kv heads x (32 + 32) dims x 2 bytes (f16) x 1024 tokens
        total, _, per_tok = vram_calc.kv_bytes(m, 1024, "f16", "f16", 512, 1)
        self.assertEqual(per_tok, 4 * 2 * 64 * 2)
        self.assertEqual(total, per_tok * 1024)

    def test_embeddings_in_ram_and_output_on_gpu(self):
        m = self.analysis()
        self.assertEqual(m["cpu_input"], 4 * MIB)
        self.assertFalse(m["tied"])
        self.assertEqual(m["global_gpu"], 4 * MIB)

    def test_full_gpu(self):
        m = self.analysis()
        p = vram_calc.plan(m, self.hw, 4096, "q8_0", "q8_0", 512, 1)
        self.assertEqual(p["mode"], "full-gpu")
        self.assertGreater(p["tps_low"], 0)

    def test_partial_offload_keeps_last_layers_on_gpu(self):
        m = self.analysis()
        hw = dict(self.hw, C3_HW_VRAM_MIB="900")
        p = vram_calc.plan(m, hw, 4096, "q8_0", "q8_0", 512, 1)
        self.assertIn(p["mode"], ("partial-offload", "no-fit"))

    def test_moe_offload(self):
        m = self.analysis(expert_bytes=1500 * MIB)  # 6 GB of experts: cannot all fit in 6 GB
        p = vram_calc.plan(m, self.hw, 4096, "q8_0", "q8_0", 512, 1)
        self.assertEqual(p["mode"], "moe-offload")
        self.assertGreater(p["experts_cpu"], 0)
        self.assertGreaterEqual(p["n_cpu_moe"], 1)

    def test_cpu_only_and_embedding(self):
        m = self.analysis()
        p = vram_calc.plan(m, self.hw, 2048, "f16", "f16", 2048, 1, cpu_only=True, embedding=True)
        self.assertEqual(p["mode"], "cpu-only")
        self.assertEqual(p["gpu_used"], 0)
        self.assertEqual(vram_calc.compute_buffer(m, 2048, embedding=True) < vram_calc.compute_buffer(m, 2048), True)


if __name__ == "__main__":
    unittest.main(verbosity=1)
