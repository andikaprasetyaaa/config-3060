# WSL2 (Linux on Windows)

The Linux version of config-3060 runs unchanged inside WSL2, with full CUDA access to the RTX 3060. Choose WSL2 if you
prefer Linux tools or Docker. If all you want is a model server on Windows, the [native Windows](WINDOWS.md) version is
simpler: no memory limits, and no second operating system to update.

## 1. Install WSL2 and Ubuntu

In an **admin** PowerShell:

```powershell
wsl --install -d Ubuntu-24.04
```

Reboot when asked, open "Ubuntu" from the Start menu, and create your Linux user. Check that it is WSL **2**:

```powershell
wsl -l -v          # VERSION must be 2; if it is 1: wsl --set-version Ubuntu-24.04 2
wsl --update       # a current WSL kernel
```

## 2. The GPU: install nothing inside WSL

The **Windows** NVIDIA driver provides CUDA to WSL2. Do **not** install an NVIDIA driver inside Ubuntu. That would
break GPU access. Inside WSL:

```bash
nvidia-smi        # works out of the box (it lives in /usr/lib/wsl/lib)
```

If it fails, update the Windows driver (551.61 or newer), run `wsl --shutdown` in PowerShell, and open Ubuntu again.

## 3. Give WSL enough memory

By default WSL2 may use only **half** of your RAM, which means 8 GB on a 16 GB laptop. That is fine for models that live on
the GPU, but too little for the MoE slugs that keep experts in RAM (`gpt-oss-20b`, `lfm2.5-24b-a2b`, `qwen3.6-35b-a3b`).
`./c3060 detect` warns when WSL sees much less RAM than Windows has.

Create or edit `%UserProfile%\.wslconfig` in Windows:

```ini
[wsl2]
memory=12GB      # 16 GB laptop: 12 GB for WSL, 4 GB for Windows; with 32 GB use 24GB
swap=8GB
```

Apply it with `wsl --shutdown` (in PowerShell), then reopen Ubuntu. Close big Windows apps (browsers) when you run a
large MoE model, because Windows needs its share too.

## 4. config-3060 inside WSL

Clone into the **Linux** filesystem (your home folder), not into `/mnt/c/...`:

```bash
cd ~
git clone https://github.com/andikaprasetyaaa/config-3060.git && cd config-3060
./c3060 setup
```

Files under `/mnt/c` go through a slow network-style bridge (9P). Loading a 5 GB model from there takes much longer,
and memory-mapping it is slow. The default model folder, `~/.local/share/config-3060/models`, is already on the Linux
side. `./c3060 tune` warns if `C3_MODEL_DIR` points at `/mnt/...`.

Detection still recognises a Legion inside WSL. It asks Windows for the model name (through `powershell.exe`), so
leave WSL's Windows interop enabled (the default).

## 5. Reaching the server

- **From Windows:** http://localhost:8060 works. WSL forwards `localhost` to Linux.
- **From other devices on your network:** with the default NAT networking, Windows does not forward LAN traffic into WSL.
  On Windows 11, mirrored networking is the simplest fix:

  ```ini
  # %UserProfile%\.wslconfig
  [wsl2]
  networkingMode=mirrored
  ```

  Then `./c3060 settings set C3_BIND=0.0.0.0 LLAMA_API_KEY=<long random string>`, relaunch, and allow the port in
  Windows Firewall. See [INTEGRATIONS.md](INTEGRATIONS.md#lan-access).

## 6. Docker inside WSL (optional)

Two options, both with GPU support:

- **Docker Desktop** for Windows, with *Settings → Resources → WSL integration* enabled for your Ubuntu. `docker` then
  works inside WSL, and `./c3060 launch --docker` and `./c3060 webui` use it.
- **Docker Engine inside Ubuntu**, plus the NVIDIA Container Toolkit, exactly as on [Linux](LINUX.md#the-docker-engine).

The native engine (`./c3060 install`) needs neither.

## 7. Autostart (optional)

Recent WSL versions can run systemd. Add this to `/etc/wsl.conf` inside Ubuntu:

```ini
[boot]
systemd=true
```

Then `wsl --shutdown`, reopen Ubuntu, and use the user service from [LINUX.md](LINUX.md#start-at-boot-systemd-user-service).
WSL itself only starts when something opens it, for example a terminal or a scheduled `wsl.exe -d Ubuntu-24.04 --exec true`.

## Power and laptop settings

Power modes (Fn+Q), Hybrid mode, Dynamic Boost and the charger are **Windows** settings. Set them on the Windows side
([LEGION5.md](LEGION5.md)). Inside WSL, `./c3060 tune` checks the memory limit and where the models live.

## WSL-specific problems

| Symptom | Fix |
|---|---|
| `nvidia-smi: command not found` or no GPU | Update the Windows NVIDIA driver, `wsl --update`, `wsl --shutdown`. Never install a Linux driver inside WSL |
| MoE model gets killed, or the system freezes | WSL ran out of memory: raise `memory=` in `.wslconfig`, add `swap=`, close Windows apps |
| Model loads very slowly | It is under `/mnt/c`: move it to the Linux side (`C3_MODEL_DIR=~/models`) |
| Windows browser cannot open `localhost:8060` | Check that the server is ready (`./c3060 status`). If `localhostForwarding=false` is set in `.wslconfig`, remove it |
| Clock drift breaks downloads (TLS errors) after sleep | `sudo hwclock -s`, or `wsl --shutdown` |
