#!/usr/bin/env python3
"""config-3060 VRAM / RAM / speed estimator for GGUF models on small NVIDIA GPUs.

Reads only the GGUF header (locally, or from Hugging Face with HTTP Range
requests) and models how llama.cpp places the model:

  * input embedding tables (token_embd, per-layer embeddings) stay in system RAM
  * a tied output head is duplicated onto the GPU
  * KV cache is sized per layer: full-attention layers hold the whole context,
    sliding-window layers hold only the window, layers that share KV or are
    recurrent (DeltaNet / short-conv) hold none
  * with --fit, MoE expert weights move to RAM first, then whole layers

Everything printed here is an ESTIMATE from a model of llama.cpp, not a
measurement. The real numbers are in the llama-server log
(`c3060 launch` prints them) and in `c3060 bench`.

Examples:
  vram_calc.py hf:unsloth/Qwen3.5-4B-GGUF/Qwen3.5-4B-Q6_K.gguf --ctx 65536
  vram_calc.py --slug qwen3.5-4b/q6k --hw legion5-gen6-rtx3060
  vram_calc.py --all --hw rtx3060-12gb --markdown
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import c3lib  # noqa: E402
from gguf_reader import GGUFError, hf_url, read_gguf, resolve_source  # noqa: E402

CACHE_VERSION = 2  # bump when analyze() output changes
MIB = 1 << 20
GIB = 1 << 30
KV_BYTES = {
    "f32": 4.0, "f16": 2.0, "bf16": 2.0, "q8_0": 34 / 32, "q5_1": 24 / 32,
    "q5_0": 22 / 32, "q4_1": 20 / 32, "q4_0": 18 / 32, "iq4_nl": 18 / 32,
}
EXPERT_RE = re.compile(r"^blk\.(\d+)\.ffn_(gate|up|down|gate_up)_exps\.")
LAYER_RE = re.compile(r"^blk\.(\d+)\.")
CPU_INPUT = {"token_embd.weight", "per_layer_token_embd.weight",
             "token_types.weight", "position_embd.weight"}
# encoder-only / embedding architectures: no LM head, no logits, no KV cache
EMBED_ARCHS = {"bert", "nomic-bert", "nomic-bert-moe", "jina-bert-v2", "jina-bert-v3",
               "neo-bert", "modern-bert", "gemma-embedding", "t5encoder"}
TRUTHY = {"1", "true", "on", "enabled", "yes"}

# defaults = RTX 3060 Laptop GPU (Legion 5) in hybrid mode; override per --hw/flags
DEFAULT_HW = {
    "C3_HW_VRAM_MIB": "6144", "C3_HW_GPU_BW_GBPS": "336", "C3_HW_RAM_GB": "16",
    "C3_HW_RAM_BW_GBPS": "51.2", "C3_HW_CUDA_OVERHEAD_MIB": "320",
    "C3_HW_OTHER_VRAM_MIB": "0", "LLAMA_ARG_FIT_TARGET": "512",
    "LLAMA_ARG_UBATCH": "512",
}


# --------------------------------------------------------------------------- model analysis

def _pl(v, il, default=None):
    if isinstance(v, list):
        return v[il] if il < len(v) else default
    return default if v is None else v


def analyze(g: dict) -> dict:
    meta, tensors = g["metadata"], g["tensors"]
    arch = meta.get("general.architecture", "?")

    def get(k, d=None):
        return meta.get(f"{arch}.{k}", d)

    n_layer = int(get("block_count", 0))
    n_embd = int(get("embedding_length", 0))
    n_head = get("attention.head_count", 0)
    n_head_kv = get("attention.head_count_kv", n_head)
    k_len, v_len = get("attention.key_length"), get("attention.value_length")
    k_swa, v_swa = get("attention.key_length_swa"), get("attention.value_length_swa")
    swa = int(get("attention.sliding_window", 0) or 0)
    pattern = get("attention.sliding_window_pattern")
    fai = get("full_attention_interval")
    shared = int(get("attention.shared_kv_layers", 0) or 0)

    layers = []
    for il in range(n_layer):
        nh = int(_pl(n_head, il, 0) or 0)
        nkv = _pl(n_head_kv, il, nh)
        nkv = int(nh if nkv is None else nkv)
        attn = nkv > 0
        if fai:
            attn = attn and ((il + 1) % int(fai) == 0)
        owns = attn and not (shared and il >= n_layer - shared)
        is_swa = False
        if swa and attn:
            if isinstance(pattern, list):
                is_swa = bool(pattern[il]) if il < len(pattern) else False
            elif isinstance(pattern, int) and pattern > 0:
                is_swa = (il % pattern) < (pattern - 1)
            elif arch == "gpt-oss":
                is_swa = il % 2 == 0
        kl = (k_swa if (is_swa and k_swa) else k_len) or (n_embd // nh if nh else 0)
        vl = (v_swa if (is_swa and v_swa) else v_len) or kl
        layers.append({"attn": attn, "owns_kv": owns, "swa": is_swa,
                       "n_kv": nkv, "k": int(kl), "v": int(vl)})

    # recurrent / conv state (fixed size per sequence, independent of context)
    rec_per_seq = 0
    n_rec = sum(1 for L in layers if not L["attn"])
    if arch in ("qwen35", "qwen35moe", "qwen3next") and n_rec:
        d_conv = int(get("ssm.conv_kernel", 4))
        d_state = int(get("ssm.state_size", 128))
        n_group = int(get("ssm.group_count", 16))
        d_inner = int(get("ssm.inner_size", 0))
        rec_per_seq = n_rec * ((d_conv - 1) * (d_inner + 2 * n_group * d_state) + d_state * d_inner) * 4
    elif arch.startswith("lfm2") and n_rec:
        rec_per_seq = n_rec * int(get("shortconv.l_cache", 3)) * n_embd * 4

    tok = meta.get("tokenizer.ggml.tokens")
    vocab = int(get("vocab_size", 0) or (tok.get("len") if isinstance(tok, dict) else 0) or 0)
    n_ff = get("feed_forward_length", 0)
    n_ff = max(n_ff) if isinstance(n_ff, list) else int(n_ff or 0)
    n_expert = int(get("expert_count", 0) or 0)
    n_used = int(get("expert_used_count", 0) or 0)
    ff_exp = int(get("expert_feed_forward_length", 0) or 0)
    ff_shared = int(get("expert_shared_feed_forward_length", 0) or 0)

    by_name = {t["name"]: t for t in tensors}
    tied = "output.weight" not in by_name
    cpu_input = sum(t["nbytes"] for t in tensors if t["name"] in CPU_INPUT)
    tok_embd = by_name.get("token_embd.weight", {}).get("nbytes", 0)
    layer_dense = [0] * n_layer
    layer_expert = [0] * n_layer
    global_gpu = tok_embd if tied else 0  # tied head: duplicated onto the GPU
    for t in tensors:
        if t["name"] in CPU_INPUT:
            continue
        m = LAYER_RE.match(t["name"])
        if m and int(m.group(1)) < n_layer:
            il = int(m.group(1))
            if EXPERT_RE.match(t["name"]):
                layer_expert[il] += t["nbytes"]
            else:
                layer_dense[il] += t["nbytes"]
        else:
            global_gpu += t["nbytes"]  # output, output_norm, rope tables, nextn/mtp extras

    total_file = g["file_size"] or (g["data_offset"] + sum(t["nbytes"] for t in tensors))
    return {
        "arch": arch, "name": meta.get("general.name", ""), "n_layer": n_layer,
        "n_embd": n_embd, "vocab": vocab, "n_ff": n_ff, "n_expert": n_expert,
        "n_used": n_used, "ff_exp": ff_exp, "ff_shared": ff_shared,
        "ctx_train": int(get("context_length", 0) or 0), "swa": swa,
        "layers": layers, "rec_per_seq": rec_per_seq, "tied": tied,
        "cpu_input": cpu_input, "global_gpu": global_gpu, "tok_embd": tok_embd,
        "layer_dense": layer_dense, "layer_expert": layer_expert,
        "file_bytes": total_file,
        "params_b": _params_estimate(tensors),
    }


def _tok_embd_bytes(m: dict) -> int:
    return int(m.get("tok_embd", 0))


def _params_estimate(tensors) -> float:
    n = 0
    for t in tensors:
        p = 1
        for d in t["shape"]:
            p *= d
        n += p
    return n / 1e9


def kv_bytes(m: dict, ctx: int, ctk: str, ctv: str, ubatch: int, n_par: int):
    """Return (total_kv_bytes, per_layer_list, bytes_per_token_full_layers)."""
    bk, bv = KV_BYTES[ctk], KV_BYTES[ctv]
    per_layer = []
    per_tok_full = 0.0
    for L in m["layers"]:
        if not L["owns_kv"]:
            per_layer.append(0)
            continue
        cells = ctx
        if L["swa"] and m["swa"]:
            pad = 256
            cells = min(ctx, ((m["swa"] * n_par + ubatch + pad - 1) // pad) * pad)
        b = cells * L["n_kv"] * (L["k"] * bk + L["v"] * bv)
        per_layer.append(b)
        if not L["swa"]:
            per_tok_full += L["n_kv"] * (L["k"] * bk + L["v"] * bv)
    return sum(per_layer), per_layer, per_tok_full


def compute_buffer(m: dict, ubatch: int, embedding: bool = False) -> int:
    """Rough CUDA compute-buffer size: logits + activations + scratch."""
    logits = 0 if embedding else ubatch * m["vocab"] * 4
    if m["n_expert"]:
        ffw = m["ff_exp"] * m["n_used"] + m["ff_shared"]
    else:
        ffw = m["n_ff"]
    act = ubatch * 4 * (10 * m["n_embd"] + 3 * ffw)
    return int(logits + act + 64 * MIB)


# --------------------------------------------------------------------------- placement plan

def plan(m: dict, hw: dict, ctx: int, ctk: str, ctv: str, ubatch: int, n_par: int,
         mmproj_bytes: int = 0, mmproj_gpu: bool = True, cache_ram_mib: int = 1024,
         cpu_only: bool = False, embedding: bool = False) -> dict:
    vram = int(hw["C3_HW_VRAM_MIB"]) * MIB
    budget = (vram - int(hw["C3_HW_CUDA_OVERHEAD_MIB"]) * MIB
              - int(hw.get("LLAMA_ARG_FIT_TARGET", 512)) * MIB
              - int(hw.get("C3_HW_OTHER_VRAM_MIB", 0)) * MIB)
    embedding = embedding or m["arch"] in EMBED_ARCHS
    if m["arch"] in EMBED_ARCHS:
        kv_total, kv_layer, kv_tok = 0, [0] * m["n_layer"], 0.0
    else:
        kv_total, kv_layer, kv_tok = kv_bytes(m, ctx, ctk, ctv, ubatch, n_par)
    rec = m["rec_per_seq"] * n_par
    cbuf = compute_buffer(m, ubatch, embedding)
    mm_gpu = int(mmproj_bytes * 1.25 + 150 * MIB) if (mmproj_bytes and mmproj_gpu) else 0
    mm_cpu = mmproj_bytes if (mmproj_bytes and not mmproj_gpu) else 0
    dense_total = sum(m["layer_dense"])
    expert_total = sum(m["layer_expert"])
    head = m["global_gpu"]
    if embedding and m["tied"]:
        # no LM head: the tied token_embd copy is never made
        head = max(0, head - _tok_embd_bytes(m))
    fixed_gpu = head + cbuf + mm_gpu + rec
    full_need = fixed_gpu + dense_total + expert_total + kv_total

    res = {"budget": budget, "kv": kv_total, "kv_per_token_full": kv_tok, "compute": cbuf,
           "mmproj_gpu": mm_gpu, "recurrent": rec, "full_need": full_need,
           "cpu_input": m["cpu_input"], "experts_cpu": 0, "layers_cpu": 0,
           "dense_cpu": 0, "kv_cpu": 0, "embedding": embedding, "head_gpu": head}
    if cpu_only:
        # LLAMA_ARG_DEVICE=none: weights, KV and compute buffers all live in RAM
        res.update(mode="cpu-only", gpu_used=0, layers_cpu=m["n_layer"],
                   dense_cpu=dense_total + expert_total + head, kv_cpu=kv_total + rec + cbuf)
    elif full_need <= budget:
        res["mode"] = "full-gpu"
        res["gpu_used"] = full_need
    elif m["n_expert"] and expert_total:
        base = fixed_gpu + dense_total + kv_total
        if base > budget:
            res["mode"] = "no-fit"
            res["gpu_used"] = base
        else:
            room = budget - base
            cpu_exp = expert_total - room
            # --n-cpu-moe N keeps the experts of the FIRST N layers in RAM
            acc, n = 0, 0
            while acc < cpu_exp and n < m["n_layer"]:
                acc += m["layer_expert"][n]
                n += 1
            res.update(mode="moe-offload", experts_cpu=acc, n_cpu_moe=n,
                       gpu_used=base + expert_total - acc)
    else:
        # dense: --fit / -ngl offloads whole layers; the LAST layers go to the GPU
        avail = budget - fixed_gpu
        gpu_layers, used = 0, 0
        for il in reversed(range(m["n_layer"])):
            cost = m["layer_dense"][il] + m["layer_expert"][il] + kv_layer[il]
            if used + cost > avail:
                break
            used += cost
            gpu_layers += 1
        n_cpu = m["n_layer"] - gpu_layers
        dense_cpu = sum(m["layer_dense"][:n_cpu]) + sum(m["layer_expert"][:n_cpu])
        res.update(mode="no-fit" if gpu_layers == 0 else "partial-offload",
                   layers_cpu=n_cpu, dense_cpu=dense_cpu, kv_cpu=sum(kv_layer[:n_cpu]),
                   gpu_used=fixed_gpu + used)
    res["ram_model"] = (m["cpu_input"] + res["experts_cpu"] + res["dense_cpu"]
                        + res["kv_cpu"] + mm_cpu)
    res["ram_total"] = res["ram_model"] + cache_ram_mib * MIB
    res.update(_speed(m, hw, res, ctk, ctv))
    return res


def _speed(m: dict, hw: dict, res: dict, ctk: str, ctv: str, chat_tokens: int = 4096) -> dict:
    """Bandwidth model of decode speed. Returns a (low, high) tokens/s band.

    Decode on these cards is memory-bound: every generated token streams the
    weights it touches (all dense weights, only the active experts) plus the
    KV cache once. Time = bytes on GPU / GPU bandwidth + bytes in RAM / RAM
    bandwidth, with an efficiency factor and a small per-token overhead.
    """
    gpu_bw = float(hw["C3_HW_GPU_BW_GBPS"]) * 1e9
    ram_bw = float(hw["C3_HW_RAM_BW_GBPS"]) * 1e9
    frac = (m["n_used"] / m["n_expert"]) if m["n_expert"] else 1.0
    if res.get("embedding") or res["mode"] == "no-fit":
        return {"tps_high": 0.0, "tps_low": 0.0, "bytes_per_token_gpu": 0, "bytes_per_token_cpu": 0}
    if res["mode"] == "cpu-only":
        cpu_read = (m["global_gpu"] + sum(m["layer_dense"]) + sum(m["layer_expert"]) * frac
                    + res["kv_per_token_full"] * chat_tokens)
        return {"tps_high": 1.0 / (0.002 + cpu_read / (ram_bw * 0.60)),
                "tps_low": 1.0 / (0.004 + cpu_read / (ram_bw * 0.40)),
                "bytes_per_token_gpu": 0, "bytes_per_token_cpu": cpu_read}
    expert_total = sum(m["layer_expert"])
    dense_total = sum(m["layer_dense"])
    partial = res["mode"] == "partial-offload"
    if partial:
        n_cpu = res["layers_cpu"]
        exp_gpu = expert_total - sum(m["layer_expert"][:n_cpu])
        dense_gpu = dense_total - sum(m["layer_dense"][:n_cpu])
        cpu_read = res["dense_cpu"]  # dense layers in RAM are read whole
    else:
        exp_gpu = expert_total - res["experts_cpu"]
        dense_gpu = dense_total
        cpu_read = res["experts_cpu"] * frac
    kv_read = res["kv_per_token_full"] * chat_tokens  # KV streamed at a ~4K-token chat
    gpu_read = m["global_gpu"] + dense_gpu + exp_gpu * frac + kv_read
    # every layer whose experts live in RAM adds a GPU->CPU->GPU round trip per token
    hops = res.get("n_cpu_moe", 0) if res["mode"] == "moe-offload" else (1 if partial else 0)
    out = {}
    for tag, eg, er, ovh, hop in (("tps_high", 0.72, 0.60, 0.0008, 0.00006),
                                  ("tps_low", 0.50, 0.40, 0.0015, 0.00012)):
        t = ovh + hops * hop + gpu_read / (gpu_bw * eg) + cpu_read / (ram_bw * er)
        out[tag] = 1.0 / t if t > 0 else 0.0
    out["bytes_per_token_gpu"] = gpu_read
    out["bytes_per_token_cpu"] = cpu_read
    return out


# --------------------------------------------------------------------------- caching & sources

def _cache_dir() -> str:
    base = os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache"))
    if sys.platform == "win32":
        base = os.environ.get("LOCALAPPDATA", base)
    d = os.path.join(base, "config-3060", "gguf-meta")
    os.makedirs(d, exist_ok=True)
    return d


def load_model(src: str, cache_key: str | None = None) -> dict:
    key = cache_key or hashlib.sha256(src.encode()).hexdigest()
    path = os.path.join(_cache_dir(), f"{key}.v{CACHE_VERSION}.json")
    if os.path.exists(path):
        with open(path, encoding="utf-8") as fh:
            return json.load(fh)
    g = read_gguf(resolve_source(src), os.environ.get("HF_TOKEN"))
    m = analyze(g)
    if cache_key:
        with open(path, "w", encoding="utf-8") as fh:
            json.dump(m, fh)
    return m


def hw_values(args) -> dict:
    hw = dict(DEFAULT_HW)
    if args.hw:
        hw.update({k: v for k, v in c3lib.load_hw_profile(args.hw).items() if v != ""})
    for flag, key in (("vram_mib", "C3_HW_VRAM_MIB"), ("gpu_bw", "C3_HW_GPU_BW_GBPS"),
                      ("ram_bw", "C3_HW_RAM_BW_GBPS"), ("ram_gib", "C3_HW_RAM_GB"),
                      ("fit_target", "LLAMA_ARG_FIT_TARGET"),
                      ("other_vram", "C3_HW_OTHER_VRAM_MIB")):
        v = getattr(args, flag, None)
        if v is not None:
            hw[key] = str(v)
    return hw


def slug_source(slug_env: dict) -> "tuple[str, str]":
    repo, fn = slug_env["C3_HF_REPO"], slug_env["C3_HF_FILE"]
    rev = slug_env.get("C3_HF_REVISION") or "main"
    local = os.path.join(c3lib.model_dir(), c3lib.repo_dirname(repo), fn)
    key = slug_env.get("C3_SHA256") or None
    if os.path.exists(local):
        return local, key
    return hf_url(repo, fn, rev), key


# --------------------------------------------------------------------------- output

def _gib(n):
    return f"{n / GIB:5.2f} GiB"


def report(title: str, m: dict, p: dict, ctx: int, ctk: str, ctv: str, ubatch: int, hw: dict):
    print(f"\n== {title}")
    moe = f", MoE {m['n_expert']} experts / {m['n_used']} active" if m["n_expert"] else ""
    print(f"   arch={m['arch']}  layers={m['n_layer']}  ~{m['params_b']:.1f}B params{moe}")
    attn = sum(1 for L in m["layers"] if L["owns_kv"])
    swa = sum(1 for L in m["layers"] if L["owns_kv"] and L["swa"])
    print(f"   KV layers: {attn} of {m['n_layer']} ({swa} sliding-window)  "
          f"KV/token (full layers): {p['kv_per_token_full'] / 1024:.1f} KiB at {ctk}/{ctv}")
    tied_note = " | tied head copied to GPU" if (m["tied"] and not p.get("embedding")) else ""
    print(f"   file {_gib(m['file_bytes'])} | input embeddings in RAM {_gib(m['cpu_input'])}{tied_note}")
    print(f"   ctx {ctx:,}  ubatch {ubatch}:  KV {_gib(p['kv'])}  compute≈{_gib(p['compute'])}"
          + (f"  mmproj≈{_gib(p['mmproj_gpu'])}" if p['mmproj_gpu'] else "")
          + (f"  recurrent {_gib(p['recurrent'])}" if p['recurrent'] else ""))
    print(f"   GPU budget {_gib(p['budget'])} (= {hw['C3_HW_VRAM_MIB']} MiB - CUDA "
          f"{hw['C3_HW_CUDA_OVERHEAD_MIB']} - fit margin {hw.get('LLAMA_ARG_FIT_TARGET')}"
          f" - other {hw.get('C3_HW_OTHER_VRAM_MIB', 0)})")
    mode = p["mode"]
    if mode == "cpu-only":
        verdict = "runs on the CPU only (LLAMA_ARG_DEVICE=none): no VRAM used"
    elif mode == "full-gpu":
        verdict = f"fits fully on the GPU: ~{_gib(p['gpu_used'])} used"
    elif mode == "moe-offload":
        verdict = (f"MoE offload: ~{_gib(p['experts_cpu'])} of experts in RAM "
                   f"(≈ --n-cpu-moe {p['n_cpu_moe']}), GPU ~{_gib(p['gpu_used'])}")
    elif mode == "partial-offload":
        verdict = (f"partial offload: {p['layers_cpu']} of {m['n_layer']} layers in RAM, "
                   f"GPU ~{_gib(p['gpu_used'])}")
    else:
        verdict = "DOES NOT FIT: lower ctx, use q4_0 KV, smaller ubatch or a smaller quant"
    print(f"   → {verdict}")
    print(f"   RAM for the model ≈ {_gib(p['ram_model'])} (+ prompt cache {_gib(p['ram_total'] - p['ram_model'])})"
          f"  · system RAM {hw['C3_HW_RAM_GB']} GB")
    if p.get("embedding"):
        print("   embedding model: no token generation; throughput depends on batch size")
    elif mode != "no-fit":
        print(f"   decode estimate ≈ {p['tps_low']:.0f}–{p['tps_high']:.0f} tok/s "
              f"(bandwidth model, GPU {hw['C3_HW_GPU_BW_GBPS']} GB/s, RAM {hw['C3_HW_RAM_BW_GBPS']} GB/s; "
              f"not a measurement)")
        if mode == "moe-offload":
            print("   note: experts in RAM are computed by the CPU. Fewer cores, battery mode or"
                  " IQ*-type experts can make it slower than this band.")


def main(argv=None):
    c3lib.safe_stdio()
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0],
                                 formatter_class=argparse.RawDescriptionHelpFormatter,
                                 epilog=__doc__.split("Examples:")[1] if "Examples:" in __doc__ else None)
    ap.add_argument("source", nargs="?", help="path, URL or hf:owner/repo/file.gguf[@rev]")
    ap.add_argument("--slug", help="estimate a catalog slug, e.g. qwen3.5-4b/q6k")
    ap.add_argument("--all", action="store_true", help="estimate every slug in the catalog")
    ap.add_argument("--hw", help="hardware profile id (see profiles/hardware/)")
    ap.add_argument("--ctx", type=int, help="context size (default: slug value or 32768)")
    ap.add_argument("--ctk", help="K cache type (default: slug value or f16)")
    ap.add_argument("--ctv", help="V cache type (default: slug value or f16)")
    ap.add_argument("--ub", type=int, help="ubatch size (default: slug/profile or 512)")
    ap.add_argument("--np", type=int, default=None, help="parallel slots (default 1)")
    ap.add_argument("--vram-mib", type=int)
    ap.add_argument("--gpu-bw", type=float)
    ap.add_argument("--ram-bw", type=float)
    ap.add_argument("--ram-gib", type=float)
    ap.add_argument("--fit-target", type=int)
    ap.add_argument("--other-vram", type=int, help="MiB already used on the GPU by other apps")
    ap.add_argument("--mmproj-bytes", type=int, default=0)
    ap.add_argument("--mmproj-cpu", action="store_true", help="vision encoder in RAM")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--markdown", action="store_true", help="with --all: print a markdown table")
    args = ap.parse_args(argv)

    hw = hw_values(args)
    jobs = []
    if args.all:
        jobs = [(s, c3lib.parse_env_file(p)) for s, p in c3lib.slug_files()]
    elif args.slug:
        jobs = [(args.slug, c3lib.parse_env_file(c3lib.slug_path(args.slug)))]
    elif args.source:
        jobs = [(args.source, {})]
    else:
        ap.error("give a SOURCE, --slug or --all")

    rows = []
    for title, env in jobs:
        try:
            if env:
                src, key = slug_source(env)
            else:
                src, key = args.source, None
            m = load_model(src, key)
        except (GGUFError, OSError, KeyError) as e:
            print(f"!! {title}: {e}", file=sys.stderr)
            continue
        ctx = args.ctx or int(env.get("LLAMA_ARG_CTX_SIZE") or 32768)
        ctk = args.ctk or env.get("LLAMA_ARG_CACHE_TYPE_K") or "f16"
        ctv = args.ctv or env.get("LLAMA_ARG_CACHE_TYPE_V") or ctk
        ub = args.ub or int(env.get("LLAMA_ARG_UBATCH") or hw.get("LLAMA_ARG_UBATCH") or 512)
        npar = args.np or int(env.get("LLAMA_ARG_N_PARALLEL") or 1)
        mm = args.mmproj_bytes or int(env.get("C3_MMPROJ_BYTES") or 0)
        mm_gpu = not args.mmproj_cpu and env.get("LLAMA_ARG_MMPROJ_OFFLOAD", "1") not in ("0", "false", "off")
        cram = int(env.get("LLAMA_ARG_CACHE_RAM") or hw.get("LLAMA_ARG_CACHE_RAM") or 1024)
        cpu_only = (env.get("LLAMA_ARG_DEVICE", "").lower() == "none"
                    or env.get("LLAMA_ARG_N_GPU_LAYERS") == "0")
        emb = env.get("LLAMA_ARG_EMBEDDINGS", "").lower() in TRUTHY
        p = plan(m, hw, ctx, ctk, ctv, ub, npar, mm, mm_gpu, max(cram, 0), cpu_only, emb)
        rows.append((title, env, m, p, ctx, ctk, ctv, ub))

    if args.json:
        print(json.dumps([{"title": t, "mode": p["mode"], "ctx": c, "kv_bytes": p["kv"],
                           "gpu_used": p.get("gpu_used"), "ram_model": p["ram_model"],
                           "n_cpu_moe": p.get("n_cpu_moe"), "layers_cpu": p["layers_cpu"],
                           "tps_low": round(p["tps_low"], 1), "tps_high": round(p["tps_high"], 1)}
                          for t, _e, _m, p, c, *_ in rows], indent=2))
        return 0
    if args.markdown:
        print("| slug | ctx | KV | placement (estimate) | GPU | model RAM | decode est. |")
        print("|---|---:|---:|---|---:|---:|---:|")
        for t, env, m, p, ctx, ctk, ctv, ub in rows:
            place = {"full-gpu": "all on GPU", "cpu-only": "CPU only",
                     "moe-offload": f"experts {p['experts_cpu'] / GIB:.1f} GiB in RAM",
                     "partial-offload": f"{p['layers_cpu']}/{m['n_layer']} layers in RAM",
                     "no-fit": "does not fit"}[p["mode"]]
            print(f"| `{t}` | {ctx // 1024}K | {p['kv'] / GIB:.2f} GiB | {place} | "
                  f"{p.get('gpu_used', 0) / GIB:.1f} GiB | {p['ram_model'] / GIB:.1f} GiB | "
                  + ("embeddings |" if p.get("embedding") else f"{p['tps_low']:.0f}–{p['tps_high']:.0f} t/s |"))
        return 0
    for t, env, m, p, ctx, ctk, ctv, ub in rows:
        report(t, m, p, ctx, ctk, ctv, ub, hw)
    print("\n(estimates only — run the slug and read the llama-server log or `c3060 bench` for real numbers)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
