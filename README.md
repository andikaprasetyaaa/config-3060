<p align="center">
  <img src="docs/assets/banner.svg" alt="config-3060: local LLMs on RTX 3060 GPUs, tuned for the Lenovo Legion 5" width="100%">
</p>

<p align="center">
  <b>English</b> ·
  <a href="README.id.md">Bahasa Indonesia</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="README.es.md">Español</a>
</p>

<p align="center">
  <a href="https://github.com/andikaprasetyaaa/config-3060/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/andikaprasetyaaa/config-3060/actions/workflows/ci.yml/badge.svg"></a>
  <img alt="llama.cpp b12977" src="https://img.shields.io/badge/llama.cpp-b12977-34d399">
  <img alt="Windows, Linux, WSL2" src="https://img.shields.io/badge/runs%20on-Windows%20%7C%20Linux%20%7C%20WSL2-0ea5e9">
  <img alt="GPU: RTX 3060 6/8/12 GB" src="https://img.shields.io/badge/GPU-RTX%203060%206%20%7C%208%20%7C%2012%20GB-76b900">
  <a href="LICENSE"><img alt="License: Apache-2.0" src="https://img.shields.io/badge/license-Apache--2.0-blue"></a>
</p>

# config-3060

**Run capable LLMs on an RTX 3060, starting with the 6 GB laptop GPU in the Lenovo Legion 5.**
config-3060 is a set of tested-by-math recipes plus a one-command launcher. It detects your machine,
including every Legion 5 generation. It picks model settings that fit your VRAM and RAM, downloads
SHA-256-verified GGUF weights, and serves them through **llama.cpp** as an **OpenAI-compatible API**.
It runs natively on **Windows** (PowerShell, no WSL or Docker needed) and on **Linux**, or in Docker.

> **Inspired by [club-3090](https://github.com/noonghunna/club-3090)** and its idea of curated *slugs*,
> one command to launch, and honest numbers. config-3060 is an independent project with its own code, sized for
> a card with a quarter of a 3090's memory, the 6 GB laptop GPU most of all. It is not affiliated with or
> endorsed by club-3090 or its authors.

> [!IMPORTANT]
> **Honest status (v0.1.0).** All 18 slugs are marked 🧪: their settings come from the model cards,
> llama.cpp b12977 and the VRAM calculator in this repo. **None of them has been measured on a real RTX 3060 yet.**
> Every speed and VRAM figure below is an *estimate* from [`tools/vram_calc.py`](tools/vram_calc.py),
> not a benchmark. Run `c3060 bench` and add your row to [`BENCHMARKS.md`](BENCHMARKS.md). The first
> measured results will replace these estimates.

## Why a 3060 needs its own recipes

- **6 GB is tight.** At 6 GB a wasted 300 MiB decides between "all on the GPU" and "a third slower".
  The profiles keep a 512 MiB margin instead of llama.cpp's stock 1 GiB. They use a q8_0 KV cache,
  keep embedding models on the CPU, and lower `ubatch` where the logits buffer is the difference.
- **Laptops behave differently.** Hybrid versus dGPU mode, Lenovo's power modes (Fn+Q), battery
  limits and Dynamic Boost all change what you get. `c3060 detect` and `c3060 tune` check them for you.
- **16 GB of RAM is the real limit for big models.** Mixture-of-experts models keep part of their
  experts in RAM. The catalog only offers what still leaves room for the OS.
- **RAM speed matters.** A Legion 5 Gen 7 has DDR5-4800 and a Gen 6 has DDR4-3200, so the same MoE model
  runs about a third faster on Gen 7. The profiles know this, and so do the estimates.

## Pick your path

| You have / want | Start here |
|---|---|
| **Lenovo Legion 5 / 5 Pro** with an RTX 3060 (2021 Gen 6, 2022 Gen 7) | [`docs/LEGION5.md`](docs/LEGION5.md): detection, Hybrid mode, power modes, RAM upgrades |
| **Windows**, native (no WSL, no Docker) | [`docs/WINDOWS.md`](docs/WINDOWS.md) |
| **Linux** (Ubuntu, Fedora, Arch, …) | [`docs/LINUX.md`](docs/LINUX.md) |
| **WSL2** on Windows | [`docs/WSL2.md`](docs/WSL2.md) |
| A **desktop** RTX 3060 8 GB / 12 GB or **3060 Ti** | [`docs/HARDWARE.md`](docs/HARDWARE.md) |
| **New here** | [`docs/GETTING_STARTED.md`](docs/GETTING_STARTED.md): from zero to the first answer |
| **Which model?** | [`docs/MODELS.md`](docs/MODELS.md): the catalog with VRAM and speed estimates for every card |
| Use it from **Open WebUI, VS Code, scripts** | [`docs/INTEGRATIONS.md`](docs/INTEGRATIONS.md) |
| **More speed or more context** | [`docs/TUNING.md`](docs/TUNING.md) and [`docs/VRAM_MATH.md`](docs/VRAM_MATH.md) |
| **Something is broken** | [`docs/TROUBLESHOOTING.md`](docs/TROUBLESHOOTING.md) and the [`FAQ`](docs/FAQ.md) |

Unfamiliar words such as KV cache, MoE, GGUF or ubatch are explained in the [`GLOSSARY`](docs/GLOSSARY.md).
The full documentation index is [`docs/README.md`](docs/README.md).

## Quick start

You need an NVIDIA driver, a ~0.8 GB download for llama.cpp (or Docker instead), and room for the model you
pick (3.5 GB for the default). Python 3 is optional: `verify`, `bench` and `calc` use it.

**Linux or WSL2**

```bash
git clone https://github.com/andikaprasetyaaa/config-3060.git && cd config-3060
./c3060 setup      # checks the driver, detects the machine, offers llama.cpp and the default model
./c3060 launch     # starts the best default for this machine on http://127.0.0.1:8060
./c3060 verify     # chat, streaming and a tool call against the running server
```

**Windows** (PowerShell or Command Prompt)

```powershell
git clone https://github.com/andikaprasetyaaa/config-3060.git
cd config-3060
.\c3060.cmd setup
.\c3060.cmd launch
.\c3060.cmd verify
```

No git? Download the [ZIP](https://github.com/andikaprasetyaaa/config-3060/archive/refs/heads/main.zip),
extract it, and run the same commands in that folder. `c3060.cmd` gets around PowerShell's
execution policy, so no settings change is needed.

Then talk to it. Open **http://127.0.0.1:8060** for llama-server's built-in chat page, or call the API:

```bash
curl http://127.0.0.1:8060/v1/chat/completions -H "Content-Type: application/json" \
  -d '{"model":"qwen3.5-4b/q6k","messages":[{"role":"user","content":"Hello from my Legion!"}]}'
```

Any OpenAI client works with `base_url = http://127.0.0.1:8060/v1`. For a full chat app, run
`./c3060 webui` (Open WebUI in Docker) or see [`docs/INTEGRATIONS.md`](docs/INTEGRATIONS.md).

## What runs on a Legion 5 (6 GB VRAM + 16 GB RAM)

Quick picks for the 6 GB laptop GPU. `./c3060 list` shows what fits *your* machine, and `./c3060 list --pick fast`
(or `vision`, `reasoning`, `bigbrain`, `battery`, …) filters by purpose.

| You want | Slug | Context | Where it runs (estimate) | Decode (estimate) |
|---|---|---:|---|---:|
| Everyday chat, writing, tools **(default)** | `qwen3.5-4b/q6k` | 64K | all on the GPU | 44–64 tok/s |
| The smartest model that stays on the GPU | `qwen3.5-9b/iq4xs` | 24K | all on the GPU (tight) | 34–50 tok/s |
| Long documents | `gemma-4-e4b/qat` | 128K | all on the GPU | 58–85 tok/s |
| Images (screenshots, photos, OCR) | `qwen3.5-4b/q5kxl-vision` | 32K | all on the GPU | 47–69 tok/s |
| Speed | `lfm2.5-8b-a1b/q4km` | 64K | 0.4 GiB of experts in RAM | 93–154 tok/s |
| Step-by-step reasoning | `qwen3.5-4b/q6k-think` · `gpt-oss-20b/mxfp4` | 64K · 32K | GPU · 6.7 GiB experts in RAM | 44–64 · 17–35 tok/s |
| The biggest brain 16 GB of RAM allows | `qwen3.6-35b-a3b/ud-iq3xxs` | 32K | 7.9 GiB experts in RAM | 35–63 tok/s |
| Running on battery or in Quiet mode | `gemma-4-e2b/q4kxl` | 128K | 2.5 GiB on the GPU | 92–137 tok/s |
| Code autocomplete in VS Code (port 8012) | `qwen2.5-coder-1.5b/fim` | 8K | 2.4 GiB on the GPU | 86–128 tok/s |
| Embeddings for RAG (port 8061) | `embeddinggemma-300m/q8` | 2K | CPU only | n/a |

Where a range spans Gen 6 and Gen 7, the higher end is Gen 7, whose RAM is faster.
Desktop RTX 3060 12 GB owners get `qwen3.5-9b/q6k` at 128K, all on the GPU, as their default.
[`docs/MODELS.md`](docs/MODELS.md) has every slug on every card.

## How it works

```mermaid
flowchart LR
  A[profiles/base.env] --> B[hardware profile<br/>picked by c3060 detect]
  B --> C[hardware.env<br/>measured facts]
  C --> D[slug<br/>models/model/variant.env]
  D --> E[settings.env<br/>c3060 settings set]
  E --> F[your shell<br/>one-off overrides]
  F --> G((llama-server<br/>LLAMA_ARG_* env))
```

- A **slug** such as `qwen3.5-4b/q6k` is one file: `models/qwen3.5-4b/q6k.env`. It names the GGUF file
  (pinned to a Hugging Face commit, with its size and SHA-256), and it holds llama-server settings as
  `LLAMA_ARG_*` variables that llama-server reads directly.
- Settings are **layered**: the global defaults, then your hardware profile, then what `detect`
  measured, then the slug, then your saved settings, then the shell. Later layers win.
  `./c3060 config <slug>` shows every value and where it came from.
- Whatever a slug leaves open, such as GPU layers or which MoE experts stay in RAM, is placed by
  llama.cpp's **`--fit`** in the VRAM that is actually free when the model starts.
- Two engines run the same settings. The **native** engine is the official llama.cpp b12977 CUDA
  build, installed by `c3060 install`. The **Docker** engine is the official
  `ghcr.io/ggml-org/llama.cpp:server-cuda12-v1.1.1` image. When both are available the native build is used,
  and `--docker` picks the image.

Details: [`docs/SLUGS.md`](docs/SLUGS.md) (slug format, adding a model) · [`docs/VRAM_MATH.md`](docs/VRAM_MATH.md) (the estimates).

## Commands

| Command | What it does |
|---|---|
| `setup` | Checks the driver, detects the machine, then offers to install llama.cpp and download the default model |
| `detect` | Finds the GPU, Legion generation, RAM and power state, then picks a hardware profile |
| `list [--all] [--pick P]` | The catalog, filtered to what fits this GPU and RAM |
| `show <slug>` | What a slug is, its files and settings, and a VRAM and speed estimate |
| `download <slug>…` | Fetches from Hugging Face. Resumable and SHA-256-checked |
| `launch [slug]` | Starts a model. Accepts `--ctx`, `--port`, `--set KEY=VALUE`, `--native/--docker`, `--dry-run` |
| `verify [--long]` | Tests the running server: chat, streaming and tool calls, plus vision, FIM or embeddings |
| `status` / `logs [-f]` | Shows servers, readiness, context size, and GPU memory, temperature and power |
| `bench` | Measures prefill and generation speed and prints a row for `BENCHMARKS.md` |
| `router` | One endpoint for every downloaded model, swapped on demand (one model in VRAM at a time) |
| `webui [up\|down]` | Open WebUI on http://127.0.0.1:3000 (Docker) |
| `tune [--apply]` | Laptop checks: charger, power mode, Hybrid mode, Dynamic Boost, swap, WSL memory |
| `calc [slug\|--all]` | Estimates VRAM, RAM and speed before you download |
| `settings` / `config` | Saved overrides, and the merged view showing where each value comes from |
| `install [--cuda 12\|13]` | Installs the official llama.cpp CUDA build (no Docker needed) |
| `models` / `rm <slug>` | Shows what is on disk, or deletes a slug's files |
| `stop [--all]` / `report` | Stops servers, or writes a diagnostics file for bug reports (secrets removed) |

Linux uses `./c3060 <command>`. Windows uses `.\c3060.cmd <command>` or `.\c3060.ps1 <command>`. Every command has `--help`.

## Where things live

| | Linux / WSL2 | Windows |
|---|---|---|
| Your settings (`settings.env`, `hardware.env`) | `~/.config/config-3060/` | `%APPDATA%\config-3060\` |
| Models and the llama.cpp build | `~/.local/share/config-3060/` | `%LOCALAPPDATA%\config-3060\` |
| Logs and server state | `.run/` in this folder | `.run\` in this folder |

Move the models elsewhere with `c3060 settings set C3_MODEL_DIR=/path/to/big/disk`.
Nothing is installed system-wide, so deleting those folders removes config-3060 completely.

## Contributing

The most valuable contribution right now is a **measurement**. Run `./c3060 bench` on your machine
and open a pull request with the row it prints. Use the 6 GB Legion profiles, the 8 GB and 12 GB desktops,
or the 3060 Ti. New slugs, fixes for other laptop brands and translations are welcome too. See
[`CONTRIBUTING.md`](CONTRIBUTING.md).

## Credits

- **Inspired by [club-3090](https://github.com/noonghunna/club-3090)** by noonghunna: slugs, one-command
  launches, and measured numbers over guesses. config-3060 is a separate project with its own code and is not
  affiliated with club-3090.
- [llama.cpp](https://github.com/ggml-org/llama.cpp) (ggml-org), which does all the actual work.
  Its `--fit`, router mode and `LLAMA_ARG_*` variables are what make a small-VRAM launcher simple.
- The weights come from their authors and quantizers: Qwen, Google (Gemma), OpenAI (gpt-oss),
  Liquid AI (LFM), [Unsloth](https://huggingface.co/unsloth) and [ggml-org](https://huggingface.co/ggml-org).
  Each model keeps its own licence, listed in [`docs/MODELS.md`](docs/MODELS.md).
- [Open WebUI](https://github.com/open-webui/open-webui) for the optional chat interface.

## License

The code and docs in this repo are under the [Apache License 2.0](LICENSE). Model weights are not part of
this repo. They are downloaded from Hugging Face under their own licences.

*Not affiliated with NVIDIA, Lenovo, or any model vendor. RTX, GeForce, Legion and the other names are
trademarks of their owners and are used here only to say which hardware this is for.*
