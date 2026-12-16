# Changelog

All notable changes to config-3060 are listed here. Versions follow [Semantic Versioning](https://semver.org/).
Each release names the llama.cpp build its catalog was written for.

## [0.1.0] - 2026-12-16

The first release. Built for llama.cpp **b12977** (release v1.1.1). Nothing has been measured on a real RTX 3060 yet:
every slug is 🧪, and every speed in the docs is an estimate.

### Added

- `c3060` (Linux, WSL2) and `c3060.cmd` / `c3060.ps1` (Windows) with the same commands: `setup`, `detect`, `list`,
  `show`, `download`, `models`, `rm`, `install`, `launch`, `stop`, `status`, `logs`, `router`, `verify`, `bench`, `calc`,
  `settings`, `config`, `tune`, `report`, `webui`.
- Hardware detection for the RTX 3060 family: the 6 GB laptop GPU, the 8 GB and 12 GB desktop cards, and the 3060 Ti.
- Lenovo Legion 5 detection for generations 6 to 9, including the China-market Legion R/Y names. Gen 6 and Gen 7, the
  generations sold with an RTX 3060, get their own profiles (`legion5-gen6-rtx3060`, `legion5-gen7-rtx3060`); other
  laptops use the generic laptop profile.
- 18 pinned slugs across 11 models: Qwen3.5 4B and 9B, Qwen3.6 35B-A3B, Gemma 4 E2B, E4B and 12B, gpt-oss-20b,
  LFM2.5 8B-A1B and 24B-A2B, Qwen2.5-Coder 1.5B (editor autocomplete) and EmbeddingGemma 300M. Each one has a fixed
  Hugging Face commit, file size and SHA-256.
- Layered settings: base, hardware profile, measured `hardware.env`, slug, `settings.env`, shell, command line.
  `c3060 config` shows where every value comes from.
- Two engines: native llama.cpp release builds (CUDA 12 by default: 12.4 on Windows, 12.8 on Linux; CUDA 13 with
  `install --cuda 13`) and Docker (`ghcr.io/ggml-org/llama.cpp:server-cuda12-v1.1.1`).
- `tools/vram_calc.py`: VRAM, RAM and speed estimates from the real GGUF header, read over HTTP range requests, before
  anything is downloaded.
- Resumable downloads with SHA-256 checks and a disk-space check.
- `verify` (health, models, chat, streaming, tool call, optional long-context recall) and `bench` (median of three runs,
  GPU power and temperature).
- Router mode for several models behind one port, Open WebUI via Docker, and `tune`, which checks power and driver settings and says what to change.
- Documentation in English, and the README in English, Indonesian, Simplified Chinese and Spanish.
- CI on Linux, macOS (bash 3.2) and Windows (PowerShell 5.1 and 7).

[0.1.0]: https://github.com/andikaprasetyaaa/config-3060/releases/tag/v0.1.0
