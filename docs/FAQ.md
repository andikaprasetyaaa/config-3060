# FAQ

### Is 6 GB of VRAM really enough for a useful model?

Yes, for the right models. A 4B model of the Qwen3.5 generation at 6-bit, with 64K of context, fits entirely in 6 GB.
It handles everyday chat, writing, summaries and tool calls well. For more knowledge, the 9B at 4-bit fits with 24K of
context, and mixture-of-experts models up to 35B run with their experts in system RAM. What 6 GB cannot do is run a dense
model of 12B or more quickly. [MODELS.md](MODELS.md) shows what fits where.

### Why are all the numbers "estimates"?

Because nobody has run these slugs on an RTX 3060 yet. The settings and the VRAM math are careful, but a measurement
beats a calculation. Run `./c3060 bench`, add the row to [BENCHMARKS.md](../BENCHMARKS.md), and the slug can move from
🧪 to ✅.

### Which Legion 5 do I have, and does it matter?

`./c3060 detect` tells you. Gen 6 (2021) and Gen 7 (2022) behave the same for models that sit on the GPU. Gen 7's DDR5
makes models with experts in RAM about a third faster. See [LEGION5.md](LEGION5.md).

### Do I need Docker or WSL on Windows?

No. `c3060.cmd` runs the official llama.cpp Windows build directly. Docker is optional, and only needed for
`launch --docker` and the Open WebUI shortcut. See [WINDOWS.md](WINDOWS.md).

### Does it work on battery?

Yes, but slowly: laptops cut the GPU's power limit hard on battery. Use `gemma-4-e2b/q4kxl` (`./c3060 list --pick battery`)
when unplugged.

### Can I game while a model is loaded?

The model occupies most of the VRAM. Stop it (`./c3060 stop`), or let the laptop profiles' idle timer unload it after 30
minutes (`C3_SLEEP_IDLE_SECONDS`). The server stays up and reloads the model on the next request.

### Why llama.cpp and not vLLM, SGLang or Ollama?

llama.cpp is the engine that fits small GPUs best. It is the only one of these with fine-grained CPU/GPU splitting
(`--fit`, MoE experts in RAM), a quantized KV cache on Ampere, GGUF quants down to 2–3 bits, and native Windows builds.
vLLM and SGLang shine on big GPUs with many users. Ollama is built on llama.cpp too, but hides the knobs this project tunes.

### Can I use models that are not in the catalog?

Yes. `./c3060 calc hf:owner/repo/file.gguf --ctx 32768` estimates any GGUF first. To run it, write a slug, which is a
small `.env` file: [SLUGS.md](SLUGS.md). You can also run llama-server yourself with your own flags; config-3060 does not
lock anything.

### Where are my settings, models and logs?

Settings: `~/.config/config-3060/` (Windows `%APPDATA%\config-3060\`). Models and llama.cpp: `~/.local/share/config-3060/`
(Windows `%LOCALAPPDATA%\config-3060\`). Logs: `.run/` in the repo folder. `./c3060 settings path` prints the settings file.

### How do I update?

`git pull` for new slugs and fixes. When a new version pins a newer llama.cpp build, `./c3060 install` fetches it (the old
build stays until you delete it). Downloaded models are reused; a slug only downloads what changed.

### Is my data sent anywhere?

No. Inference runs locally. The network is only used to download llama.cpp from GitHub and models from Hugging Face (or
your `HF_ENDPOINT`), and to read GGUF headers for `calc`. There is no telemetry. The server listens on `127.0.0.1`
unless you change `C3_BIND`.

### Can several people use it at once?

`LLAMA_ARG_N_PARALLEL=1` gives the whole context to one conversation, which is the right choice on 6 GB. With `N_PARALLEL=2`
the context is split between two slots, each with half the context. Fine for two light users on a 12 GB card.

### Does it work with AMD or Intel GPUs, or on a Mac?

Not as shipped. The profiles, the CUDA builds and the Docker image are for NVIDIA. llama.cpp itself supports Vulkan,
ROCm, SYCL and Metal, and the slugs' settings would mostly carry over, but nobody has wired that up here. Contributions
are welcome.

### Is this affiliated with club-3090, NVIDIA or Lenovo?

No. config-3060 is an independent project, inspired by the idea of [club-3090](https://github.com/noonghunna/club-3090)
and written from scratch. It is not affiliated with or endorsed by club-3090, NVIDIA, Lenovo or any model vendor.
Product names are used only to say which hardware this is for.
