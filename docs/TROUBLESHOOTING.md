# Troubleshooting

First steps for almost any problem:

```bash
./c3060 status        # is a server running, is it ready, what is on the GPU?
./c3060 logs          # the last 100 lines of llama-server's log (-f to follow)
./c3060 detect        # what config-3060 thinks this machine is
./c3060 config <slug> # every setting that will be used, and where it comes from
```

When a launch fails, the launcher prints the end of the log and a hint for the common causes. If you are stuck,
`./c3060 report` writes `.run/report-<time>.md` with the machine facts, settings (secrets hidden), engine version, log
tails and `nvidia-smi`. Read it, then attach it to a GitHub issue.

## Setup and detection

| Symptom | Cause | Fix |
|---|---|---|
| `nvidia-smi not found` | No NVIDIA driver, or a broken one | Install it: [LINUX.md](LINUX.md#1-the-nvidia-driver), [WINDOWS.md](WINDOWS.md#requirements). On WSL2, update the *Windows* driver |
| Detected as a generic laptop on a Legion | The firmware name did not match | `c3060 settings set C3_HW_PROFILE=legion5-gen6-rtx3060` (or `gen7`); see [LEGION5.md](LEGION5.md#which-legion-do-you-have) |
| "driver supports CUDA 12.x; … need CUDA 12.4+" | Old driver | Update to R550 or newer (570+ recommended) |
| "only one RAM module" | Single-channel RAM | Expected on some configurations. It halves RAM bandwidth, so MoE models suffer. Add a matching module |
| `python3 missing` | Python not installed | Only `verify`, `bench` and `calc` need it: `sudo apt install python3`, or `winget install Python.Python.3.12` |

## Downloads

| Symptom | Cause | Fix |
|---|---|---|
| Download stops halfway | Network drop | Run the same `download` / `launch` again. It resumes from the `.part` file |
| `sha256 mismatch` | Corrupted or changed file | The bad file is discarded; run `download` again. If it repeats, the upstream file changed: open an issue |
| `not enough disk space` | The check adds 256 MiB of headroom | Free space, or move models: `c3060 settings set C3_MODEL_DIR=/bigger/disk` |
| HTTP 401/403 | Gated or private repository | Set `HF_TOKEN` in your environment. It is sent only to the download host (`HF_ENDPOINT`, Hugging Face by default), and never written to disk |
| Slow or blocked access to huggingface.co | Regional network | Set `HF_ENDPOINT` to a mirror you trust. Files are still checked against the pinned SHA-256 |

## The server does not start

| Log says | Cause | Fix |
|---|---|---|
| `out of memory`, `cudaMalloc failed`, `failed to allocate` | Not enough free VRAM | Close GPU programs (`c3060 status`), use `--ctx 16384`, or pick a smaller slug. On Windows see [Sysmem Fallback](WINDOWS.md#sysmem-fallback) |
| `unknown model architecture` | llama.cpp is older than the model | `c3060 install --force`, or a newer `C3_IMAGE` for Docker |
| `CUDA driver version is insufficient`, `no CUDA-capable device` | Driver too old or GPU not visible | Update the driver, then run `c3060 detect` again |
| `could not select device driver "nvidia"` | Docker cannot reach the GPU | Install the NVIDIA Container Toolkit ([LINUX.md](LINUX.md#the-docker-engine)) |
| `address already in use` | Port taken | `c3060 status`, `c3060 stop --port N`, or launch with `--port 8070` |
| `failed to load model` | Damaged or incomplete GGUF | `c3060 download <slug>` re-verifies the file and fetches it again if needed |
| "still not ready after 600 s" | Very slow disk, or a huge model on HDD or USB | It keeps loading in the background. Watch `c3060 logs -f`. Raise `C3_START_TIMEOUT` |
| `error while loading shared libraries: libcudart…` (Linux) | Running the binary by hand | Use `c3060 launch`, which sets `LD_LIBRARY_PATH`, or run `install --force` |
| Nothing in the log, process gone (Linux) | Killed by the OOM killer: RAM, not VRAM | `dmesg \| tail`. Use a smaller MoE slug, close apps, add swap ([TUNING.md](TUNING.md#swap-and-zram-linux)) |

## It is slow

| Check | How | Fix |
|---|---|---|
| Are all layers on the GPU? | The launch summary: `GPU layers 33/33` vs `28/33` | Free VRAM, lower the context, or use a smaller quant |
| On battery or Quiet mode? | `c3060 detect`, or `tune` | Plug in, press Fn+Q until the LED is red |
| Is the RTX GPU driving the screen? | `detect` says "drives a display" | Switch to Hybrid mode ([LEGION5.md](LEGION5.md#hybrid-mode-vs-dgpu-mode)) |
| Is another program using the GPU? | `c3060 status` before launching | Close browsers with hardware acceleration, games, overlays |
| Spilling into shared memory (Windows)? | GPU memory "full" in Task Manager, very slow tokens | Disable Sysmem Fallback for llama-server.exe |
| Throttling? | `c3060 status`: temperature near 87 °C, clock dropping | Clear the vents, use a stand, Performance mode |
| Single-channel RAM or slow RAM (MoE slugs)? | `detect` RAM line | Add a second module |
| The first request after idle is slow | The model was unloaded (`C3_SLEEP_IDLE_SECONDS`) | Expected. Set `-1` to keep it loaded |

`c3060 bench` gives comparable numbers before and after each change.

## Odd output

| Symptom | Cause | Fix |
|---|---|---|
| `<think>` text or long reasoning in the answer | A thinking model or slug | Use the instruct slug (thinking off), send `"chat_template_kwargs": {"enable_thinking": false}`, or read `reasoning_content` in your client |
| Answers cut off | `max_tokens` too low for a thinking model | Raise `max_tokens` (8K+) |
| Repetition or gibberish | Client overrides sampling with extreme values, or the context overflowed | Let the server defaults apply. Check the context size in `c3060 status` |
| The FIM model chats strangely | It is a base model for `/infill` | Use it only for autocomplete. Chat with a chat slug |
| Tool calls come back as plain text | The client sent no `tools` array, or the model is too small for the task | Check `c3060 verify`, which tests a tool call. Try a 9B or MoE slug |

## Open WebUI

| Symptom | Fix |
|---|---|
| No models in the picker | Is a server running (`c3060 status`)? With the router, check that models are downloaded. Then *Admin settings → Connections*: the URL must end in `/v1` |
| "Connection refused" from the container on Docker Desktop | Restart with `c3060 webui down && c3060 webui`. If it persists, set `C3_BIND=0.0.0.0` with a `LLAMA_API_KEY` so the container can reach the host |
| Uploading documents fails | Start the embedding server: `c3060 launch embeddinggemma-300m/q8` |

## Platform pages

- Windows: [WINDOWS.md](WINDOWS.md#windows-specific-problems)
- WSL2: [WSL2.md](WSL2.md#wsl-specific-problems)
- Linux drivers and Docker: [LINUX.md](LINUX.md)

## Reporting a bug

1. `./c3060 report` (Windows: `.\c3060.cmd report`).
2. Read the file. It hides `LLAMA_API_KEY`, tokens and your home folder, but check it anyway.
3. Open an issue at https://github.com/andikaprasetyaaa/config-3060/issues with what you ran, what you expected, and the report.
