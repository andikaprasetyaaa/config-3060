#!/usr/bin/env python3
"""Minimal, dependency-free GGUF header reader.

Reads the metadata key/values and the tensor table of a GGUF file, either from a
local path or from an HTTP(S) URL using Range requests (so a 10 GB model is
inspected by downloading only its header, typically 2-15 MB).

Only the header is parsed; tensor data is never read. Sizes of individual
tensors are derived from the gap between consecutive tensor offsets, so unknown
or future quantization types are handled without a type table.
"""
from __future__ import annotations

import os
import struct
import sys
import urllib.error
import urllib.request

GGUF_MAGIC = b"GGUF"

# GGUF metadata value types
T_UINT8, T_INT8, T_UINT16, T_INT16, T_UINT32, T_INT32, T_FLOAT32, T_BOOL, \
    T_STRING, T_ARRAY, T_UINT64, T_INT64, T_FLOAT64 = range(13)

_SCALARS = {
    T_UINT8: "<B", T_INT8: "<b", T_UINT16: "<H", T_INT16: "<h",
    T_UINT32: "<I", T_INT32: "<i", T_FLOAT32: "<f", T_BOOL: "<?",
    T_UINT64: "<Q", T_INT64: "<q", T_FLOAT64: "<d",
}

# ggml type id -> (name, block size, bytes per block). Used only for display
# and as a fallback; real sizes come from tensor offsets.
GGML_TYPES = {
    0: ("F32", 1, 4), 1: ("F16", 1, 2), 2: ("Q4_0", 32, 18), 3: ("Q4_1", 32, 20),
    6: ("Q5_0", 32, 22), 7: ("Q5_1", 32, 24), 8: ("Q8_0", 32, 34), 9: ("Q8_1", 32, 36),
    10: ("Q2_K", 256, 84), 11: ("Q3_K", 256, 110), 12: ("Q4_K", 256, 144),
    13: ("Q5_K", 256, 176), 14: ("Q6_K", 256, 210), 15: ("Q8_K", 256, 292),
    16: ("IQ2_XXS", 256, 66), 17: ("IQ2_XS", 256, 74), 18: ("IQ3_XXS", 256, 98),
    19: ("IQ1_S", 256, 50), 20: ("IQ4_NL", 32, 18), 21: ("IQ3_S", 256, 110),
    22: ("IQ2_S", 256, 82), 23: ("IQ4_XS", 256, 136), 24: ("I8", 1, 1),
    25: ("I16", 1, 2), 26: ("I32", 1, 4), 27: ("I64", 1, 8), 28: ("F64", 1, 8),
    29: ("IQ1_M", 256, 56), 30: ("BF16", 1, 2), 34: ("TQ1_0", 256, 54),
    35: ("TQ2_0", 256, 66), 39: ("MXFP4", 32, 17),
}

USER_AGENT = "config-3060-gguf-reader/1.0"


class GGUFError(Exception):
    pass


class _Source:
    """Sequential reader over a local file or an HTTP resource (Range requests)."""

    def __init__(self, src: str, token: str | None = None):
        self.src = src
        self.token = token
        self.buf = b""
        self.buf_start = 0
        self.pos = 0
        self.is_http = src.startswith(("http://", "https://"))
        self.chunk = 1 << 20  # first fetch 1 MiB, grows geometrically
        self.size = None
        self.fh = None
        if not self.is_http:
            self.fh = open(src, "rb")
            self.size = os.fstat(self.fh.fileno()).st_size

    def close(self):
        if self.fh:
            self.fh.close()

    def _fetch(self, start: int, length: int) -> bytes:
        if not self.is_http:
            self.fh.seek(start)
            return self.fh.read(length)
        req = urllib.request.Request(self.src, headers={
            "Range": f"bytes={start}-{start + length - 1}",
            "User-Agent": USER_AGENT,
        })
        if self.token:
            req.add_header("Authorization", f"Bearer {self.token}")
        try:
            with urllib.request.urlopen(req, timeout=120) as r:
                cr = r.headers.get("Content-Range")
                if cr and "/" in cr and self.size is None:
                    tail = cr.rsplit("/", 1)[1]
                    if tail.isdigit():
                        self.size = int(tail)
                if r.status == 200:
                    # server ignored Range: read only what we need, never the whole file
                    data = r.read(start + length)
                    return data[start:start + length]
                return r.read()
        except urllib.error.HTTPError as e:
            if e.code == 401:
                raise GGUFError("HTTP 401: repo is gated/private, set HF_TOKEN") from e
            raise GGUFError(f"HTTP {e.code} for {self.src}") from e

    def read(self, n: int) -> bytes:
        end = self.pos + n
        buf_end = self.buf_start + len(self.buf)
        if self.pos < self.buf_start or end > buf_end:
            # refill: keep reading forward with a growing chunk size
            want = max(n, self.chunk)
            self.chunk = min(self.chunk * 2, 16 << 20)
            data = self._fetch(self.pos, want)
            if len(data) < n:
                raise GGUFError("unexpected end of file while reading GGUF header")
            self.buf, self.buf_start = data, self.pos
        off = self.pos - self.buf_start
        out = self.buf[off:off + n]
        self.pos = end
        return out


def _read_scalar(s: _Source, t: int):
    fmt = _SCALARS[t]
    return struct.unpack(fmt, s.read(struct.calcsize(fmt)))[0]


def _read_string(s: _Source) -> str:
    (n,) = struct.unpack("<Q", s.read(8))
    if n > (1 << 26):
        raise GGUFError("implausible string length in GGUF header")
    return s.read(n).decode("utf-8", errors="replace")


def _read_value(s: _Source, t: int, keep_array: bool):
    if t in _SCALARS:
        return _read_scalar(s, t)
    if t == T_STRING:
        return _read_string(s)
    if t == T_ARRAY:
        (et,) = struct.unpack("<I", s.read(4))
        (count,) = struct.unpack("<Q", s.read(8))
        if et in _SCALARS:
            size = struct.calcsize(_SCALARS[et])
            raw = s.read(size * count)
            if not keep_array:
                return {"__array__": True, "type": et, "len": count}
            return list(struct.unpack("<" + _SCALARS[et][1] * count, raw))
        if et == T_STRING:
            if not keep_array:
                for _ in range(count):
                    (n,) = struct.unpack("<Q", s.read(8))
                    s.read(n)
                return {"__array__": True, "type": et, "len": count}
            return [_read_string(s) for _ in range(count)]
        raise GGUFError(f"unsupported nested array type {et}")
    raise GGUFError(f"unknown GGUF value type {t}")


# arrays that are small and useful (per-layer head counts, SWA patterns, ...)
def _keep_array(key: str) -> bool:
    if key.startswith("tokenizer."):
        return False
    return True


def read_gguf(src: str, token: str | None = None) -> dict:
    """Return {'version','metadata','tensors','data_offset','file_size'}.

    tensors: list of dicts {name, shape, type, type_name, offset, nbytes}
    """
    s = _Source(src, token)
    try:
        if s.read(4) != GGUF_MAGIC:
            raise GGUFError(f"{src}: not a GGUF file (bad magic)")
        (version,) = struct.unpack("<I", s.read(4))
        if version < 2:
            raise GGUFError(f"GGUF v{version} is too old")
        (n_tensors,) = struct.unpack("<Q", s.read(8))
        (n_kv,) = struct.unpack("<Q", s.read(8))
        meta = {}
        for _ in range(n_kv):
            key = _read_string(s)
            (t,) = struct.unpack("<I", s.read(4))
            meta[key] = _read_value(s, t, _keep_array(key))
        tensors = []
        for _ in range(n_tensors):
            name = _read_string(s)
            (nd,) = struct.unpack("<I", s.read(4))
            shape = list(struct.unpack("<" + "Q" * nd, s.read(8 * nd)))
            (tt,) = struct.unpack("<I", s.read(4))
            (off,) = struct.unpack("<Q", s.read(8))
            tensors.append({"name": name, "shape": shape, "type": tt,
                            "type_name": GGML_TYPES.get(tt, (f"type{tt}",))[0],
                            "offset": off})
        align = int(meta.get("general.alignment", 32))
        data_offset = (s.pos + align - 1) // align * align
        file_size = s.size
        # derive sizes from offset gaps (robust to unknown quant types)
        order = sorted(range(len(tensors)), key=lambda i: tensors[i]["offset"])
        for j, i in enumerate(order):
            if j + 1 < len(order):
                nxt = tensors[order[j + 1]]["offset"]
                tensors[i]["nbytes"] = nxt - tensors[i]["offset"]
            elif file_size:
                tensors[i]["nbytes"] = file_size - data_offset - tensors[i]["offset"]
            else:
                tensors[i]["nbytes"] = _estimate_nbytes(tensors[i])
        return {"version": version, "metadata": meta, "tensors": tensors,
                "data_offset": data_offset, "file_size": file_size,
                "header_bytes_read": s.pos}
    finally:
        s.close()


def _estimate_nbytes(t: dict) -> int:
    name, blk, bpb = GGML_TYPES.get(t["type"], ("?", 1, 2))
    n = 1
    for d in t["shape"]:
        n *= d
    return n // blk * bpb


def hf_url(repo: str, filename: str, revision: str = "main") -> str:
    endpoint = os.environ.get("HF_ENDPOINT", "https://huggingface.co").rstrip("/")
    return f"{endpoint}/{repo}/resolve/{revision}/{filename}"


def resolve_source(src: str) -> str:
    """Accept a path, a URL, or hf:<owner>/<repo>/<file>[@revision]."""
    if src.startswith("hf:"):
        rest = src[3:]
        rev = "main"
        if "@" in rest:
            rest, rev = rest.rsplit("@", 1)
        parts = rest.split("/")
        if len(parts) < 3:
            raise GGUFError("use hf:<owner>/<repo>/<file.gguf>[@revision]")
        return hf_url("/".join(parts[:2]), "/".join(parts[2:]), rev)
    return src


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("usage: gguf_reader.py <file.gguf|url|hf:owner/repo/file.gguf>", file=sys.stderr)
        sys.exit(2)
    g = read_gguf(resolve_source(sys.argv[1]), os.environ.get("HF_TOKEN"))
    for k, v in g["metadata"].items():
        if isinstance(v, dict) and v.get("__array__"):
            v = f"<array len={v['len']}>"
        elif isinstance(v, list) and len(v) > 16:
            v = f"{v[:16]}… (len={len(v)})"
        elif isinstance(v, str) and (len(v) > 160 or "\n" in v):
            v = repr(v[:120]) + f"… ({len(v)} chars)"
        print(f"{k} = {v}")
    print(f"# tensors={len(g['tensors'])} data_offset={g['data_offset']} "
          f"file_size={g['file_size']} header_read={g['header_bytes_read']}")
