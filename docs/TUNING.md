# Tuning

The slugs already carry sensible settings for each card. This page is for when you want something different: more
context, more speed, less VRAM, or a model to coexist with something else. Every knob below is an `LLAMA_ARG_*` variable
(llama-server reads them directly) or a `C3_*` setting (read by config-3060).

## How to change a setting

| Scope | How |
|---|---|
| One launch | `./c3060 launch <slug> --set LLAMA_ARG_CTX_SIZE=32768` (repeatable), or `--ctx 32768` |
| One launch, from the shell | `LLAMA_ARG_CTX_SIZE=32768 ./c3060 launch <slug>` |
| Every launch | `./c3060 settings set LLAMA_ARG_CTX_SIZE=32768` (undo: `settings unset LLAMA_ARG_CTX_SIZE`) |
| Remove a slug's value | `--set LLAMA_ARG_CACHE_TYPE_K=` (empty = remove, so llama-server's default applies) |
| One slug, permanently | Copy `models/<model>/<variant>.env` to a new variant name and edit it ([SLUGS.md](SLUGS.md)) |

Check the result with `./c3060 config <slug>`, which lists every value and where it came from, or with `--dry-run`.
`settings set` refuses `LLAMA_ARG_*` names that llama-server b12977 does not know, so a typo fails loudly instead of
being ignored.

## More context

Context costs KV cache, which grows linearly with context, in VRAM. Options, from cheapest to most expensive:

1. **Use a model with cheap context.** Qwen3.5 (8 of 32 layers have KV) and Gemma 4 (sliding windows plus shared KV) fit
   64K–128K where older designs fit 16K. `./c3060 calc <slug> --ctx 131072` shows the cost.
2. **Quantize the KV cache further:** `LLAMA_ARG_CACHE_TYPE_K=q4_0` and `LLAMA_ARG_CACHE_TYPE_V=q4_0` halve it again compared
   with q8_0. The quality cost is small for V and larger for K. A common compromise is K at q8_0 and V at q4_0.
3. **Lower the ubatch** (see below) to shrink the compute buffer.
4. **Accept partial offload.** With a context larger than fits, `--fit` moves layers to RAM, which works but is slower.

To find the largest context that stays fully on the GPU, run `./c3060 calc <slug> --ctx N` for a few values of N. Then
launch and check that the summary shows all layers on the GPU.

## More speed

| Lever | Effect | Notes |
|---|---|---|
| Keep everything on the GPU | The biggest one | Check the launch summary: `GPU layers 33/33`, not `28/33` |
| Smaller quant | Fewer bytes per token → faster decode | IQ4_XS vs Q6_K: roughly 1.3× faster, with a small quality loss |
| MoE instead of dense | Only the active experts are read | `lfm2.5-8b-a1b` reads ~1B parameters per token |
| Plugged in + Performance mode | Higher power limits | Matters most for prefill and MoE ([LEGION5.md](LEGION5.md)) |
| Close GPU apps, Hybrid mode | More VRAM free → fewer layers in RAM | `./c3060 status` shows VRAM in use |
| Second RAM module / faster RAM | Faster experts in RAM | Single → dual channel doubles RAM bandwidth |

Measure every change with `./c3060 bench`. It runs the same prompts each time, so before and after numbers are comparable.

## Less VRAM

| Knob | Saves | Cost |
|---|---|---|
| `LLAMA_ARG_UBATCH=256` | Half the compute buffer. For models with a big vocabulary (Qwen: 248K tokens) the logits part shrinks by `256 × vocab × 4` bytes, about 0.25 GiB | Somewhat slower prompt processing. Generation unchanged |
| `LLAMA_ARG_CTX_SIZE` lower | KV cache, linearly | Less context |
| `LLAMA_ARG_CACHE_TYPE_V=q4_0` | ~45% of V cache vs q8_0 | Small quality cost |
| `LLAMA_ARG_MMPROJ_OFFLOAD=0` | The vision encoder (0.7–1.0 GiB) | Images are encoded on the CPU (seconds) |
| `LLAMA_ARG_FIT_TARGET=384` | 128 MiB more for the model | Less headroom. Risky if anything else uses the GPU |

`LLAMA_ARG_BATCH` (2048) is the logical batch and costs no VRAM. Only the ubatch is allocated.

## MoE models: experts in RAM

For `gpt-oss-20b`, `lfm2.5-24b-a2b` and `qwen3.6-35b-a3b`, the slugs let `--fit` decide how many experts stay on the GPU.
That is usually the best choice, because `--fit` sees the real free VRAM at start-up. To pin it yourself, for repeatable
benchmarks or to leave room for a second server:

```bash
./c3060 launch qwen3.6-35b-a3b/ud-iq3xxs --set LLAMA_ARG_N_CPU_MOE=30
```

`LLAMA_ARG_N_CPU_MOE=N` keeps the experts of the first N layers in RAM, and `LLAMA_ARG_CPU_MOE=1` keeps all experts in
RAM. Raise N if loading fails with out-of-memory. Lower it while it still loads, for more speed. `./c3060 calc` reports
the N it expects `--fit` to choose.

## Threads

llama.cpp computes RAM-resident layers and experts on the CPU. The default thread count is usually right:

- **Linux:** llama.cpp already prefers P-cores on Intel hybrid CPUs (12th gen and later).
- **Windows:** `detect` sets `LLAMA_ARG_THREADS` to the number of P-cores on Intel hybrid CPUs, because E-cores slow the
  whole team down.
- **AMD Ryzen** (Legion AMD models): physical cores is a good value, for example `LLAMA_ARG_THREADS=8` on a 5800H or 6800H.

Only models with work on the CPU care about this. For a model fully on the GPU, threads hardly matter.

## Running two servers on one GPU

Each slug has its own port: chat 8060, embeddings 8061, FIM 8012. On a 6 GB card:

1. Start the **smaller** server first, for example `./c3060 launch qwen2.5-coder-1.5b/fim` (about 2.2 GiB).
2. Then start the chat model. Its `--fit` sees what is left, and places itself accordingly. A small model like
   `gemma-4-e2b/q4kxl` stays fully on the GPU, while a 4B model will put some layers in RAM.
3. The embedding slug runs on the CPU and costs no VRAM at all.

For several chat models, use the **router** instead (`./c3060 router`). It keeps one model in VRAM at a time and swaps on
demand ([INTEGRATIONS.md](INTEGRATIONS.md#one-endpoint-for-every-model-the-router)).

## Idle unloading

`C3_SLEEP_IDLE_SECONDS` (1800 on laptop profiles) unloads the model after that many idle seconds and frees the VRAM.
The server keeps answering `/health`, and the next real request reloads the model, which takes a few seconds from the
page cache. Set it to `-1` to keep the model loaded:

```bash
./c3060 settings set C3_SLEEP_IDLE_SECONDS=-1
```

## Prompt cache in RAM

`LLAMA_ARG_CACHE_RAM` (MiB) keeps recent prompts' KV in system RAM, so returning to an earlier conversation does not
reprocess it. `detect` sets 1024 on 16 GB machines, 4096 on 32 GB and 8192 on 64 GB. On 16 GB with a big MoE model,
`0` frees that memory.

## Swap and zram (Linux)

MoE slugs on 16 GB of RAM leave little room for anything else. Some swap keeps the desktop alive when memory gets tight.
The model's own weights are memory-mapped from the GGUF file and are never written to swap.

```bash
# zram: compressed swap in RAM (Ubuntu/Debian; Fedora has it by default)
sudo apt install zram-tools
echo -e "ALGO=zstd\nPERCENT=50" | sudo tee /etc/default/zramswap
sudo systemctl restart zramswap

# or an 8 GB swap file on the SSD
sudo fallocate -l 8G /swapfile && sudo chmod 600 /swapfile
sudo mkswap /swapfile && sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
```

`./c3060 tune` reports when there is less than 4 GB of swap on a 16 GB machine. On Windows the page file is managed
automatically. Leave it on.

## Power (desktop cards)

Decode is bandwidth-bound, so a lower power limit costs little generation speed: `sudo nvidia-smi -pl 130` on a
170 W card (Linux; it resets at reboot). Prefill slows more. Measure both with `bench`. On laptops the power limit is set
by the power mode, not by `nvidia-smi`.

## Engine choice

The native and Docker engines run the same llama.cpp build with the same settings, so speed is the same. The native one
starts faster and has no container overhead in RAM. Docker is handy if you already manage everything with Compose, or want
`restart: unless-stopped` (`C3_RESTART`). Switch per launch with `--native` / `--docker`, or set `C3_ENGINE`.

## Extra llama-server flags

A few llama-server flags have no environment variable (for example `--threads-batch` and `--prio`). Pass them with
`C3_EXTRA_ARGS`:

```bash
./c3060 launch <slug> --set C3_EXTRA_ARGS="--threads-batch 8"
```

`./c3060 launch --dry-run` shows the exact command line.
