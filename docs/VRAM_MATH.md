# VRAM math: how the estimates are made

`c3060 calc`, `c3060 show` and the tables in [MODELS.md](MODELS.md) come from [`tools/vram_calc.py`](../tools/vram_calc.py).
It reads the **real GGUF header** of each model: tensor names, shapes and types, the attention layout and the vocabulary.
Only the header is downloaded, with HTTP range requests, and it is cached in `~/.cache/config-3060/`. It then
models what llama.cpp will allocate. This page explains the model and where it can be wrong.

The authority is always llama.cpp itself. After `c3060 launch`, the launcher prints the real buffer sizes from the log.

## The budget

```
usable VRAM = card VRAM − CUDA context − fit margin − other programs
6 GB laptop:   6144     −    320       −    512     −      0         = 5312 MiB ≈ 5.19 GiB
12 GB desktop: 12288    −    320       −    768     −    400         = 10800 MiB ≈ 10.5 GiB
```

- **CUDA context** (~320 MiB): the driver's own allocation once a process uses CUDA (kernels, cuBLAS workspace).
- **Fit margin** (`LLAMA_ARG_FIT_TARGET`): what llama.cpp's `--fit` keeps free. The stock value is 1024 MiB. Laptop
  profiles use 512 MiB, because in Hybrid mode nothing else draws on the GPU; desktops use 768.
- **Other programs** (`C3_HW_OTHER_VRAM_MIB`): a desktop and monitor on the card. `c3060 detect` reports what is
  actually in use right now.

## What has to fit

| Part | How it is computed |
|---|---|
| **Weights on the GPU** | The sum of the tensor sizes per layer, read from the GGUF. Input embeddings (`token_embd`, Gemma's per-layer embeddings) stay in RAM, because llama.cpp only looks them up and never multiplies them. A *tied* output head is therefore copied to the GPU |
| **KV cache** | For each layer that owns a KV cache: `cells × kv_heads × (key_dim × bytes_K + value_dim × bytes_V)` |
| **Recurrent state** | Fixed per sequence for DeltaNet, Mamba and conv layers (Qwen3.5, LFM2): small, and independent of context |
| **Compute buffer** | `ubatch × vocab × 4` (the logits) + `ubatch × 4 × (10 × n_embd + 3 × ffn_width)` + 64 MiB |
| **Vision projector** | 1.25 × the mmproj file + 150 MiB, when it runs on the GPU |

KV cells per layer:

- **full-attention layers:** the context size;
- **sliding-window layers** (most Gemma 4 layers): `min(ctx, window + ubatch)` rounded up to 256, the same for any context;
- **layers without KV** (DeltaNet, conv, or Gemma 4 layers that share another layer's cache): none.

Bytes per KV element: f16 = 2, **q8_0 = 1.0625** (34 bytes per 32 values), q4_0 = 0.5625. The slugs use q8_0 for both K
and V. That halves the cache with a negligible quality cost, and it needs flash attention, which every profile enables.

This is why context is cheap for the hybrid models in this catalog. Qwen3.5-4B has KV in only 8 of its 32 layers:

```
qwen3.5-4b/q6k on a 6 GB Legion, 64K context (from `c3060 calc qwen3.5-4b/q6k`)
  file 3.28 GiB · input embeddings in RAM 0.49 GiB · tied head copied to GPU
  KV: 8 of 32 layers × 17.0 KiB per token at q8_0 × 65,536 tokens = 1.06 GiB
  compute ≈ 0.64 GiB · recurrent state 0.05 GiB
  total on the GPU ≈ 5.02 GiB of the 5.19 GiB budget → fits fully
```

A classic transformer of the same size would need several times that KV cache for the same context.

## When it does not fit: placement

The estimator mirrors what `--fit` does when a slug leaves GPU layers unset:

1. **Everything fits:** all on the GPU.
2. **MoE model:** keep attention, shared layers, the KV cache and the compute buffer on the GPU. Then fill the remaining room
   with experts, and leave the rest of the experts in RAM. llama.cpp moves the experts of the **first** layers to RAM
   (`--n-cpu-moe N`), so the estimate reports both the GiB and the equivalent N.
3. **Dense model:** move whole layers to RAM, starting from the first layer. The last layers stay on the GPU, together
   with their KV cache.
4. If even the non-expert part does not fit: **no fit**. The slug is then not offered for that card.

RAM use = input embeddings + experts or layers in RAM + their KV + the prompt cache (`LLAMA_ARG_CACHE_RAM`). `c3060 list`
hides slugs whose `C3_MIN_VRAM_MIB` or `C3_MIN_MEM_GB` do not fit your machine. `--all` shows them anyway.

## Speed: a bandwidth model

Generation reads every weight it uses once per token. On these cards that, and not compute, is the limit:

```
seconds per token = overhead + hops × hop_cost
                  + bytes read on the GPU / (GPU bandwidth × efficiency)
                  + bytes read in RAM / (RAM bandwidth × efficiency)
```

- **Bytes on the GPU:** the output head + dense weights + the *active* share of the experts on the GPU + the KV cache of a
  4K-token chat.
- **Bytes in RAM:** dense layers in RAM are read in full, MoE experts in RAM only by the active share (for example 4 of 64).
- **Hops:** every layer whose experts are in RAM costs a small GPU→CPU→GPU round trip per token.
- The **range** uses two sets of factors. The high end assumes 72% of GPU bandwidth, 60% of RAM bandwidth and 0.8 ms of
  overhead. The low end assumes 50%, 40% and 1.5 ms. Measured llama.cpp results on similar GPUs usually fall inside that
  band.

Prompt processing is compute-bound and is not estimated. Measure it with `c3060 bench`.

## Where the estimate can be wrong

- **The compute buffer is approximated.** llama.cpp sizes it from the worst-case graph, which depends on the
  architecture, flash attention and the build. Expect ±0.2 GiB.
- **The desktop and other programs** take VRAM the estimate cannot see. Run `c3060 status` before launching.
- **The CPU side of MoE models** depends on cores, thread placement and the quant type. IQ-type experts are slower to
  decode on a CPU than Q4_K. Fewer cores, battery power or a busy CPU push the result below the band.
- **Thermal and power limits** on laptops lower clocks, which shows up in prefill much more than in decode.
- **Windows Sysmem Fallback** can hide an overflow by spilling into RAM. See [WINDOWS.md](WINDOWS.md#sysmem-fallback).
- **New llama.cpp versions** change buffer sizes. The estimates target b12977.

## Checking against reality

`c3060 launch` prints a line built from llama.cpp's log:

```
GPU layers 33/33 · VRAM: weights X GiB + KV Y GiB + compute Z GiB · context N
```

The full log (`c3060 logs`) also shows how `--fit` decided. Look for lines mentioning the projected device memory and
`offloaded N/M layers to GPU`. If the real numbers differ from the estimate by more than a little, please open an issue
with `c3060 report` attached. That is how the model gets better.

## Using the calculator directly

```bash
python3 tools/vram_calc.py --slug qwen3.5-9b/iq4xs --hw legion5-gen6-rtx3060
python3 tools/vram_calc.py hf:unsloth/Qwen3.5-9B-GGUF/Qwen3.5-9B-Q4_K_M.gguf --ctx 32768 --ctk q8_0 --ctv q8_0
python3 tools/vram_calc.py --all --hw rtx3060-12gb --markdown
python3 tools/vram_calc.py --slug gemma-4-12b/q4km --vram-mib 8192 --gpu-bw 272 --ram-bw 76.8
```

Sources can be a slug, a local `.gguf` path, a URL, or `hf:owner/repo/file.gguf[@revision]`. `--json` prints the raw plan.
