# Windows (native)

config-3060 runs on Windows without WSL and without Docker. `c3060.cmd` and `c3060.ps1` drive the official llama.cpp
CUDA build for Windows, with the same commands, catalog and settings as the Linux version.

> The PowerShell port is new. CI checks that it parses and that its commands run on GitHub's Windows machines,
> but it has not run a model on a real RTX 3060 yet. If something breaks, `.\c3060.cmd report` writes a file
> you can attach to an issue.

## Requirements

| | |
|---|---|
| Windows | 10 (21H2 or later) or 11, 64-bit |
| NVIDIA driver | 551.61 or newer for the default CUDA 12.4 build. The installer reads `nvidia-smi` and refuses a driver that is too old |
| PowerShell | The built-in Windows PowerShell 5.1 is enough. PowerShell 7 works too |
| Disk | ~0.8 GB to download llama.cpp (~1.5 GB unpacked), plus the models |
| Optional | Python 3 for `calc` and the estimate in `show` (`winget install Python.Python.3.12`). `verify` and `bench` do not need it |
| Optional | Docker Desktop, only for `--docker` launches and `webui` |

Update the driver with the NVIDIA App or GeForce Experience, or from nvidia.com. On a Legion, Lenovo Vantage also
offers driver updates.

## Install

```powershell
git clone https://github.com/andikaprasetyaaa/config-3060.git
cd config-3060
.\c3060.cmd setup
```

Without git, download the [ZIP](https://github.com/andikaprasetyaaa/config-3060/archive/refs/heads/main.zip),
right-click it → Properties → **Unblock** → OK, and then extract it. Keep the folder out of OneDrive-synced folders.

### `c3060.cmd` or `c3060.ps1`?

Both run the same code. `c3060.cmd` starts PowerShell with `-ExecutionPolicy Bypass` for that one process, so it
works everywhere, from PowerShell or from Command Prompt. To run `.\c3060.ps1` directly, your execution policy has to
allow local scripts, for example:

```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
Get-ChildItem -Recurse | Unblock-File      # only needed for a ZIP download
```

### What `install` does

`.\c3060.cmd install` (also offered by `setup`):

1. checks that the driver supports CUDA 12.4;
2. downloads `llama-b12977-bin-win-cuda-12.4-x64.zip` and `cudart-llama-bin-win-cuda-12.4-x64.zip` from the llama.cpp
   GitHub release;
3. unpacks both into `%LOCALAPPDATA%\config-3060\llama.cpp\b12977-cuda12\`, with the CUDA runtime DLLs next to
   `llama-server.exe`;
4. records that folder in `current.txt` and prints what `llama-server --version` says about your GPU.

Options: `--force` reinstalls, and `--cuda 13` picks the CUDA 13 build, which needs a newer driver. To use your own
build of llama.cpp instead:

```powershell
.\c3060.cmd settings set C3_LLAMA_SERVER=C:\tools\llama.cpp\llama-server.exe
```

## Run

```powershell
.\c3060.cmd launch                    # the default for this machine
.\c3060.cmd launch gemma-4-e4b/qat    # a specific slug
.\c3060.cmd status
.\c3060.cmd verify
.\c3060.cmd stop
```

llama-server runs hidden in the background, with its output going to `.run\p8060.log`. Closing the terminal does not
stop it; `.\c3060.cmd stop` does. `.\c3060.cmd logs -f` follows the log.

## Sysmem Fallback

Since driver 536.40, Windows can **silently spill GPU memory into system RAM** when VRAM runs out. For games
that is a safety net. For llama.cpp it is a trap: a model that does not fit still "works", but generation drops to a
fraction of its speed because the GPU reads over PCIe, and `--fit` cannot see it happening.

Turn it off for llama-server only:

1. Open **NVIDIA Control Panel** → **Manage 3D settings** → **Program settings**.
2. **Add** → browse to `%LOCALAPPDATA%\config-3060\llama.cpp\b12977-cuda12\llama-server.exe`.
3. Set **CUDA – Sysmem Fallback Policy** to **Prefer No Sysmem Fallback** → **Apply**.

Now a model that does not fit fails with a clear out-of-memory error. `--fit` keeps that from happening, by putting
layers or experts in RAM on purpose, where the CPU handles them efficiently.

## Windows Defender

Defender scans each model file the first time it is read, which can add a long pause to the first launch of a big
model. Excluding the model folder is optional. It trades that scan for speed, so only do it if you trust what you
download (config-3060 checks every file's SHA-256 against the pinned value):

```powershell
# admin PowerShell
Add-MpPreference -ExclusionPath "$env:LOCALAPPDATA\config-3060\models"
# undo
Remove-MpPreference -ExclusionPath "$env:LOCALAPPDATA\config-3060\models"
```

`.\c3060.cmd tune --apply` offers the same thing, from an admin PowerShell, after asking.

## Firewall and LAN access

By default the server listens on `127.0.0.1`, so only this PC can reach it and Windows Firewall stays silent. To use it
from a phone or another computer:

```powershell
.\c3060.cmd settings set C3_BIND=0.0.0.0 LLAMA_API_KEY=pick-a-long-random-string
.\c3060.cmd stop; .\c3060.cmd launch
```

Windows asks once whether `llama-server.exe` may accept connections. Allow it on **private** networks only. Clients
then send `Authorization: Bearer <your key>`. More in [INTEGRATIONS.md](INTEGRATIONS.md#lan-access).

## Start at logon (optional)

Task Scheduler can start a model when you log in:

```powershell
$dir = (Get-Location).Path
$action  = New-ScheduledTaskAction -Execute "$dir\c3060.cmd" -Argument "launch -y" -WorkingDirectory $dir
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
Register-ScheduledTask -TaskName "config-3060" -Action $action -Trigger $trigger -Description "Start the local LLM server"
# remove it again
Unregister-ScheduledTask -TaskName "config-3060" -Confirm:$false
```

Laptop profiles unload the model after 30 idle minutes, so a server started at logon does not hold the VRAM all day.

## Docker on Windows

Docker Desktop with the WSL2 backend can use the GPU. `.\c3060.cmd launch --docker` then runs the official llama.cpp
image instead of the native build, and `.\c3060.cmd webui` starts Open WebUI. Both are optional. The native build
is faster to start, uses less RAM, and needs no Docker.

## Settings and paths

| What | Where |
|---|---|
| Your settings | `%APPDATA%\config-3060\settings.env` (`.\c3060.cmd settings path`) |
| Detected hardware | `%APPDATA%\config-3060\hardware.env` |
| Models | `%LOCALAPPDATA%\config-3060\models\` (change with `C3_MODEL_DIR`) |
| llama.cpp | `%LOCALAPPDATA%\config-3060\llama.cpp\` |
| Logs, server state | `.run\` in the config-3060 folder |

The `C3_CONFIG_DIR`, `C3_DATA_DIR` and `C3_MODEL_DIR` environment variables move these, which is handy for a second
installation or a portable setup.

## Uninstall

```powershell
.\c3060.cmd stop --all
Remove-Item -Recurse -Force "$env:LOCALAPPDATA\config-3060", "$env:APPDATA\config-3060"
```

Then delete the config-3060 folder. If you added them, remove the scheduled task, the Defender exclusion and the NVIDIA
Control Panel program entry too.

## Windows-specific problems

| Symptom | Fix |
|---|---|
| `running scripts is disabled on this system` | Use `.\c3060.cmd`, or see the execution policy note above |
| `nvidia-smi` not found | Install or repair the NVIDIA driver. `nvidia-smi.exe` lives in `C:\Windows\System32` |
| Generation suddenly very slow, GPU memory "full" | Sysmem Fallback is on and the model spilled into RAM. See [above](#sysmem-fallback) |
| First launch of a big model takes minutes | Defender is scanning the file. Wait once, or exclude the model folder |
| `Expand-Archive` fails during install | Not enough disk space, or a ZIP damaged by a proxy. Run `install --force` |
| Port already in use | Another program, or a server you started earlier: `.\c3060.cmd status`, then `stop`, or use `--port 8070` |

More in [TROUBLESHOOTING.md](TROUBLESHOOTING.md).
