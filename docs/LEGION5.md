# Lenovo Legion 5 with an RTX 3060

The Legion 5 and Legion 5 Pro from 2021 (Gen 6) and 2022 (Gen 7) are the machines config-3060 was built for. They
pair a 6 GB RTX 3060 Laptop GPU with 16 GB of RAM in most configurations. This page explains how config-3060 treats
them, and the laptop settings that decide how fast a model runs.

> Nothing here has been measured on a Legion yet (see the status note in the [README](../README.md)). The
> settings follow from the hardware specifications and llama.cpp's behaviour. If you own one, `./c3060 bench`
> in each power mode would be the most useful data this project could get.

## Which Legion do you have?

You do not need to know: `./c3060 detect` reads the model name from the firmware and picks the profile. For the
curious, the generation is in the machine-type name:

| Generation | Year | Names (15" Legion 5 / 16" Legion 5 Pro / 17") | CPU | RAM | Profile |
|---|---|---|---|---|---|
| **Gen 6** | 2021 | `15ACH6H`, `15ACH6`, `16ACH6H`, `17ACH6H` (AMD) · `15ITH6H`, `15ITH6`, `16ITH6H`, `17ITH6H` (Intel) | Ryzen 5000H / Core 11th-gen H | DDR4-3200 | `legion5-gen6-rtx3060` |
| **Gen 7** | 2022 | `15ARH7H`, `15ARH7`, `16ARH7H` (AMD) · `15IAH7H`, `15IAH7`, `16IAH7H` (Intel) | Ryzen 6000H / Core 12th-gen H | DDR5-4800 | `legion5-gen7-rtx3060` |
| Gen 8 and later | 2023+ | `…APH8`, `…IRH8`, `…IRX9`, … | | | These ship RTX 40-series GPUs. They get a generic profile by VRAM |

Machines sold in China under the 拯救者 name (for example `Legion R7000P2021H` or `Legion Y9000P 2022`) are
recognised by the model year in the name: 2021 is Gen 6 and 2022 is Gen 7.

To see the name yourself:

- **Windows** (PowerShell): `(Get-CimInstance Win32_ComputerSystemProduct).Version`
- **Linux:** `cat /sys/class/dmi/id/product_version`
- **The sticker** under the laptop shows the machine type ("MTM"), which is a different code such as `82JW`.

If detection gets it wrong, or reports a generic laptop, set the profile yourself. Detection then still runs,
but your choice wins:

```bash
./c3060 settings set C3_HW_PROFILE=legion5-gen6-rtx3060    # or legion5-gen7-rtx3060
```

## What the Legion profiles change

Both profiles use identical llama.cpp settings. They differ only in the RAM bandwidth used by the speed
estimates.

| Setting | Value | Why |
|---|---|---|
| `LLAMA_ARG_FIT_TARGET` | 512 MiB (768 if the RTX GPU drives a display) | `--fit` keeps this much VRAM free. The stock 1024 MiB wastes 9% of a 6 GB card. In Hybrid mode nothing else uses the GPU, so 512 MiB is enough |
| `LLAMA_ARG_UBATCH` | 512 | The default. Slugs that are tight on 6 GB lower it (`qwen3.5-9b/iq4xs` uses 256) |
| `C3_SLEEP_IDLE_SECONDS` | 1800 | After 30 idle minutes the model is unloaded and the VRAM is free for a game. The next request reloads it |
| `C3_DEFAULT_SLUG` | `qwen3.5-4b/q6k` | The best all-round model that sits entirely in 6 GB with 64K of context |
| `LLAMA_ARG_CACHE_RAM` | 1024 MiB with 16 GB of RAM | Set by `detect`: the prompt cache in system RAM, raised to 4096 / 8192 MiB with 32 / 64 GB |
| `LLAMA_ARG_THREADS` | P-cores only (Intel Gen 7, Windows) | Set by `detect` on 12th-gen Intel. On Linux llama.cpp already prefers P-cores |

`./c3060 config` shows the merged result and where each value comes from.

## Hybrid mode vs dGPU mode

The Legion 5 Gen 6 and Gen 7 have a **MUX switch**. It decides which GPU drives the laptop screen:

- **Hybrid mode on** (Optimus). The integrated GPU runs the screen and the RTX 3060 only computes. **This is
  the mode you want for LLMs**: all 6 GB are available, and nothing else competes with the model.
- **Hybrid mode off** (dGPU only). The RTX 3060 drives the screen. The desktop, the browser and video playback
  then take VRAM, typically a few hundred MiB and more with many browser tabs. Games like this mode, but your
  context size does not.

The switch is in **Lenovo Vantage** (Legion Space on newer models) under GPU Working Mode or Hybrid Mode, or in
the BIOS. A change needs a restart. Fn+Q does **not** change it.

CUDA programs such as llama-server always run on the RTX GPU, in either mode. On Linux there is no need for
`prime-run` or `__NV_PRIME_RENDER_OFFLOAD`; those only matter for OpenGL and Vulkan programs.

An **external monitor** can put the RTX GPU back on display duty even in Hybrid mode, because on many Legion
models the rear HDMI port is wired to the RTX GPU. `./c3060 detect` tells you when the RTX GPU drives a display
("drives a display" / `C3_DETECTED_DISPLAY=Enabled`). In that case it raises the fit margin to 768 MiB.

## Power modes (Fn+Q)

Fn+Q cycles through the power modes. The LED in the power button shows the current one:

| Mode | LED | What it means for LLMs |
|---|---|---|
| Quiet | blue | Low GPU power limit and quiet fans. Fine for small models such as `gemma-4-e2b/q4kxl`; noticeably slower prompt processing |
| Balanced | white | A good default. Generation (decode) is limited by memory bandwidth rather than power, so it often loses less than you would expect |
| Performance | red | The highest power limits and loud fans. Best for long prompts (prefill is compute-bound), MoE models and benchmarks |
| Custom | purple (some models, set in Vantage) | Your own limits |

**On battery** the GPU power limit drops hard, whatever the mode. Expect large models to slow down a lot, and use
`gemma-4-e2b/q4kxl` (the `battery` pick) if you have to run unplugged.

Where config-3060 sees the mode:

- **Windows:** `detect` and `tune` read it from Lenovo's WMI interface (`LENOVO_GAMEZONE_DATA`). Change it with Fn+Q.
- **Linux:** the kernel exposes it as `/sys/firmware/acpi/platform_profile` (`low-power` = Quiet,
  `balanced`, `performance`). On these models Fn+Q usually works on Linux too. `./c3060 tune --apply` can set
  `performance` for you, through `powerprofilesctl` or directly, after asking.

## Dynamic Boost and the GPU power limit

The RTX 3060 Laptop GPU has a base power limit that differs between models. **Dynamic Boost** lets the system
move extra watts from the CPU to the GPU when the GPU is the busy one, which is exactly the case for LLM
inference.

- **Windows:** handled by the NVIDIA driver and Lenovo's driver package ("NVIDIA Platform Controllers and
  Framework"). Keep both up to date through Lenovo Vantage or Lenovo's support site.
- **Linux:** handled by the `nvidia-powerd` service, which ships with the NVIDIA driver. `./c3060 tune` warns if it
  is not running. `--apply` runs `sudo systemctl enable --now nvidia-powerd` after asking.

`./c3060 detect` shows the current and the maximum power limit that the driver reports. You can see them too with
`nvidia-smi -q -d POWER`.

## Heat

Laptop GPUs slow themselves down when they get hot. A long prompt keeps the GPU at full load, while generation
is lighter. To keep the clocks up:

- keep the vents at the back and sides clear, and raise the rear of the laptop (a stand helps more than a cooling pad);
- clean the fans if the laptop is a few years old;
- use Performance mode for long jobs: the fans spin up sooner;
- watch it with `./c3060 status` (temperature, power draw and clock) or `nvidia-smi -l 1`.

## RAM: dual channel and upgrades

Every Legion 5 has two SO-DIMM slots. RAM bandwidth matters whenever part of a model lives in system RAM: the MoE
experts of `gpt-oss-20b`, `lfm2.5-24b-a2b` and `qwen3.6-35b-a3b`, or layers that `--fit` could not place on the GPU.

- **Dual channel** (both slots filled) doubles the bandwidth of one module. Some configurations shipped with a single
  module. `./c3060 detect` counts the modules and warns about single channel. Adding a matching second module is the
  cheapest speed-up there is for MoE models.
- **Gen 6** uses DDR4-3200 (51.2 GB/s in dual channel) and **Gen 7** uses DDR5-4800 (76.8 GB/s). That is why the same
  MoE slug has a higher speed estimate on Gen 7.
- **16 → 32 GB** (2 × 16 GB) opens `qwen3.6-35b-a3b/ud-q4kxl` and `lfm2.5-24b-a2b/q4km`. It also lets the big MoE slugs
  run next to a browser without swapping, and `detect` raises the prompt cache. Check
  [Lenovo PSREF](https://psref.lenovo.com/) for your machine type's maximum, buy a matched pair of the speed your
  generation uses, and run `./c3060 detect` again after the upgrade.

## Storage

Most Legion 5 models have a second M.2 slot. Put the models there if your system drive is small:

```bash
./c3060 settings set C3_MODEL_DIR=/mnt/data/llm-models        # Linux
.\c3060.cmd settings set C3_MODEL_DIR=D:\llm-models           # Windows
```

Loading speed depends on the SSD, so keep models off USB drives and network shares.

## Battery care when it is always plugged in

If the laptop lives on the charger as a model server, keep the battery at a partial charge:

- **Windows:** Lenovo Vantage → Power → **Battery Conservation Mode**.
- **Linux:** `echo 1 | sudo tee /sys/bus/platform/drivers/ideapad_acpi/VPC2004:00/conservation_mode`
  (needs the `ideapad_laptop` module; `0` turns it off).

## Linux on a Legion 5

- A recent kernel (6.x) supports the power modes (`platform_profile`), the keyboard and battery conservation for
  these models through the in-kernel `ideapad_laptop` driver.
- Install the NVIDIA driver from your distribution (see [LINUX.md](LINUX.md)). Keep Hybrid mode on. The integrated GPU
  runs the desktop, and CUDA uses the RTX GPU directly.
- For fan curves and other Legion-specific controls, the community project
  [LenovoLegionLinux](https://github.com/johnfanv2/LenovoLegionLinux) is the reference. config-3060 does not need it.

## Windows on a Legion 5

- **Lenovo Vantage:** Hybrid mode, thermal mode, battery conservation, driver updates.
- **NVIDIA Control Panel:** set *CUDA – Sysmem Fallback Policy* to *Prefer No Sysmem Fallback* for `llama-server.exe`.
  [WINDOWS.md](WINDOWS.md#sysmem-fallback) explains why.
- **Windows power mode:** Settings → System → Power → *Best performance* while plugged in.
- `.\c3060.cmd tune` checks the charger, the Lenovo power mode, Hybrid mode, VRAM used by other programs and Defender.

## Picking a model on a Legion 5

| If you want… | Gen 6 (DDR4) | Gen 7 (DDR5) |
|---|---|---|
| The default, fully on the GPU | `qwen3.5-4b/q6k`: 64K, est. 44–64 tok/s | same |
| More knowledge, still on the GPU | `qwen3.5-9b/iq4xs`: 24K, est. 34–50 tok/s | same |
| Long documents | `gemma-4-e4b/qat`: 128K, est. 58–85 tok/s | same |
| The biggest model 16 GB allows | `qwen3.6-35b-a3b/ud-iq3xxs`: est. 35–53 tok/s | est. 41–63 tok/s |
| Pure speed | `lfm2.5-8b-a1b/q4km`: est. 93–141 tok/s | est. 101–154 tok/s |

Models that live entirely on the GPU run the same on both generations. The MoE models with experts in RAM gain
from Gen 7's faster memory. The full list for both profiles is in [MODELS.md](MODELS.md).

## Before you benchmark

1. Plug in the charger and choose Performance (red) with Fn+Q.
2. Turn Hybrid mode on, and leave nothing attached to the HDMI port.
3. Close browsers, launchers and overlays. `./c3060 status` should show only a few MiB in use before the model loads.
4. Run `./c3060 tune` and fix what it lists.
5. `./c3060 launch <slug>` → `./c3060 bench --notes "Performance, Hybrid"`, then add the row to [BENCHMARKS.md](../BENCHMARKS.md).
