<p align="center">
  <img src="docs/assets/banner.svg" alt="config-3060：在 RTX 3060 上本地运行大模型，专为联想拯救者 Legion 5 调优" width="100%">
</p>

<p align="center">
  <a href="README.md">English</a> ·
  <a href="README.id.md">Bahasa Indonesia</a> ·
  <b>简体中文</b> ·
  <a href="README.es.md">Español</a>
</p>

<p align="center">
  <a href="https://github.com/andikaprasetyaaa/config-3060/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/andikaprasetyaaa/config-3060/actions/workflows/ci.yml/badge.svg"></a>
  <img alt="llama.cpp b12977" src="https://img.shields.io/badge/llama.cpp-b12977-34d399">
  <img alt="Windows, Linux, WSL2" src="https://img.shields.io/badge/runs%20on-Windows%20%7C%20Linux%20%7C%20WSL2-0ea5e9">
  <img alt="GPU: RTX 3060 6/8/12 GB" src="https://img.shields.io/badge/GPU-RTX%203060%206%20%7C%208%20%7C%2012%20GB-76b900">
  <a href="LICENSE"><img alt="许可证：Apache-2.0" src="https://img.shields.io/badge/license-Apache--2.0-blue"></a>
</p>

# config-3060

**在 RTX 3060 上运行好用的大语言模型，首先面向联想拯救者 Legion 5 的 6 GB 笔记本显卡。**
config-3060 由一组经过计算验证的配方和一个一条命令就能启动的启动器组成。它会识别你的机器，包括每一代 Legion 5，
按你的显存和内存挑选合适的模型参数，下载经过 SHA-256 校验的 GGUF 权重，再通过 **llama.cpp** 提供
**兼容 OpenAI 的 API**。可以在 **Windows** 上原生运行（PowerShell，不需要 WSL 或 Docker），
也可以在 **Linux** 上原生运行，或使用 Docker。

> **灵感来自 [club-3090](https://github.com/noonghunna/club-3090)** 及其理念：精选的 *slug*、一条命令启动、如实的数据。
> config-3060 是一个独立项目，代码完全自行编写，专为显存只有 3090 四分之一的显卡设计，尤其是 6 GB 的笔记本显卡。
> 本项目与 club-3090 及其作者没有任何隶属或背书关系。

> [!IMPORTANT]
> **真实状态（v0.1.0）**：全部 18 个 slug 都标记为 🧪。它们的参数来自模型卡、llama.cpp b12977
> 以及本仓库的显存计算器，**还没有任何一个在真实的 RTX 3060 上测量过**。下面所有的速度和显存数字都是
> [`tools/vram_calc.py`](tools/vram_calc.py) 给出的*估算值*，不是基准测试结果。欢迎运行 `c3060 bench`，
> 把结果添加到 [`BENCHMARKS.md`](BENCHMARKS.md)。最早的实测结果将替换这些估算值。

## 为什么 3060 需要专门的配方

- **6 GB 很紧张。** 在 6 GB 上，浪费 300 MiB 就可能决定模型是"全部放进显卡"还是"慢三分之一"。
  这里的配置文件只保留 512 MiB 余量（llama.cpp 默认为 1 GiB），使用 q8_0 KV 缓存，把嵌入模型放在 CPU 上，
  并在 logits 缓冲区成为瓶颈时调低 `ubatch`。
- **笔记本有自己的脾气。** 混合模式与独显直连、联想性能模式（Fn+Q）、电池供电时的功耗限制以及
  Dynamic Boost 都会影响速度。`c3060 detect` 和 `c3060 tune` 会帮你检查这些设置。
- **16 GB 内存才是大模型的真正上限。** 混合专家（MoE）模型会把一部分专家放进内存。目录里只提供
  仍能给操作系统留出空间的组合。
- **内存速度很关键。** Legion 5 第 7 代是 DDR5-4800，第 6 代是 DDR4-3200，因此同一个 MoE 模型在第 7 代上
  大约快三分之一。配置文件和估算都考虑了这一点。

## 选择你的路线

| 你的情况 / 需求 | 从这里开始 |
|---|---|
| **联想拯救者 Legion 5 / 5 Pro**，RTX 3060（2021 第 6 代、2022 第 7 代） | [`docs/LEGION5.md`](docs/LEGION5.md)：识别、混合模式、性能模式、内存升级 |
| **Windows** 原生（不用 WSL、不用 Docker） | [`docs/WINDOWS.md`](docs/WINDOWS.md) |
| **Linux**（Ubuntu、Fedora、Arch 等） | [`docs/LINUX.md`](docs/LINUX.md) |
| Windows 上的 **WSL2** | [`docs/WSL2.md`](docs/WSL2.md) |
| **台式机** RTX 3060 8 GB / 12 GB 或 **3060 Ti** | [`docs/HARDWARE.md`](docs/HARDWARE.md) |
| **第一次使用** | [`docs/GETTING_STARTED.md`](docs/GETTING_STARTED.md)：从零到第一条回答 |
| **该选哪个模型？** | [`docs/MODELS.md`](docs/MODELS.md)：每张卡的显存与速度估算 |
| 在 **Open WebUI、VS Code、脚本** 里使用 | [`docs/INTEGRATIONS.md`](docs/INTEGRATIONS.md) |
| **更快或更长上下文** | [`docs/TUNING.md`](docs/TUNING.md) 和 [`docs/VRAM_MATH.md`](docs/VRAM_MATH.md) |
| **出问题了** | [`docs/TROUBLESHOOTING.md`](docs/TROUBLESHOOTING.md) 和 [`FAQ`](docs/FAQ.md) |

KV 缓存、MoE、GGUF、ubatch 等术语见 [`GLOSSARY`](docs/GLOSSARY.md)。完整文档（英文）索引见 [`docs/README.md`](docs/README.md)。

## 快速开始

你需要 NVIDIA 驱动、约 0.8 GB 的 llama.cpp 下载（或者改用 Docker），以及放模型的磁盘空间（默认模型 3.5 GB）。
Python 3 可选，`verify`、`bench` 和 `calc` 会用到它。

国行拯救者机型（例如 R7000P、Y7000P、R9000P 的 2021、2022 款）会根据型号里的年份识别代数。如果识别失败，
可以手动指定：`c3060 settings set C3_HW_PROFILE=legion5-gen6-rtx3060`（第 7 代为 `legion5-gen7-rtx3060`）。

**Linux 或 WSL2**

```bash
git clone https://github.com/andikaprasetyaaa/config-3060.git && cd config-3060
./c3060 setup      # 检查驱动、识别机器，并提供安装 llama.cpp 和下载默认模型
./c3060 launch     # 在 http://127.0.0.1:8060 启动最适合本机的默认模型
./c3060 verify     # 对运行中的服务器测试聊天、流式输出和工具调用
```

**Windows**（PowerShell 或命令提示符）

```powershell
git clone https://github.com/andikaprasetyaaa/config-3060.git
cd config-3060
.\c3060.cmd setup
.\c3060.cmd launch
.\c3060.cmd verify
```

没有 git？下载 [ZIP 压缩包](https://github.com/andikaprasetyaaa/config-3060/archive/refs/heads/main.zip)，
解压后在该文件夹中运行相同的命令。`c3060.cmd` 不受 PowerShell 执行策略限制，无需修改任何设置。

然后就可以对话了。打开 **http://127.0.0.1:8060** 使用 llama-server 自带的聊天页面，或者调用 API：

```bash
curl http://127.0.0.1:8060/v1/chat/completions -H "Content-Type: application/json" \
  -d '{"model":"qwen3.5-4b/q6k","messages":[{"role":"user","content":"你好！"}]}'
```

任何 OpenAI 客户端都可以使用 `base_url = http://127.0.0.1:8060/v1`。想要完整的聊天应用，可以运行
`./c3060 webui`（Docker 中的 Open WebUI），或参阅 [`docs/INTEGRATIONS.md`](docs/INTEGRATIONS.md)。

## Legion 5 上能跑什么（6 GB 显存 + 16 GB 内存）

6 GB 笔记本显卡的推荐选择。`./c3060 list` 显示*你的*机器能运行的模型，`./c3060 list --pick fast`
（或 `vision`、`reasoning`、`bigbrain`、`battery` 等）按用途筛选。

| 需求 | Slug | 上下文 | 运行位置（估算） | 生成速度（估算） |
|---|---|---:|---|---:|
| 日常聊天、写作、工具调用 **（默认）** | `qwen3.5-4b/q6k` | 64K | 全部在显卡上 | 44–64 tok/s |
| 仍能全部放进显卡的最强模型 | `qwen3.5-9b/iq4xs` | 24K | 全部在显卡上（很紧） | 34–50 tok/s |
| 长文档 | `gemma-4-e4b/qat` | 128K | 全部在显卡上 | 58–85 tok/s |
| 图像（截图、照片、OCR） | `qwen3.5-4b/q5kxl-vision` | 32K | 全部在显卡上 | 47–69 tok/s |
| 速度优先 | `lfm2.5-8b-a1b/q4km` | 64K | 0.4 GiB 专家在内存中 | 93–154 tok/s |
| 逐步推理 | `qwen3.5-4b/q6k-think` · `gpt-oss-20b/mxfp4` | 64K · 32K | 显卡 · 6.7 GiB 专家在内存中 | 44–64 · 17–35 tok/s |
| 16 GB 内存能容纳的最大模型 | `qwen3.6-35b-a3b/ud-iq3xxs` | 32K | 7.9 GiB 专家在内存中 | 35–63 tok/s |
| 电池供电或安静模式 | `gemma-4-e2b/q4kxl` | 128K | 显卡上 2.5 GiB | 92–137 tok/s |
| VS Code 代码补全（端口 8012） | `qwen2.5-coder-1.5b/fim` | 8K | 显卡上 2.4 GiB | 86–128 tok/s |
| RAG 用嵌入（端口 8061） | `embeddinggemma-300m/q8` | 2K | 仅 CPU | n/a |

范围同时覆盖第 6 代和第 7 代时，上限对应内存更快的第 7 代。台式机 RTX 3060 12 GB 的默认模型是
`qwen3.5-9b/q6k`，128K 上下文，全部在显卡上运行。所有显卡上的全部 slug 见 [`docs/MODELS.md`](docs/MODELS.md)。

## 工作原理

```mermaid
flowchart LR
  A[profiles/base.env] --> B[硬件配置<br/>由 c3060 detect 选择]
  B --> C[hardware.env<br/>检测结果]
  C --> D[slug<br/>models/model/variant.env]
  D --> E[settings.env<br/>c3060 settings set]
  E --> F[你的 shell<br/>临时覆盖]
  F --> G((llama-server<br/>LLAMA_ARG_* 环境变量))
```

- 一个 **slug**（例如 `qwen3.5-4b/q6k`）就是一个文件：`models/qwen3.5-4b/q6k.env`。它写明 GGUF 文件
  （固定到某个 Hugging Face 提交，附带大小和 SHA-256），并以 `LLAMA_ARG_*` 变量保存 llama-server 参数，
  这些变量由 llama-server 直接读取。
- 参数是**分层**的：全局默认值、硬件配置、`detect` 的检测结果、slug、你保存的设置、shell，后面的层优先。
  `./c3060 config <slug>` 会显示每个值及其来源。
- slug 没有固定的部分（例如有多少层放在显卡上、哪些 MoE 专家留在内存里）由 llama.cpp 的 **`--fit`**
  根据模型启动时实际空闲的显存来安排。
- 两种引擎使用同一套参数。**原生**引擎是官方 llama.cpp b12977 CUDA 构建，用 `c3060 install` 安装；
  **Docker** 引擎是官方镜像 `ghcr.io/ggml-org/llama.cpp:server-cuda12-v1.1.1`。两者都可用时优先使用原生构建，
  `--docker` 则使用镜像。

详见 [`docs/SLUGS.md`](docs/SLUGS.md)（slug 格式、添加模型）和 [`docs/VRAM_MATH.md`](docs/VRAM_MATH.md)（估算方法）。

## 命令

| 命令 | 作用 |
|---|---|
| `setup` | 检查驱动、识别机器，然后提供安装 llama.cpp 和下载默认模型 |
| `detect` | 识别显卡、Legion 代数、内存和电源状态，选择硬件配置 |
| `list [--all] [--pick P]` | 按本机显存和内存筛选后的模型目录 |
| `show <slug>` | slug 的说明、文件、参数，以及显存和速度估算 |
| `download <slug>…` | 从 Hugging Face 下载，支持断点续传和 SHA-256 校验 |
| `launch [slug]` | 启动模型。支持 `--ctx`、`--port`、`--set KEY=VALUE`、`--native/--docker`、`--dry-run` |
| `verify [--long]` | 测试运行中的服务器：聊天、流式输出、工具调用，以及视觉、FIM 或嵌入 |
| `status` / `logs [-f]` | 服务器、就绪状态、上下文大小，以及显存、温度和功耗 |
| `bench` | 测量预填充和生成速度，输出一行可加入 `BENCHMARKS.md` 的结果 |
| `router` | 一个端点服务所有已下载的模型，按需切换（显存中同时只有一个模型） |
| `webui [up\|down]` | Open WebUI，地址 http://127.0.0.1:3000（Docker） |
| `tune [--apply]` | 笔记本检查：充电器、性能模式、混合模式、Dynamic Boost、交换空间、WSL 内存 |
| `calc [slug\|--all]` | 下载前估算显存、内存和速度 |
| `settings` / `config` | 保存的覆盖设置，以及显示每个值来源的合并视图 |
| `install [--cuda 12\|13]` | 安装官方 llama.cpp CUDA 构建（无需 Docker） |
| `models` / `rm <slug>` | 查看磁盘上的模型，或删除某个 slug 的文件 |
| `stop [--all]` / `report` | 停止服务器，或生成用于报告问题的诊断文件（已隐藏密钥） |

Linux 上使用 `./c3060 <命令>`，Windows 上使用 `.\c3060.cmd <命令>` 或 `.\c3060.ps1 <命令>`。每个命令都支持 `--help`。

## 文件位置

| | Linux / WSL2 | Windows |
|---|---|---|
| 你的设置（`settings.env`、`hardware.env`） | `~/.config/config-3060/` | `%APPDATA%\config-3060\` |
| 模型和 llama.cpp 构建 | `~/.local/share/config-3060/` | `%LOCALAPPDATA%\config-3060\` |
| 日志和服务器状态 | 本文件夹下的 `.run/` | 本文件夹下的 `.run\` |

用 `c3060 settings set C3_MODEL_DIR=/path/to/big/disk` 把模型放到别的磁盘。
不会向系统安装任何东西，删除上述文件夹即可彻底移除 config-3060。

## 参与贡献

目前最有价值的贡献是**实测数据**：在你的机器上运行 `./c3060 bench`，把它输出的那一行通过 pull request 提交。
6 GB 的 Legion、8 GB 和 12 GB 台式机以及 3060 Ti 的数据都需要。也欢迎新的 slug、其他品牌笔记本的修复和翻译。
详见 [`CONTRIBUTING.md`](CONTRIBUTING.md)。

## 致谢

- **灵感来自** noonghunna 的 [club-3090](https://github.com/noonghunna/club-3090)：slug、一条命令启动、
  用实测数据代替猜测。config-3060 是独立项目，代码自行编写，与 club-3090 没有隶属关系。
- [llama.cpp](https://github.com/ggml-org/llama.cpp)（ggml-org）完成了所有真正的工作。它的 `--fit`、
  路由模式和 `LLAMA_ARG_*` 变量让小显存启动器变得简单。
- 模型权重来自其作者和量化者：Qwen、Google（Gemma）、OpenAI（gpt-oss）、Liquid AI（LFM）、
  [Unsloth](https://huggingface.co/unsloth) 和 [ggml-org](https://huggingface.co/ggml-org)。
  每个模型都有自己的许可证，列在 [`docs/MODELS.md`](docs/MODELS.md) 中。
- [Open WebUI](https://github.com/open-webui/open-webui) 提供可选的聊天界面。

## 许可证

本仓库的代码和文档采用 [Apache License 2.0](LICENSE)。模型权重不属于本仓库，它们按各自的许可证从 Hugging Face 下载。

*本项目与 NVIDIA、联想或任何模型厂商均无关联。RTX、GeForce、Legion（拯救者）等名称是其各自所有者的商标，
此处仅用于说明适用的硬件。*
