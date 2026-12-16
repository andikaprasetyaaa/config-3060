# Hardware: the RTX 3060 family

"RTX 3060" covers four quite different GPUs. They differ in VRAM, in memory bandwidth (which sets generation speed) and
in power. config-3060 has a profile for each one, plus two Legion 5 profiles for the laptop part.

## The cards

| | RTX 3060 Laptop | RTX 3060 8 GB | RTX 3060 12 GB | RTX 3060 Ti |
|---|---|---|---|---|
| Chip | GA106 | GA106 | GA106 | GA104 |
| CUDA cores | 3840 | 3584 | 3584 | 4864 |
| VRAM | **6 GB** GDDR6 | 8 GB GDDR6 | **12 GB** GDDR6 | 8 GB GDDR6 (or GDDR6X) |
| Memory bus | 192-bit | **128-bit** | 192-bit | 256-bit |
| Bandwidth | 336 GB/s | **240 GB/s** | 360 GB/s | 448 GB/s (608 GB/s GDDR6X) |
| Power | 60–115 W + Dynamic Boost, set by the laptop maker | 170 W | 170 W | 200 W |
| Profile | `legion5-gen6-rtx3060`, `legion5-gen7-rtx3060`, `rtx3060-laptop-6gb` | `rtx3060-8gb` | `rtx3060-12gb` | `rtx3060ti-8gb` |
| Default slug | `qwen3.5-4b/q6k` | `qwen3.5-9b/iq4xs` | `qwen3.5-9b/q6k` | `qwen3.5-9b/iq4xs` |

All of them are Ampere (compute capability 8.6). They support flash attention, a quantized KV cache and every GGUF
quant type that llama.cpp's CUDA backend handles.

Watch out for the **8 GB desktop RTX 3060**. It has more VRAM than the laptop chip, but its 128-bit bus gives it about
30% less bandwidth. A model that fits on both cards generates *faster on a Legion's 6 GB GPU*. The 8 GB card wins only
when the extra 2 GB keeps a model off system RAM.

## What decides speed

**Generation (decode)** produces one token at a time. Each token reads every active weight once, so its speed is set by
memory bandwidth:

```
tokens/s  ≈  effective bandwidth  ÷  bytes read per token
```

A 3.3 GB model fully on a 336 GB/s GPU tops out near 100 tokens/s in theory. In practice llama.cpp reaches roughly
45–65% of that on these cards, which is where the estimates in this repo come from ([VRAM_MATH.md](VRAM_MATH.md)).
More GPU power barely helps decode. That is why Balanced mode on a laptop, or a power cap on a desktop, costs less than
you might expect.

**Prompt processing (prefill)** handles the whole prompt in large batches. It is compute-bound, so it benefits from
GPU clocks, power limits and cooling. Long documents, RAG and coding agents with big contexts spend most of their time
here.

**Weights in system RAM** run on the CPU, at RAM speed. Generation is slower in proportion to the share of bytes that
live there:

| Memory | Peak bandwidth (dual channel) |
|---|---|
| DDR4-3200 (Legion Gen 6, most desktops of that era) | 51.2 GB/s |
| DDR5-4800 (Legion Gen 7) | 76.8 GB/s |
| Single channel (one module) | half of the above |

This is why **mixture-of-experts (MoE)** models work on small GPUs. Only a few experts run per token, for example 4 of
64 for LFM2.5-24B-A2B, so experts kept in RAM cost far less than dense layers would. It is also why a RAM upgrade, or a
second module for dual channel, speeds them up.

**PCIe** matters less than you would think. Loading a model is limited by the SSD, and during generation little data
crosses the bus. llama.cpp does stream RAM-resident weights to the GPU for big prompt batches, where a narrow link (some
laptops run PCIe 3.0 ×8) shows up as slower prefill. `c3060 detect` prints the link.

## How a profile is chosen

`c3060 detect` reads the GPU name and VRAM from `nvidia-smi` and the machine name from the firmware:

1. A laptop GPU in a Legion 5 Gen 6 or Gen 7 with an RTX 3060 → `legion5-gen6-rtx3060` / `legion5-gen7-rtx3060`
2. Any other laptop GPU → `rtx3060-laptop-6gb`, or `rtx3060-8gb` if it has 8 GB or more
3. A desktop "RTX 3060 Ti" → `rtx3060ti-8gb`
4. Other desktop GPUs by VRAM: 11 GB or more → `rtx3060-12gb`, 7.5 GB or more → `rtx3060-8gb`, otherwise the 6 GB profile

Override it whenever you like with `c3060 settings set C3_HW_PROFILE=<id>`. `c3060 detect --print` shows what was
detected without saving anything.

## Other NVIDIA GPUs

Nothing in config-3060 is tied to the 3060 except the default choices. Other cards get the profile closest in VRAM.
`detect` adds "(not an RTX 3060: speed estimates will be off)", because the estimates use the profile's bandwidth.

| Card | Works with | Notes |
|---|---|---|
| RTX 2060 6 GB, RTX 3050 6 GB, RTX 4050 6 GB (laptops) | the 6 GB profiles | Turing (2060) is supported by the CUDA builds; check speed with `bench` |
| RTX 3050 8 GB, RTX 3070 / 3070 Ti 8 GB, RTX 4060 / 4060 Ti 8 GB | `rtx3060-8gb` or `rtx3060ti-8gb` | Use `calc --gpu-bw <GB/s>` for a matching estimate |
| RTX 2060 12 GB, RTX 4070 12 GB, RTX 3080 12 GB | `rtx3060-12gb` | The 12 GB catalog choices apply |
| 4 GB cards | not targeted | Small models run, but no slug is tuned for them |

Estimates for any card: `c3060 calc --all --vram-mib 8192 --gpu-bw 272`, for example.

## Hardware profile files

Profiles live in [`profiles/hardware/`](../profiles/hardware/). Each one sets:

| Key | Meaning |
|---|---|
| `C3_HW_VRAM_MIB`, `C3_HW_GPU_BW_GBPS` | VRAM and bandwidth, used by `list`, `calc` and the estimates |
| `C3_HW_RAM_TYPE`, `C3_HW_RAM_BW_GBPS`, `C3_HW_RAM_GB` | Assumed system RAM (the detected size is used for filtering) |
| `C3_HW_CUDA_OVERHEAD_MIB` | VRAM the CUDA context itself takes (~320 MiB) |
| `C3_HW_OTHER_VRAM_MIB` | VRAM assumed taken by a desktop and monitor (0 on laptops in Hybrid mode, 400 on desktops) |
| `C3_DEFAULT_SLUG` | What `launch` starts without a slug |
| `C3_SLEEP_IDLE_SECONDS` | Unload after N idle seconds (1800 on laptops, never on desktops) |
| `LLAMA_ARG_FIT_TARGET`, `LLAMA_ARG_UBATCH` | The VRAM margin `--fit` keeps, and the micro-batch size |

What `detect` measured goes into `hardware.env` in your config folder (`C3_DETECTED_*`), together with a few
machine-specific settings: the prompt-cache size based on RAM, a larger fit margin when the RTX GPU drives a display,
and the P-core thread count on Intel hybrid CPUs under Windows. `c3060 config` shows them with their source.

## Laptop power, briefly

A laptop GPU's speed depends on its power limit, which depends on the laptop's power mode and on whether it is plugged
in. `c3060 detect` shows the current and maximum limit, and `c3060 status` shows live power draw and temperature. For
the Legion specifics (Fn+Q, Dynamic Boost, Hybrid mode) see [LEGION5.md](LEGION5.md).
