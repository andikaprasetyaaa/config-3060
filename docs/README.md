# config-3060 documentation

Every page is in English. The top-level README is also available in
[Bahasa Indonesia](../README.id.md), [简体中文](../README.zh-CN.md) and [Español](../README.es.md).

## Start here

| Page | What it covers |
|---|---|
| [GETTING_STARTED.md](GETTING_STARTED.md) | From a fresh machine to the first answer, on Windows or Linux, with what each step does |
| [LEGION5.md](LEGION5.md) | **The Legion 5 guide**: which generation you have, Hybrid mode, Fn+Q power modes, Dynamic Boost, thermals, RAM upgrades, battery care |
| [MODELS.md](MODELS.md) | The catalog: every slug, what it is good at, its licence, and VRAM and speed estimates for each RTX 3060 variant |

## Your platform

| Page | What it covers |
|---|---|
| [WINDOWS.md](WINDOWS.md) | Native Windows: PowerShell, `c3060.cmd`, the llama.cpp CUDA build, Sysmem Fallback, Defender, firewall, autostart |
| [LINUX.md](LINUX.md) | Drivers on Ubuntu, Fedora and Arch, the native build or Docker with the NVIDIA Container Toolkit, systemd autostart |
| [WSL2.md](WSL2.md) | Windows Subsystem for Linux: GPU access, `.wslconfig` memory, where to keep models, reaching the server from Windows |
| [HARDWARE.md](HARDWARE.md) | The whole RTX 3060 family (laptop 6 GB, desktop 8 GB and 12 GB, 3060 Ti), the hardware profiles, and what decides speed |

## Using it

| Page | What it covers |
|---|---|
| [INTEGRATIONS.md](INTEGRATIONS.md) | Open WebUI, the built-in chat page, OpenAI SDKs, VS Code autocomplete (llama.vscode), embeddings and RAG, the model router, LAN access |
| [TUNING.md](TUNING.md) | More context, more speed, less VRAM: KV cache types, ubatch, `--fit`, MoE experts in RAM, threads, swap and zram, power |
| [TROUBLESHOOTING.md](TROUBLESHOOTING.md) | Symptom → cause → fix: out of memory, slow generation, the server not starting, downloads, Windows and WSL quirks |
| [FAQ.md](FAQ.md) | Short answers to common questions |

## How it works

| Page | What it covers |
|---|---|
| [SLUGS.md](SLUGS.md) | The slug format, every `C3_*` key, how settings are layered, and how to add your own model |
| [VRAM_MATH.md](VRAM_MATH.md) | How `c3060 calc` estimates weights, KV cache, compute buffers and speed, and where the estimate can be wrong |
| [GLOSSARY.md](GLOSSARY.md) | VRAM, KV cache, context, GGUF, quantization, MoE, prefill and decode, `--fit` and other terms |

## Project

| Page | What it covers |
|---|---|
| [../BENCHMARKS.md](../BENCHMARKS.md) | Measured results only, and how to add yours |
| [../CONTRIBUTING.md](../CONTRIBUTING.md) | How to contribute measurements, slugs, fixes and translations |
| [../CHANGELOG.md](../CHANGELOG.md) | What changed in each version |
