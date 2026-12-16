# Getting started

This page goes from a fresh machine to a model answering on your RTX 3060, and explains what each step
does. Expect about 15 minutes, most of it downloading. Platform details are in [WINDOWS.md](WINDOWS.md),
[LINUX.md](LINUX.md) and [WSL2.md](WSL2.md). On a Legion 5, also read [LEGION5.md](LEGION5.md).

## 1. What you need

| | Minimum | Notes |
|---|---|---|
| GPU | Any RTX 3060: laptop 6 GB, desktop 8 GB or 12 GB, or a 3060 Ti | Other NVIDIA cards with 6 GB or more work too; they get the closest profile |
| NVIDIA driver | One that supports CUDA 12.4: R550 or newer | `nvidia-smi` shows the version in its header. Linux: 550.54+; Windows: 551.61+ |
| RAM | 16 GB | 32 GB opens the bigger MoE models; see [MODELS.md](MODELS.md) |
| Disk | ~1 GB for llama.cpp + the model (3.5 GB for the default) | An SSD makes model loading much faster |
| OS | Windows 10/11, or Linux (x86-64, glibc), or WSL2 | macOS has no NVIDIA GPU, so it is not a target |
| Optional | Python 3.8+ | For `verify`, `bench`, `calc` and the estimate in `show`. Everything else works without it |
| Optional | Docker | Only for the Docker engine and Open WebUI. The native engine needs nothing |

## 2. Get the code

```bash
git clone https://github.com/andikaprasetyaaa/config-3060.git
cd config-3060
```

Without git, download the [ZIP](https://github.com/andikaprasetyaaa/config-3060/archive/refs/heads/main.zip) and
extract it. The folder can live anywhere, but on Windows avoid a path that OneDrive syncs.

From here, the command on Linux and WSL2 is `./c3060 …`. On Windows it is `.\c3060.cmd …`. In PowerShell
`.\c3060.ps1 …` works too, if your execution policy allows scripts.

## 3. Setup

```bash
./c3060 setup
```

`setup` does four things, and asks before each download:

1. **Checks the basics.** On Linux that means curl, Python and `nvidia-smi`; on Windows, `nvidia-smi`.
2. **Detects the machine** (`c3060 detect`). It reads the GPU model, VRAM, driver and CUDA version, whether
   the GPU drives a screen, the CPU (and its P-cores on Intel hybrid CPUs), RAM size, type and module count, and the
   power state. On Lenovo machines it also reads the model name, which identifies the Legion generation.
   It then picks a **hardware profile** and saves what it found to `hardware.env` in your config folder.
3. **Offers to install llama.cpp**, the official b12977 CUDA build (~0.8 GB). It goes into your data folder; nothing
   is installed system-wide. If Docker with GPU access is present, you can skip this and use the Docker engine.
4. **Offers to download the default model** for your profile: `qwen3.5-4b/q6k` on 6 GB GPUs,
   `qwen3.5-9b/iq4xs` on 8 GB, `qwen3.5-9b/q6k` on 12 GB.

Read the detect report. A line starting with `!` is something that costs speed, such as being on battery, the
GPU driving the display, one RAM module, or Quiet mode. `./c3060 tune` explains how to fix each one.

## 4. Launch

```bash
./c3060 launch                      # the default model for this machine
./c3060 launch qwen3.5-9b/iq4xs     # or name a slug
```

The launcher merges the settings (see [SLUGS.md](SLUGS.md)), checks that the port is free and the files are
present (it offers to download them if not), starts llama-server, and waits until `/health` answers.
Loading a 3–5 GB model takes from a few seconds (SSD, warm cache) to a minute.

When it is ready, you get the **real numbers** read from llama.cpp's own log, not an estimate:

```
  GPU layers 33/33 · VRAM: weights … GiB + KV … GiB + compute … GiB · context 65536
  nvidia-smi: … of 6144 MiB in use
✓ qwen3.5-4b/q6k is ready
  Chat UI  http://127.0.0.1:8060
  API      http://127.0.0.1:8060/v1   model: "qwen3.5-4b/q6k"
```

If the first number shows fewer layers on the GPU than the model has (for example `28/33`), `--fit` had to put
some layers in RAM because the VRAM was not free. Generation is then slower. Close other GPU programs and
relaunch, or see [TUNING.md](TUNING.md).

Useful launch options:

| Option | Effect |
|---|---|
| `--ctx 16384` | Run with a different context size this time |
| `--set KEY=VALUE` | Any `LLAMA_ARG_*` or `C3_*` override for this run (repeatable). `KEY=` with no value removes a key |
| `--port 8070` | Another port, for example to run a second model |
| `--docker` / `--native` | Pick the engine (by default: native if installed, else Docker) |
| `--dry-run` | Print the merged settings and the command, and start nothing |
| `-y` | Download missing files without asking |

## 5. Check it

```bash
./c3060 verify
```

`verify` sends real requests: the health check, the model list, a short chat, a streamed chat, and a tool
call that asks the model to call `get_weather`. Vision slugs also get an image test, the FIM slug an `/infill`
test, and the embedding slug a similarity test. Add `--long` to fill most of the context and ask about a
detail buried in it, which shows the context size really works.

## 6. Use it

- **In the browser:** http://127.0.0.1:8060 is llama-server's built-in chat page.
- **From any OpenAI client:** base URL `http://127.0.0.1:8060/v1`, any API key unless you set one, model name =
  the slug (for example `qwen3.5-4b/q6k`).
- **A full chat app:** `./c3060 webui` starts Open WebUI in Docker on http://127.0.0.1:3000. Without Docker,
  see [INTEGRATIONS.md](INTEGRATIONS.md) for pip and uv.

```bash
curl http://127.0.0.1:8060/v1/chat/completions -H "Content-Type: application/json" \
  -d '{"model":"qwen3.5-4b/q6k","messages":[{"role":"user","content":"Explain VRAM in one sentence."}]}'
```

```python
from openai import OpenAI
client = OpenAI(base_url="http://127.0.0.1:8060/v1", api_key="none")
r = client.chat.completions.create(model="qwen3.5-4b/q6k",
                                   messages=[{"role": "user", "content": "Hello!"}])
print(r.choices[0].message.content)
```

## 7. Stop it

```bash
./c3060 stop          # the running server (asks for --port or --all if there are several)
./c3060 stop --all
```

Laptop profiles also unload the model after 30 idle minutes (`C3_SLEEP_IDLE_SECONDS=1800`), which frees the VRAM
for games. The server stays up, and the next request loads the model again.

## 8. Where to go next

| To… | Run / read |
|---|---|
| See what else fits your machine | `./c3060 list`, `./c3060 list --pick vision` |
| Learn about one slug before downloading | `./c3060 show gemma-4-e4b/qat` |
| Estimate a model that is not in the catalog | `./c3060 calc hf:owner/repo/file.gguf --ctx 32768` |
| Switch between models from one endpoint | `./c3060 router` ([INTEGRATIONS.md](INTEGRATIONS.md#one-endpoint-for-every-model-the-router)) |
| Make a setting permanent | `./c3060 settings set LLAMA_ARG_CTX_SIZE=32768` |
| See where a value comes from | `./c3060 config qwen3.5-4b/q6k` |
| Get the most out of a Legion | [LEGION5.md](LEGION5.md) and `./c3060 tune` |
| Measure your speed and share it | `./c3060 bench` → [BENCHMARKS.md](../BENCHMARKS.md) |
| Fix something | [TROUBLESHOOTING.md](TROUBLESHOOTING.md), then `./c3060 report` |
