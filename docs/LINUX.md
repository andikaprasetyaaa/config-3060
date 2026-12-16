# Linux

On Linux config-3060 runs llama.cpp either natively, using the official prebuilt CUDA binaries (recommended: nothing to
install system-wide), or in Docker with the official llama.cpp image. Both read the same settings.

## Requirements

| | |
|---|---|
| Distribution | x86-64 with glibc: Ubuntu 22.04+, Debian 12+, Fedora 39+, Arch, openSUSE, Pop!_OS, Mint 21+ … |
| NVIDIA driver | 550 or newer (570+ recommended): `nvidia-smi` must work |
| Tools | `bash`, `curl`, `tar`, `awk`, `sed` (all standard) |
| Optional | `python3` (3.8+) for `verify`, `bench`, `calc`; Docker + NVIDIA Container Toolkit for the Docker engine |

The scripts are POSIX-friendly bash and also run under bash 3.2, so nothing exotic is needed.

## 1. The NVIDIA driver

Use your distribution's packaged driver. Avoid NVIDIA's `.run` installer: package updates handle kernel upgrades for you.

| Distribution | Install |
|---|---|
| Ubuntu / Pop!_OS / Mint | `sudo ubuntu-drivers install` (or `sudo apt install nvidia-driver-570`), then reboot |
| Debian | Enable `contrib non-free non-free-firmware`, then `sudo apt install nvidia-driver firmware-misc-nonfree` |
| Fedora | Enable RPM Fusion, then `sudo dnf install akmod-nvidia xorg-x11-drv-nvidia-cuda`, and wait for the module to build before rebooting |
| Arch / EndeavourOS | `sudo pacman -S nvidia-open nvidia-utils` (the open kernel modules support every RTX 30 GPU) |
| openSUSE | `sudo zypper install openSUSE-repos-NVIDIA && sudo zypper install nvidia-open-driver-G06-signed-kmp-default nvidia-compute-utils-G06` |

With **Secure Boot** on, the driver module has to be signed. Ubuntu and Fedora ask you to enroll a key (MOK) on the
next boot, so follow the blue screen. Afterwards:

```bash
nvidia-smi          # shows the GPU, the driver and "CUDA Version: 12.x" in the header
```

On a laptop, keep **Hybrid mode** on (see [LEGION5.md](LEGION5.md#hybrid-mode-vs-dgpu-mode)). The integrated GPU runs
the desktop and llama.cpp uses the RTX GPU through CUDA directly, without `prime-run`.

## 2. config-3060

```bash
git clone https://github.com/andikaprasetyaaa/config-3060.git && cd config-3060
./c3060 setup
```

### The native engine (recommended)

`./c3060 install` downloads two archives from the llama.cpp b12977 release:
`llama-b12977-bin-ubuntu-cuda-12.8-x64.tar.gz` (the binaries) and `cudart-llama-b12977-bin-ubuntu-cuda-12.8-x64.tar.gz`
(the CUDA runtime and cuBLAS). It unpacks both into `~/.local/share/config-3060/llama.cpp/b12977-cuda12/` and points
`current` at it. The launcher sets `LD_LIBRARY_PATH` to that folder only for llama-server, so the CUDA libraries never
clash with anything else on the system.

- `--cuda 13` installs the CUDA 13 build instead, which needs a driver that reports CUDA 13.
- `--force` reinstalls.
- The binaries are built on Ubuntu and need a reasonably recent glibc. On an old distribution (from 2020 or earlier),
  use Docker or set your own build: `./c3060 settings set C3_LLAMA_SERVER=/path/to/llama-server`.

### The Docker engine

Install Docker Engine (or Podman with its Docker-compatible CLI) and the **NVIDIA Container Toolkit**. On
Ubuntu or Debian:

```bash
curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey \
  | sudo gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
curl -s -L https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list \
  | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' \
  | sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list
sudo apt-get update && sudo apt-get install -y nvidia-container-toolkit
sudo nvidia-ctk runtime configure --runtime=docker
sudo systemctl restart docker
sudo usermod -aG docker "$USER"          # then log out and back in
docker run --rm --gpus all ubuntu nvidia-smi    # must print your GPU
```

Other distributions: see NVIDIA's
[installation guide](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html).

Then `./c3060 launch --docker`, or make Docker the default with `./c3060 settings set C3_ENGINE=docker`. The image is
`ghcr.io/ggml-org/llama.cpp:server-cuda12-v1.1.1`, built with CUDA 12.8. With an older 12.x driver the launcher
sets `NVIDIA_DISABLE_REQUIRE=true` so the container still starts (CUDA minor-version compatibility). Models are
mounted read-only. Every server is its own Compose project (`config3060-p<port>`), so `docker ps` shows what runs.

## Start at boot (systemd user service)

```ini
# ~/.config/systemd/user/config-3060.service
[Unit]
Description=config-3060 local LLM server
After=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=%h/config-3060
ExecStart=%h/config-3060/c3060 launch -y --no-wait
ExecStop=%h/config-3060/c3060 stop --all
TimeoutStartSec=infinity

[Install]
WantedBy=default.target
```

```bash
systemctl --user daemon-reload
systemctl --user enable --now config-3060
loginctl enable-linger "$USER"     # start at boot, before you log in
journalctl --user -u config-3060   # the launcher's output; the server log is ./c3060 logs
```

Change the path if you cloned the repo somewhere other than `~/config-3060`. With the Docker engine you can instead set
`C3_RESTART=unless-stopped`, and Docker restarts the container itself.

## Desktop cards

- **Persistence mode** keeps the driver loaded between runs, so every launch starts faster. `./c3060 tune` offers
  `sudo nvidia-smi -pm 1`, which lasts until reboot.
- **Power cap:** decode is limited by memory bandwidth, so a lower power limit costs little generation speed and runs
  cooler and quieter. For example `sudo nvidia-smi -pl 130` on a 170 W RTX 3060 12 GB. It resets at reboot. Measure
  with `./c3060 bench` before and after.
- A monitor on the card uses VRAM. The desktop profiles keep a 768 MiB margin for that. If your monitor is on the
  integrated GPU instead, `./c3060 settings set LLAMA_ARG_FIT_TARGET=512`.

## Laptops

`./c3060 tune` checks the charger, the power profile (`/sys/firmware/acpi/platform_profile` or
`powerprofilesctl`), `nvidia-powerd` (Dynamic Boost), whether the RTX GPU drives a display, and swap. Each item
comes with the command that fixes it and the command that undoes it. `--apply` runs the fixes one by one, asking first.
Legion specifics are in [LEGION5.md](LEGION5.md).

## Paths

| What | Where | Override |
|---|---|---|
| Your settings, detected hardware | `~/.config/config-3060/` (`$XDG_CONFIG_HOME`) | `C3_CONFIG_DIR` |
| Models, llama.cpp | `~/.local/share/config-3060/` (`$XDG_DATA_HOME`) | `C3_DATA_DIR`, `C3_MODEL_DIR` |
| GGUF header cache for `calc` | `~/.cache/config-3060/` | |
| Logs, server state, bench results, reports | `.run/` in the repo | |

## Uninstall

```bash
./c3060 stop --all
rm -rf ~/.config/config-3060 ~/.local/share/config-3060 ~/.cache/config-3060
docker rmi ghcr.io/ggml-org/llama.cpp:server-cuda12-v1.1.1 2>/dev/null   # if you used Docker
```

Then delete the repo folder, and the systemd unit if you created one.
