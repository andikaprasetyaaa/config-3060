# Models

Every model in config-3060 is a **slug**: `<model>/<variant>`, one file in [`models/`](../models/). A slug names an exact
GGUF file, pinned to a Hugging Face commit and checked by SHA-256, together with the llama-server settings that make it
fit. This page lists them all, explains how to choose, and gives VRAM and speed **estimates** for each RTX 3060 variant.

> **Every slug is 🧪 (untested on a real RTX 3060).** Settings come from the model cards and llama.cpp b12977. Numbers
> come from [`tools/vram_calc.py`](../tools/vram_calc.py), which reads the real GGUF headers; see [VRAM_MATH.md](VRAM_MATH.md).
> A slug moves to ✅ once someone posts a measured row in [BENCHMARKS.md](../BENCHMARKS.md).

## Choosing

```bash
./c3060 list                  # what fits this machine (★ default, ↓ downloaded, ✗ too big)
./c3060 list --pick vision    # by purpose
./c3060 show <slug>           # the full notes and an estimate for your profile
./c3060 calc --all            # every estimate for your profile
```

| Pick | Means | On a 6 GB laptop |
|---|---|---|
| `default` | The profile's default | `qwen3.5-4b/q6k` |
| `daily` | Good all-rounders that stay on the GPU | `qwen3.5-4b/q6k`, `gemma-4-e4b/qat` |
| `quality` | The best answers that still fit | `qwen3.5-9b/iq4xs` (and `qwen3.5-9b/q6k`, `gemma-4-12b/q4km` on 12 GB) |
| `fast` | The most tokens per second | `lfm2.5-8b-a1b/q4km`, `gemma-4-e2b/q4kxl`, `qwen3.5-9b/iq3xxs` |
| `reasoning` | Thinks before answering | `qwen3.5-4b/q6k-think`, `gpt-oss-20b/mxfp4`, `qwen3.6-35b-a3b/*` |
| `bigbrain` | Big MoE models with experts in RAM | `qwen3.6-35b-a3b/ud-iq3xxs`, `lfm2.5-24b-a2b/qad-q2kl`, `gpt-oss-20b/mxfp4` |
| `longctx` | 128K context | `gemma-4-e4b/qat` (and `qwen3.5-9b/q6k` on 12 GB) |
| `vision` | Reads images | `qwen3.5-4b/q5kxl-vision`, `gemma-4-e4b/qat-vision` |
| `battery` | Light enough for battery and Quiet mode | `gemma-4-e2b/q4kxl` |
| `coding` / `fim` | Editor autocomplete | `qwen2.5-coder-1.5b/fim` (port 8012) |
| `embed` | Embeddings for RAG and search | `embeddinggemma-300m/q8` (port 8061, CPU) |

Rules of thumb for 6 GB:

- **All on the GPU beats bigger.** A 4B model fully on the GPU is several times faster than a 12B with half its layers in
  RAM (compare `gemma-4-12b/q4km` on 6 GB below).
- **MoE is the way past 6 GB.** `qwen3.6-35b-a3b` and `lfm2.5-24b-a2b` keep most experts in RAM and still generate at a
  usable speed, because only a few experts run per token.
- **Context is cheap on Qwen3.5 and Gemma 4.** Hybrid and sliding-window attention keep the KV cache small, so 64K–128K
  fits where a classic transformer would manage 16K.

## The catalog

| Slug | What it is | Download | Context | Needs | Status |
|---|---|---:|---:|---|:---:|
| `embeddinggemma-300m/q8` | EmbeddingGemma 300M Q8_0, embeddings on CPU, port 8061 | 0.3 GB | 2K | 6 GB VRAM | 🧪 |
| `gemma-4-12b/q4km` | Gemma 4 12B Q4_K_M, 64K | 7.1 GB | 64K | 12 GB VRAM, VRAM+RAM ≥ 24 GB | 🧪 |
| `gemma-4-e2b/q4kxl` | Gemma 4 E2B UD-Q4_K_XL, 128K, light and fast | 3.2 GB | 128K | 6 GB VRAM | 🧪 |
| `gemma-4-e4b/qat-vision` | Gemma 4 E4B QAT UD-Q4_K_XL + vision, 64K | 5.2 GB | 64K | 6 GB VRAM | 🧪 |
| `gemma-4-e4b/qat` | Gemma 4 E4B QAT UD-Q4_K_XL, 128K | 4.2 GB | 128K | 6 GB VRAM | 🧪 |
| `gpt-oss-20b/mxfp4` | gpt-oss-20b MXFP4 MoE, 32K, reasoning, experts in RAM | 12.1 GB | 32K | 6 GB VRAM, VRAM+RAM ≥ 22 GB | 🧪 |
| `lfm2.5-24b-a2b/q4km` | LFM2.5-24B-A2B Q4_K_M MoE, 32K | 14.5 GB | 32K | 6 GB VRAM, VRAM+RAM ≥ 28 GB | 🧪 |
| `lfm2.5-24b-a2b/qad-q2kl` | LFM2.5-24B-A2B QAD-Q2_K_L MoE, 32K, experts in RAM | 9.5 GB | 32K | 6 GB VRAM, VRAM+RAM ≥ 20 GB | 🧪 |
| `lfm2.5-8b-a1b/q4km` | LFM2.5-8B-A1B Q4_K_M MoE, 64K, very fast | 5.2 GB | 64K | 6 GB VRAM | 🧪 |
| `qwen2.5-coder-1.5b/fim` | Qwen2.5-Coder-1.5B Q8_0, FIM autocomplete for llama.vscode, port 8012 | 1.6 GB | 8K | 6 GB VRAM | 🧪 |
| `qwen3.5-4b/q5kxl-vision` | Qwen3.5-4B UD-Q5_K_XL + vision, 32K | 3.9 GB | 32K | 6 GB VRAM | 🧪 |
| `qwen3.5-4b/q6k-think` | Qwen3.5-4B Q6_K, 64K, thinking on | 3.5 GB | 64K | 6 GB VRAM | 🧪 |
| `qwen3.5-4b/q6k` ⭐ | Qwen3.5-4B Q6_K, 64K, instruct (thinking off) | 3.5 GB | 64K | 6 GB VRAM | 🧪 |
| `qwen3.5-9b/iq3xxs` | Qwen3.5-9B UD-IQ3_XXS, 32K, instruct, all on a 6 GB GPU | 4.0 GB | 32K | 6 GB VRAM | 🧪 |
| `qwen3.5-9b/iq4xs` | Qwen3.5-9B IQ4_XS, 24K, instruct (thinking off) | 5.2 GB | 24K | 6 GB VRAM | 🧪 |
| `qwen3.5-9b/q6k` ⭐ | Qwen3.5-9B Q6_K, 128K, instruct (thinking off) | 7.5 GB | 128K | 12 GB VRAM, VRAM+RAM ≥ 24 GB | 🧪 |
| `qwen3.6-35b-a3b/ud-iq3xxs` | Qwen3.6-35B-A3B UD-IQ3_XXS MoE, 32K, thinking, experts in RAM | 13.2 GB | 32K | 6 GB VRAM, VRAM+RAM ≥ 22 GB | 🧪 |
| `qwen3.6-35b-a3b/ud-q4kxl` | Qwen3.6-35B-A3B UD-Q4_K_XL MoE, 32K, thinking, needs 32 GB RAM | 22.4 GB | 32K | 6 GB VRAM, VRAM+RAM ≥ 36 GB | 🧪 |

Download sizes are the GGUF files (plus the vision projector where there is one). "Needs" is what `list` checks:
VRAM, and VRAM + RAM for models that spill into RAM.

## Estimates per card

`placement` is what `--fit` is expected to do: all on the GPU, *N* layers in RAM (dense models), or *X* GiB of MoE
experts in RAM. `GPU` is the expected VRAM use (out of about 5.2 GiB usable on 6 GB cards, after the CUDA context and
the fit margin). `decode est.` is a bandwidth-model range, **not a measurement**.

### Legion 5 Gen 6 (6 GB, DDR4-3200), also the generic 6 GB laptop

| slug | ctx | KV | placement (estimate) | GPU | model RAM | decode est. |
|---|---:|---:|---|---:|---:|---:|
| `embeddinggemma-300m/q8` | 2K | 0.00 GiB | CPU only | 0.0 GiB | 0.5 GiB | embeddings |
| `gemma-4-12b/q4km` | 64K | 0.78 GiB | 21/48 layers in RAM | 5.1 GiB | 3.5 GiB | 6–9 t/s |
| `gemma-4-e2b/q4kxl` | 128K | 0.40 GiB | all on GPU | 2.5 GiB | 1.8 GiB | 92–137 t/s |
| `gemma-4-e4b/qat-vision` | 64K | 0.55 GiB | all on GPU | 5.0 GiB | 1.8 GiB | 58–85 t/s |
| `gemma-4-e4b/qat` | 128K | 1.08 GiB | all on GPU | 4.2 GiB | 1.8 GiB | 58–85 t/s |
| `gpt-oss-20b/mxfp4` | 32K | 0.41 GiB | experts 6.7 GiB in RAM | 5.0 GiB | 7.3 GiB | 17–26 t/s |
| `lfm2.5-24b-a2b/q4km` | 32K | 0.33 GiB | experts 9.1 GiB in RAM | 5.2 GiB | 9.3 GiB | 25–38 t/s |
| `lfm2.5-24b-a2b/qad-q2kl` | 32K | 0.33 GiB | experts 4.6 GiB in RAM | 5.0 GiB | 4.8 GiB | 37–56 t/s |
| `lfm2.5-8b-a1b/q4km` | 64K | 0.40 GiB | experts 0.4 GiB in RAM | 5.2 GiB | 0.6 GiB | 93–141 t/s |
| `qwen2.5-coder-1.5b/fim` | 8K | 0.12 GiB | all on GPU | 2.4 GiB | 0.2 GiB | 86–128 t/s |
| `qwen3.5-4b/q5kxl-vision` | 32K | 0.53 GiB | all on GPU | 5.2 GiB | 0.5 GiB | 47–69 t/s |
| `qwen3.5-4b/q6k-think` | 64K | 1.06 GiB | all on GPU | 5.0 GiB | 0.5 GiB | 44–64 t/s |
| `qwen3.5-4b/q6k` | 64K | 1.06 GiB | all on GPU | 5.0 GiB | 0.5 GiB | 44–64 t/s |
| `qwen3.5-9b/iq3xxs` | 32K | 0.53 GiB | all on GPU | 4.6 GiB | 0.4 GiB | 43–63 t/s |
| `qwen3.5-9b/iq4xs` | 24K | 0.40 GiB | all on GPU | 5.1 GiB | 0.5 GiB | 34–50 t/s |
| `qwen3.5-9b/q6k` | 128K | 2.12 GiB | 17/32 layers in RAM | 5.1 GiB | 4.7 GiB | 6–9 t/s |
| `qwen3.6-35b-a3b/ud-iq3xxs` | 32K | 0.33 GiB | experts 7.9 GiB in RAM | 5.0 GiB | 8.3 GiB | 35–53 t/s |
| `qwen3.6-35b-a3b/ud-q4kxl` | 32K | 0.33 GiB | experts 16.4 GiB in RAM | 4.9 GiB | 16.9 GiB | 22–33 t/s |

### Legion 5 Gen 7 (6 GB, DDR5-4800)

| slug | ctx | KV | placement (estimate) | GPU | model RAM | decode est. |
|---|---:|---:|---|---:|---:|---:|
| `embeddinggemma-300m/q8` | 2K | 0.00 GiB | CPU only | 0.0 GiB | 0.5 GiB | embeddings |
| `gemma-4-12b/q4km` | 64K | 0.78 GiB | 21/48 layers in RAM | 5.1 GiB | 3.5 GiB | 8–12 t/s |
| `gemma-4-e2b/q4kxl` | 128K | 0.40 GiB | all on GPU | 2.5 GiB | 1.8 GiB | 92–137 t/s |
| `gemma-4-e4b/qat-vision` | 64K | 0.55 GiB | all on GPU | 5.0 GiB | 1.8 GiB | 58–85 t/s |
| `gemma-4-e4b/qat` | 128K | 1.08 GiB | all on GPU | 4.2 GiB | 1.8 GiB | 58–85 t/s |
| `gpt-oss-20b/mxfp4` | 32K | 0.41 GiB | experts 6.7 GiB in RAM | 5.0 GiB | 7.3 GiB | 23–35 t/s |
| `lfm2.5-24b-a2b/q4km` | 32K | 0.33 GiB | experts 9.1 GiB in RAM | 5.2 GiB | 9.3 GiB | 33–51 t/s |
| `lfm2.5-24b-a2b/qad-q2kl` | 32K | 0.33 GiB | experts 4.6 GiB in RAM | 5.0 GiB | 4.8 GiB | 45–69 t/s |
| `lfm2.5-8b-a1b/q4km` | 64K | 0.40 GiB | experts 0.4 GiB in RAM | 5.2 GiB | 0.6 GiB | 101–154 t/s |
| `qwen2.5-coder-1.5b/fim` | 8K | 0.12 GiB | all on GPU | 2.4 GiB | 0.2 GiB | 86–128 t/s |
| `qwen3.5-4b/q5kxl-vision` | 32K | 0.53 GiB | all on GPU | 5.2 GiB | 0.5 GiB | 47–69 t/s |
| `qwen3.5-4b/q6k-think` | 64K | 1.06 GiB | all on GPU | 5.0 GiB | 0.5 GiB | 44–64 t/s |
| `qwen3.5-4b/q6k` | 64K | 1.06 GiB | all on GPU | 5.0 GiB | 0.5 GiB | 44–64 t/s |
| `qwen3.5-9b/iq3xxs` | 32K | 0.53 GiB | all on GPU | 4.6 GiB | 0.4 GiB | 43–63 t/s |
| `qwen3.5-9b/iq4xs` | 24K | 0.40 GiB | all on GPU | 5.1 GiB | 0.5 GiB | 34–50 t/s |
| `qwen3.5-9b/q6k` | 128K | 2.12 GiB | 17/32 layers in RAM | 5.1 GiB | 4.7 GiB | 8–12 t/s |
| `qwen3.6-35b-a3b/ud-iq3xxs` | 32K | 0.33 GiB | experts 7.9 GiB in RAM | 5.0 GiB | 8.3 GiB | 41–63 t/s |
| `qwen3.6-35b-a3b/ud-q4kxl` | 32K | 0.33 GiB | experts 16.4 GiB in RAM | 4.9 GiB | 16.9 GiB | 27–41 t/s |

### Desktop RTX 3060 8 GB (128-bit, 240 GB/s)

| slug | ctx | KV | placement (estimate) | GPU | model RAM | decode est. |
|---|---:|---:|---|---:|---:|---:|
| `embeddinggemma-300m/q8` | 2K | 0.00 GiB | CPU only | 0.0 GiB | 0.5 GiB | embeddings |
| `gemma-4-12b/q4km` | 64K | 0.78 GiB | 12/48 layers in RAM | 6.4 GiB | 2.3 GiB | 8–12 t/s |
| `gemma-4-e2b/q4kxl` | 128K | 0.40 GiB | all on GPU | 2.5 GiB | 1.8 GiB | 69–101 t/s |
| `gemma-4-e4b/qat-vision` | 64K | 0.55 GiB | all on GPU | 5.0 GiB | 1.8 GiB | 42–62 t/s |
| `gemma-4-e4b/qat` | 128K | 1.08 GiB | all on GPU | 4.2 GiB | 1.8 GiB | 42–62 t/s |
| `gpt-oss-20b/mxfp4` | 32K | 0.41 GiB | experts 5.1 GiB in RAM | 6.5 GiB | 5.7 GiB | 19–28 t/s |
| `lfm2.5-24b-a2b/q4km` | 32K | 0.33 GiB | experts 7.7 GiB in RAM | 6.5 GiB | 7.9 GiB | 26–39 t/s |
| `lfm2.5-24b-a2b/qad-q2kl` | 32K | 0.33 GiB | experts 3.1 GiB in RAM | 6.5 GiB | 3.4 GiB | 39–59 t/s |
| `lfm2.5-8b-a1b/q4km` | 64K | 0.40 GiB | all on GPU | 5.6 GiB | 0.2 GiB | 94–140 t/s |
| `qwen2.5-coder-1.5b/fim` | 8K | 0.12 GiB | all on GPU | 2.4 GiB | 0.2 GiB | 64–94 t/s |
| `qwen3.5-4b/q5kxl-vision` | 32K | 0.53 GiB | all on GPU | 5.2 GiB | 0.5 GiB | 34–50 t/s |
| `qwen3.5-4b/q6k-think` | 64K | 1.06 GiB | all on GPU | 5.0 GiB | 0.5 GiB | 32–46 t/s |
| `qwen3.5-4b/q6k` | 64K | 1.06 GiB | all on GPU | 5.0 GiB | 0.5 GiB | 32–46 t/s |
| `qwen3.5-9b/iq3xxs` | 32K | 0.53 GiB | all on GPU | 4.6 GiB | 0.4 GiB | 31–46 t/s |
| `qwen3.5-9b/iq4xs` | 24K | 0.40 GiB | all on GPU | 5.1 GiB | 0.5 GiB | 25–36 t/s |
| `qwen3.5-9b/q6k` | 128K | 2.12 GiB | 12/32 layers in RAM | 6.2 GiB | 3.6 GiB | 7–10 t/s |
| `qwen3.6-35b-a3b/ud-iq3xxs` | 32K | 0.33 GiB | experts 6.4 GiB in RAM | 6.5 GiB | 6.8 GiB | 33–50 t/s |
| `qwen3.6-35b-a3b/ud-q4kxl` | 32K | 0.33 GiB | experts 15.0 GiB in RAM | 6.3 GiB | 15.6 GiB | 20–31 t/s |

### Desktop RTX 3060 12 GB

| slug | ctx | KV | placement (estimate) | GPU | model RAM | decode est. |
|---|---:|---:|---|---:|---:|---:|
| `embeddinggemma-300m/q8` | 2K | 0.00 GiB | CPU only | 0.0 GiB | 0.5 GiB | embeddings |
| `gemma-4-12b/q4km` | 64K | 0.78 GiB | all on GPU | 8.1 GiB | 0.5 GiB | 24–35 t/s |
| `gemma-4-e2b/q4kxl` | 128K | 0.40 GiB | all on GPU | 2.5 GiB | 1.8 GiB | 98–146 t/s |
| `gemma-4-e4b/qat-vision` | 64K | 0.55 GiB | all on GPU | 5.0 GiB | 1.8 GiB | 62–91 t/s |
| `gemma-4-e4b/qat` | 128K | 1.08 GiB | all on GPU | 4.2 GiB | 1.8 GiB | 62–91 t/s |
| `gpt-oss-20b/mxfp4` | 32K | 0.41 GiB | experts 1.2 GiB in RAM | 10.5 GiB | 1.8 GiB | 43–64 t/s |
| `lfm2.5-24b-a2b/q4km` | 32K | 0.33 GiB | experts 3.7 GiB in RAM | 10.5 GiB | 3.9 GiB | 44–67 t/s |
| `lfm2.5-24b-a2b/qad-q2kl` | 32K | 0.33 GiB | all on GPU | 9.6 GiB | 0.3 GiB | 93–138 t/s |
| `lfm2.5-8b-a1b/q4km` | 64K | 0.40 GiB | all on GPU | 5.6 GiB | 0.2 GiB | 132–199 t/s |
| `qwen2.5-coder-1.5b/fim` | 8K | 0.12 GiB | all on GPU | 2.4 GiB | 0.2 GiB | 91–136 t/s |
| `qwen3.5-4b/q5kxl-vision` | 32K | 0.53 GiB | all on GPU | 5.2 GiB | 0.5 GiB | 50–74 t/s |
| `qwen3.5-4b/q6k-think` | 64K | 1.06 GiB | all on GPU | 5.0 GiB | 0.5 GiB | 47–68 t/s |
| `qwen3.5-4b/q6k` | 64K | 1.06 GiB | all on GPU | 5.0 GiB | 0.5 GiB | 47–68 t/s |
| `qwen3.5-9b/iq3xxs` | 32K | 0.53 GiB | all on GPU | 4.6 GiB | 0.4 GiB | 46–67 t/s |
| `qwen3.5-9b/iq4xs` | 24K | 0.40 GiB | all on GPU | 5.1 GiB | 0.5 GiB | 37–53 t/s |
| `qwen3.5-9b/q6k` | 128K | 2.12 GiB | all on GPU | 9.0 GiB | 0.8 GiB | 26–38 t/s |
| `qwen3.6-35b-a3b/ud-iq3xxs` | 32K | 0.33 GiB | experts 2.6 GiB in RAM | 10.3 GiB | 2.9 GiB | 56–84 t/s |
| `qwen3.6-35b-a3b/ud-q4kxl` | 32K | 0.33 GiB | experts 11.0 GiB in RAM | 10.3 GiB | 11.5 GiB | 28–42 t/s |

The 3060 Ti uses the 8 GB placements with about 1.9× the 8 GB card's decode estimate (448 vs 240 GB/s) for models
that sit on the GPU: `./c3060 calc --all` on that profile prints its own table.

## Notes per model

| Model | Licence | Notes |
|---|---|---|
| **Qwen3.5-4B / 9B** (Qwen) | Apache-2.0 | Hybrid Gated-DeltaNet attention: 3 of 4 layers keep no KV cache, so long context is cheap. Thinking is **off** in the instruct slugs. Turn it on per request with `{"chat_template_kwargs": {"enable_thinking": true}}`, or use `qwen3.5-4b/q6k-think` |
| **Qwen3.6-35B-A3B** (Qwen) | Apache-2.0 | MoE, ~3B active parameters. Thinks by default (`LLAMA_ARG_REASONING=on`). For direct answers send `enable_thinking: false` |
| **Gemma 4 E2B / E4B / 12B** (Google) | Gemma terms | E2B/E4B keep their per-layer embeddings in RAM (~1.8 GiB), so the GPU only holds the core. The E4B QAT checkpoint was trained for 4-bit. Thinking is off by default |
| **gpt-oss-20b** (OpenAI) | Apache-2.0 | MoE in native MXFP4. Always reasons first, and returns it in `reasoning_content`. `LLAMA_ARG_REASONING_EFFORT=low\|medium\|high` |
| **LFM2.5-8B-A1B / 24B-A2B** (Liquid AI) | LFM Open License v1.0 | MoE with convolution layers; very fast per token. The QAD-Q2_K_L file is distilled to hold up at ~2-bit experts. Read the licence before commercial use |
| **Qwen2.5-Coder-1.5B** (Qwen) | Apache-2.0 | A **base** model for fill-in-the-middle via `/infill`. Do not chat with it |
| **EmbeddingGemma-300M** (Google) | Gemma terms | `/v1/embeddings` on port 8061, on the CPU on purpose. Use its task prefixes (see the slug file) |

Licences belong to the model authors. config-3060 only downloads the files from Hugging Face. Read each model card
before using a model in a product.

## Thinking, sampling and other per-request switches

The slugs set the model authors' recommended sampling (temperature, top-p, top-k, min-p, penalties) as server defaults.
Clients can still override any of it per request. Useful request fields with llama-server:

| Field | Effect |
|---|---|
| `"chat_template_kwargs": {"enable_thinking": true}` | Thinking on or off for Qwen3.5/3.6 and Gemma 4 |
| `"reasoning_format": "none"` | Keep the thinking inside `content` instead of `reasoning_content` |
| `"max_tokens": 8192` | Leave room for thinking models to finish |
| `"cache_prompt": true` | Reuse the KV cache for a shared prefix (the default) |

Server-wide versions of these are `LLAMA_ARG_*` settings, for example `LLAMA_ARG_REASONING`, `LLAMA_ARG_THINK_BUDGET`
and `LLAMA_ARG_REASONING_EFFORT`. Set them for one run with `--set`, or permanently with `c3060 settings set`.

## Images (vision slugs)

`qwen3.5-4b/q5kxl-vision` and `gemma-4-e4b/qat-vision` load a multimodal projector next to the model. Send images as
OpenAI-style content parts:

```json
{"model": "qwen3.5-4b/q5kxl-vision",
 "messages": [{"role": "user", "content": [
   {"type": "text", "text": "What does this screenshot show?"},
   {"type": "image_url", "image_url": {"url": "data:image/png;base64,iVBORw0KGgo..."}}]}]}
```

Open WebUI and llama-server's own chat page do this when you attach an image. Short of VRAM? `--set LLAMA_ARG_MMPROJ_OFFLOAD=0`
keeps the projector in RAM and encodes images on the CPU.

## Adding or changing a model

Copy a slug file, change the repo, file and settings, then run `python3 tools/catalog.py pin <slug>` to fill in the
revision, size and SHA-256. `python3 tools/catalog.py lint` checks it, and `./c3060 calc <slug>` estimates it. The full
format is in [SLUGS.md](SLUGS.md). Pull requests with a `bench` row are the most welcome kind.

Newer models (for example later Qwen generations) join the catalog once llama.cpp supports them, a quant fits the 6 GB
budget, and someone has checked the result. Open an issue with a link to the GGUF to suggest one.

## Regenerating the tables on this page

```bash
python3 tools/catalog.py table --markdown
python3 tools/vram_calc.py --all --hw legion5-gen6-rtx3060 --markdown   # and the other profiles
```
