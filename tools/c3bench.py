#!/usr/bin/env python3
"""config-3060 verify + bench for a running llama-server (stdlib only).

  c3bench.py verify --url http://127.0.0.1:8060 [--kind chat|fim|embed] [--vision] [--long]
  c3bench.py bench  --url http://127.0.0.1:8060 [--pp 512,4096] [--tg 256] [--runs 3]

`verify` answers "does it work": health, model list, a chat reply, streaming,
a tool call, and (when asked) vision, a long-context recall test, FIM or
embeddings. `bench` answers "how fast": prompt processing (prefill) and
generation tokens/s straight from llama-server's own `timings`, plus GPU
power/temperature/clock/VRAM sampled with nvidia-smi during the run.

Every number printed by `bench` is a measurement on this machine. Paste the
markdown row into BENCHMARKS.md (with the notes) to share it.
"""
from __future__ import annotations

import argparse
import base64
import datetime as dt
import json
import os
import platform
import shutil
import statistics
import struct
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
import zlib


# ------------------------------------------------------------------------------------ http

class Api:
    def __init__(self, url: str, key: str | None, timeout: float = 600):
        self.url = url.rstrip("/")
        self.key = key
        self.timeout = timeout

    def _req(self, method: str, path: str, body=None, stream=False):
        data = None if body is None else json.dumps(body).encode()
        req = urllib.request.Request(self.url + path, data=data, method=method)
        req.add_header("Content-Type", "application/json")
        if self.key:
            req.add_header("Authorization", f"Bearer {self.key}")
        return urllib.request.urlopen(req, timeout=self.timeout)

    def get(self, path: str):
        with self._req("GET", path) as r:
            return r.status, json.loads(r.read() or b"null")

    def post(self, path: str, body: dict):
        with self._req("POST", path, body) as r:
            return json.loads(r.read())

    def stream(self, path: str, body: dict):
        with self._req("POST", path, body) as r:
            for raw in r:
                line = raw.decode("utf-8", "replace").strip()
                if line.startswith("data:"):
                    yield line[5:].strip()


def http_error_text(e: Exception) -> str:
    if isinstance(e, urllib.error.HTTPError):
        try:
            return f"HTTP {e.code}: {e.read().decode('utf-8', 'replace')[:300]}"
        except Exception:  # noqa: BLE001
            return f"HTTP {e.code}"
    return str(e)


# ------------------------------------------------------------------------------------ verify

class Checks:
    def __init__(self):
        self.failed = 0
        self.warned = 0

    def ok(self, name: str, detail: str = ""):
        print(f"  ✓ {name}" + (f"  ({detail})" if detail else ""))

    def warn(self, name: str, detail: str):
        self.warned += 1
        print(f"  ! {name}: {detail}")

    def fail(self, name: str, detail: str):
        self.failed += 1
        print(f"  ✗ {name}: {detail}")


def tiny_png(rgb=(220, 30, 30), size=64) -> bytes:
    """A solid-colour PNG, built by hand so no imaging library is needed."""
    row = b"\x00" + bytes(rgb) * size
    raw = row * size

    def chunk(tag, payload):
        return (struct.pack(">I", len(payload)) + tag + payload
                + struct.pack(">I", zlib.crc32(tag + payload) & 0xFFFFFFFF))
    ihdr = struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def message_text(resp: dict) -> "tuple[str, str]":
    msg = (resp.get("choices") or [{}])[0].get("message") or {}
    return (msg.get("content") or ""), (msg.get("reasoning_content") or "")


def verify_chat(api: Api, model: str, c: Checks, vision: bool, long_ctx: bool):
    # 1. plain reply
    try:
        t0 = time.time()
        r = api.post("/v1/chat/completions", {
            "model": model, "max_tokens": 2048,
            "messages": [{"role": "user", "content": "Reply with exactly one word: pong"}]})
        text, reasoning = message_text(r)
        tps = (r.get("timings") or {}).get("predicted_per_second")
        detail = f"{time.time() - t0:.1f} s" + (f", {tps:.1f} tok/s" if tps else "")
        if reasoning:
            detail += f", thought for {len(reasoning)} chars first"
        if "pong" in text.lower():
            c.ok("chat reply", detail)
        elif text.strip():
            c.warn("chat reply", f"answered {text.strip()[:60]!r} instead of 'pong' ({detail})")
        else:
            c.fail("chat reply", "empty answer (a thinking model may need more max_tokens)")
    except Exception as e:  # noqa: BLE001
        c.fail("chat reply", http_error_text(e))
        return

    # 2. streaming
    try:
        n, done = 0, False
        for data in api.stream("/v1/chat/completions", {
                "model": model, "stream": True, "max_tokens": 256,
                "messages": [{"role": "user", "content": "Count from 1 to 5."}]}):
            if data == "[DONE]":
                done = True
                break
            n += 1
        if n and done:
            c.ok("streaming", f"{n} chunks")
        else:
            c.fail("streaming", f"{n} chunks, finished={done}")
    except Exception as e:  # noqa: BLE001
        c.fail("streaming", http_error_text(e))

    # 3. tool calling (OpenAI format, parsed by llama-server from the model's template)
    try:
        r = api.post("/v1/chat/completions", {
            "model": model, "max_tokens": 2048,
            "messages": [{"role": "user", "content": "What is the weather in Jakarta right now? Use the tool."}],
            "tools": [{"type": "function", "function": {
                "name": "get_weather", "description": "Current weather for a city",
                "parameters": {"type": "object", "properties": {"city": {"type": "string"}},
                               "required": ["city"]}}}]})
        calls = ((r.get("choices") or [{}])[0].get("message") or {}).get("tool_calls") or []
        if calls and calls[0].get("function", {}).get("name") == "get_weather":
            args = calls[0]["function"].get("arguments") or ""
            if "jakarta" in args.lower():
                c.ok("tool call", f"get_weather({args.strip()})")
            else:
                c.warn("tool call", f"called get_weather with {args!r}")
        else:
            text, _ = message_text(r)
            c.warn("tool call", f"no tool call; answered {text.strip()[:60]!r}")
    except Exception as e:  # noqa: BLE001
        c.fail("tool call", http_error_text(e))

    # 4. vision
    if vision:
        try:
            url = "data:image/png;base64," + base64.b64encode(tiny_png()).decode()
            r = api.post("/v1/chat/completions", {
                "model": model, "max_tokens": 1024,
                "messages": [{"role": "user", "content": [
                    {"type": "text", "text": "What colour fills this image? Answer with one word."},
                    {"type": "image_url", "image_url": {"url": url}}]}]})
            text, _ = message_text(r)
            if "red" in text.lower():
                c.ok("vision", f"saw {text.strip()[:30]!r}")
            else:
                c.warn("vision", f"expected red, got {text.strip()[:60]!r}")
        except Exception as e:  # noqa: BLE001
            c.fail("vision", http_error_text(e))

    # 5. long-context recall
    if long_ctx:
        try:
            props = api.get("/props")[1] or {}
            n_ctx = int(((props.get("default_generation_settings") or {}).get("n_ctx")) or 8192)
            target = min(int(n_ctx * 0.75), 24000)
            filler = ("The committee reviewed the quarterly logistics report, noted the warehouse "
                      "inventory figures, and scheduled the next inspection for the following month. ")
            words = target * 3 // 4  # ~1.33 tokens per word for English prose
            reps = max(1, words // len(filler.split()))
            half = reps // 2
            secret = "AMBER-FALCON-4127"
            doc = filler * half + f"Remember this: the vault code is {secret}. " + filler * (reps - half)
            t0 = time.time()
            r = api.post("/v1/chat/completions", {
                "model": model, "max_tokens": 2048,
                "messages": [{"role": "user", "content": doc + "\n\nWhat is the vault code? Reply with the code only."}]})
            text, _ = message_text(r)
            tim = r.get("timings") or {}
            detail = f"~{tim.get('prompt_n', '?')} tokens, prefill {tim.get('prompt_per_second', 0):.0f} tok/s, {time.time() - t0:.0f} s"
            if secret in text:
                c.ok("long-context recall", detail)
            else:
                c.warn("long-context recall", f"did not find the code ({detail}); answered {text.strip()[:40]!r}")
        except Exception as e:  # noqa: BLE001
            c.fail("long-context recall", http_error_text(e))


def verify_fim(api: Api, c: Checks):
    try:
        r = api.post("/infill", {"input_prefix": "def add(a, b):\n    ",
                                 "input_suffix": "\n\nprint(add(2, 3))\n", "n_predict": 24})
        text = r.get("content", "")
        if "return" in text:
            c.ok("fill-in-the-middle", repr(text.strip()[:40]))
        else:
            c.warn("fill-in-the-middle", f"unexpected completion {text[:60]!r}")
    except Exception as e:  # noqa: BLE001
        c.fail("fill-in-the-middle", http_error_text(e))


def verify_embed(api: Api, model: str, c: Checks):
    try:
        r = api.post("/v1/embeddings", {"model": model, "input": [
            "task: search result | query: how do I cool down a gaming laptop?",
            "title: none | text: Raise the back of the laptop and clean the fans to lower temperatures.",
            "title: none | text: The recipe needs two eggs and a cup of flour."]})
        vecs = [d["embedding"] for d in r["data"]]

        def cos(a, b):
            num = sum(x * y for x, y in zip(a, b))
            return num / ((sum(x * x for x in a) ** 0.5) * (sum(y * y for y in b) ** 0.5) or 1)
        rel, unrel = cos(vecs[0], vecs[1]), cos(vecs[0], vecs[2])
        if rel > unrel:
            c.ok("embeddings", f"dim {len(vecs[0])}, related {rel:.2f} > unrelated {unrel:.2f}")
        else:
            c.warn("embeddings", f"related {rel:.2f} <= unrelated {unrel:.2f}")
    except Exception as e:  # noqa: BLE001
        c.fail("embeddings", http_error_text(e))


def cmd_verify(a) -> int:
    api = Api(a.url, a.api_key, timeout=a.timeout)
    c = Checks()
    try:
        code, body = api.get("/health")
        c.ok("health", "ok") if code == 200 else c.fail("health", f"HTTP {code}")
    except Exception as e:  # noqa: BLE001
        c.fail("health", http_error_text(e))
        print(f"\n✗ the server at {a.url} is not answering")
        return 1
    model = a.model
    try:
        _, models = api.get("/v1/models")
        ids = [m.get("id") for m in (models or {}).get("data", [])]
        if not model and ids:
            model = ids[0]
        c.ok("model list", ", ".join(i for i in ids if i)[:80])
    except Exception as e:  # noqa: BLE001
        c.fail("model list", http_error_text(e))
    model = model or "default"
    if a.kind == "fim":
        verify_fim(api, c)
    elif a.kind == "embed":
        verify_embed(api, model, c)
    else:
        verify_chat(api, model, c, a.vision, a.long)
    print()
    if c.failed:
        print(f"✗ {c.failed} check(s) failed" + (f", {c.warned} warning(s)" if c.warned else ""))
        return 1
    print("✓ all checks passed" + (f" ({c.warned} warning(s): small models do not always follow instructions)" if c.warned else ""))
    return 0


# ------------------------------------------------------------------------------------ bench

class GpuSampler(threading.Thread):
    FIELDS = "power.draw,temperature.gpu,clocks.sm,memory.used,utilization.gpu"

    def __init__(self, gpu: str):
        super().__init__(daemon=True)
        self.gpu = gpu
        self.samples: "list[list[float]]" = []
        self.proc = None

    def run(self):
        exe = shutil.which("nvidia-smi")
        if not exe:
            return
        try:
            self.proc = subprocess.Popen(
                [exe, "-i", self.gpu, f"--query-gpu={self.FIELDS}", "--format=csv,noheader,nounits", "-lms", "500"],
                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
            for line in self.proc.stdout:
                try:
                    self.samples.append([float(x) for x in line.strip().split(",")])
                except ValueError:
                    pass
        except OSError:
            pass

    def stop(self):
        if self.proc:
            self.proc.terminate()

    def summary(self) -> dict:
        if not self.samples:
            return {}
        cols = list(zip(*self.samples))
        busy = [s for s in self.samples if s[4] >= 50] or self.samples
        bcols = list(zip(*busy))
        return {"power_avg_w": round(statistics.mean(bcols[0]), 1), "power_max_w": round(max(cols[0]), 1),
                "temp_max_c": int(max(cols[1])), "sm_clock_avg_mhz": int(statistics.mean(bcols[2])),
                "vram_used_max_mib": int(max(cols[3]))}


def make_tokens(api: Api, n: int) -> "list[int]":
    text = ("In the quiet valley, the river bent around old stone bridges while farmers moved "
            "their carts toward the market, talking about rain, prices, and the coming harvest. ")
    toks = api.post("/tokenize", {"content": text * 4})["tokens"]
    out = []
    while len(out) < n:
        out.extend(toks)
    return out[:n]


def one_run(api: Api, tokens, tg: int) -> dict:
    r = api.post("/completion", {"prompt": tokens, "n_predict": tg, "ignore_eos": True,
                                 "cache_prompt": False, "temperature": 0.0})
    return r.get("timings") or {}


def cmd_bench(a) -> int:
    api = Api(a.url, a.api_key, timeout=a.timeout)
    try:
        props = api.get("/props")[1] or {}
    except Exception as e:  # noqa: BLE001
        print(f"✗ cannot reach {a.url}: {http_error_text(e)}")
        return 1
    n_ctx = int(((props.get("default_generation_settings") or {}).get("n_ctx")) or 0)
    pps = [int(x) for x in a.pp.split(",") if x.strip()]
    if n_ctx:
        dropped = [p for p in pps if p + a.tg > n_ctx]
        pps = [p for p in pps if p + a.tg <= n_ctx]
        if dropped:
            print(f"  (skipping pp{','.join(map(str, dropped))}: context is {n_ctx})")
    if not pps:
        print("✗ nothing to run: every prompt size is larger than the context")
        return 1
    print(f"  server: {props.get('model_alias') or props.get('model_path', '?')} · ctx {n_ctx or '?'} · "
          f"{a.runs} runs + 1 warm-up per size · tg {a.tg}")
    sampler = GpuSampler(a.gpu)
    sampler.start()
    results = {}
    try:
        for pp in pps:
            toks = make_tokens(api, pp)
            one_run(api, toks[: min(64, pp)], 8)  # warm-up (loads a sleeping model, primes kernels)
            runs = []
            for i in range(a.runs):
                t = one_run(api, toks, a.tg)
                runs.append(t)
                print(f"  pp{pp} run {i + 1}: prefill {t.get('prompt_per_second', 0):7.1f} tok/s · "
                      f"generate {t.get('predicted_per_second', 0):6.1f} tok/s")
            results[pp] = {"pp_tps": statistics.median(r.get("prompt_per_second", 0) for r in runs),
                           "tg_tps": statistics.median(r.get("predicted_per_second", 0) for r in runs),
                           "prompt_n": runs[-1].get("prompt_n")}
    except Exception as e:  # noqa: BLE001
        print(f"✗ bench failed: {http_error_text(e)}")
        return 1
    finally:
        sampler.stop()
        time.sleep(0.6)
    gpu = sampler.summary()

    print()
    print("  size     prefill tok/s   generate tok/s")
    for pp, r in results.items():
        print(f"  pp{pp:<6} {r['pp_tps']:13.1f}   {r['tg_tps']:14.1f}")
    if gpu:
        print(f"  GPU: {gpu['power_avg_w']} W avg (max {gpu['power_max_w']}), {gpu['temp_max_c']} °C max, "
              f"{gpu['sm_clock_avg_mhz']} MHz avg, {gpu['vram_used_max_mib']} MiB VRAM peak")

    first = results[pps[0]]
    tg_short = first["tg_tps"]
    pp_cols = " · ".join(f"pp{p} {r['pp_tps']:.0f}" for p, r in results.items())
    row = (f"| {dt.date.today()} | {a.machine or '?'} | `{a.slug or '?'}` | {a.engine or '?'} | "
           f"{n_ctx // 1024 if n_ctx else '?'}K | {pp_cols} | {tg_short:.1f} | "
           f"{gpu.get('vram_used_max_mib', '?')} MiB | {gpu.get('power_avg_w', '?')} W · {gpu.get('temp_max_c', '?')} °C | "
           f"{a.notes or ''} |")
    print("\n  Markdown row for BENCHMARKS.md:")
    print("  " + row)

    if a.json:
        os.makedirs(os.path.dirname(os.path.abspath(a.json)), exist_ok=True)
        with open(a.json, "w", encoding="utf-8") as fh:
            json.dump({"date": dt.datetime.now().isoformat(timespec="seconds"), "slug": a.slug,
                       "machine": a.machine, "engine": a.engine, "n_ctx": n_ctx, "tg": a.tg,
                       "runs": a.runs, "results": results, "gpu": gpu,
                       "host": {"os": platform.platform(), "python": platform.python_version()},
                       "props_build": props.get("build_info")}, fh, indent=2)
        print(f"  saved {a.json}")
    return 0


def main(argv=None) -> int:
    for stream in (sys.stdout, sys.stderr):  # '?' instead of a crash on consoles without UTF-8 (Windows code pages)
        try:
            stream.reconfigure(errors="replace")  # type: ignore[attr-defined]
        except (AttributeError, ValueError):
            pass
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    for name in ("verify", "bench"):
        p = sub.add_parser(name)
        p.add_argument("--url", default="http://127.0.0.1:8060")
        p.add_argument("--api-key", default=os.environ.get("LLAMA_API_KEY"))
        p.add_argument("--model", help="model name to request (default: the first in /v1/models)")
        p.add_argument("--timeout", type=float, default=900)
        if name == "verify":
            p.add_argument("--kind", choices=("chat", "fim", "embed"), default="chat")
            p.add_argument("--vision", action="store_true", help="also send an image")
            p.add_argument("--long", action="store_true", help="also run a long-context recall test")
            p.set_defaults(fn=cmd_verify)
        else:
            p.add_argument("--pp", default="512,4096", help="prompt sizes in tokens, comma-separated")
            p.add_argument("--tg", type=int, default=256, help="tokens to generate per run")
            p.add_argument("--runs", type=int, default=3)
            p.add_argument("--gpu", default=os.environ.get("C3_GPU", "0"))
            p.add_argument("--slug")
            p.add_argument("--machine")
            p.add_argument("--engine")
            p.add_argument("--notes")
            p.add_argument("--json", help="write the full result here")
            p.set_defaults(fn=cmd_bench)
    a = ap.parse_args(argv)
    return a.fn(a)


if __name__ == "__main__":
    sys.exit(main())
