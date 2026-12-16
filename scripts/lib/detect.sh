# shellcheck shell=bash
# =============================================================================
# c3060 detect — find out what this machine is and pick a hardware profile.
#
# Reads only things any user can read: DMI strings in /sys, nvidia-smi,
# /proc, udev properties, power-supply state. Never reads serial numbers.
# Under WSL2 it asks Windows (powershell.exe) for the laptop model and RAM.
# Writes <config>/hardware.env, which `c3060 launch` merges after the profile.
# =============================================================================

_det_read() { [ -r "$1" ] && tr -d '\0' < "$1" 2>/dev/null | head -c 200 | tr -d '\n'; }

_det_ps() { # run a PowerShell snippet on the Windows host (WSL2 only)
  c3_have powershell.exe || return 1
  if c3_have timeout; then
    timeout 25 powershell.exe -NoProfile -NonInteractive -Command "$1" 2>/dev/null | tr -d '\r'
  else
    powershell.exe -NoProfile -NonInteractive -Command "$1" 2>/dev/null | tr -d '\r'
  fi
}

c3_legion_gen() { # "<vendor> <product>" -> 6 | 7 | 8 | 9 | (empty)
  case $1 in *[Ll][Ee][Gg][Ii][Oo][Nn]*) ;; *) return 0;; esac
  case $1 in
    *ACH6*|*ITH6*) echo 6;;
    *ARH7*|*IAH7*) echo 7;;
    *APH8*|*IRH8*|*IRX8*|*ARX8*) echo 8;;
    *IRX9*|*AHP9*|*IAX9*|*IRH9*) echo 9;;
    # China-market names (Legion R7000P2021H, Legion Y9000P 2022 ...): the model year is the generation
    *[RrYy][0-9]000*2021*) echo 6;;
    *[RrYy][0-9]000*2022*) echo 7;;
    *[RrYy][0-9]000*2023*) echo 8;;
    *[RrYy][0-9]000*2024*) echo 9;;
  esac
}

_det_machine() {
  DET_VENDOR=; DET_PRODUCT=; DET_MTM=
  if [ "$DET_OS" = macos ]; then
    DET_VENDOR=Apple; DET_PRODUCT=$(sysctl -n hw.model 2>/dev/null); return
  fi
  if [ -r /sys/class/dmi/id/sys_vendor ]; then
    DET_VENDOR=$(_det_read /sys/class/dmi/id/sys_vendor)
    DET_PRODUCT=$(_det_read /sys/class/dmi/id/product_version)   # Lenovo: "Legion 5 15ACH6H"
    DET_MTM=$(_det_read /sys/class/dmi/id/product_name)          # Lenovo: machine type, e.g. 82JU
    case $DET_PRODUCT in ''|None|'Default string'|'To be filled'*|'System Version')
      DET_PRODUCT=$(_det_read /sys/class/dmi/id/product_family);;
    esac
  fi
  if [ "$DET_OS" = wsl ]; then
    local out
    out=$(_det_ps '$p = Get-CimInstance Win32_ComputerSystemProduct; "$($p.Vendor)|$($p.Version)|$($p.Name)"' | tail -n 1)
    if [ -n "$out" ]; then
      DET_VENDOR=${out%%|*}; out=${out#*|}
      DET_PRODUCT=${out%%|*}; DET_MTM=${out#*|}
    fi
  fi
}

_det_gpu() {
  DET_GPU=; DET_VRAM=; DET_VUSED=; DET_DRIVER=; DET_DISPLAY=; DET_PLIMIT=; DET_PMAX=; DET_PCIEGEN=; DET_PCIEW=; DET_CUDA=
  c3_have nvidia-smi || return 1
  local q
  q=$(nvidia-smi -i "${C3_GPU:-0}" --format=csv,noheader,nounits \
      --query-gpu=name,memory.total,memory.used,driver_version,display_active,power.limit,power.max_limit,pcie.link.gen.max,pcie.link.width.max \
      2>/dev/null | head -n 1)
  # a broken driver makes nvidia-smi print an error message instead of CSV
  local re='^[^,]+,[[:space:]]*[0-9]+[[:space:]]*,'
  [[ $q =~ $re ]] || return 1
  IFS=',' read -r DET_GPU DET_VRAM DET_VUSED DET_DRIVER DET_DISPLAY DET_PLIMIT DET_PMAX DET_PCIEGEN DET_PCIEW <<EOF
$q
EOF
  DET_GPU=$(c3_trim "$DET_GPU"); DET_VRAM=$(c3_trim "$DET_VRAM"); DET_VUSED=$(c3_trim "$DET_VUSED")
  DET_DRIVER=$(c3_trim "$DET_DRIVER"); DET_DISPLAY=$(c3_trim "$DET_DISPLAY")
  DET_PLIMIT=$(c3_trim "$DET_PLIMIT"); DET_PMAX=$(c3_trim "$DET_PMAX")
  DET_PCIEGEN=$(c3_trim "$DET_PCIEGEN"); DET_PCIEW=$(c3_trim "$DET_PCIEW")
  DET_CUDA=$(nvidia-smi 2>/dev/null | sed -n 's/.*CUDA Version: *\([0-9][0-9.]*\).*/\1/p' | head -n 1)
  return 0
}

_det_cpu() {
  DET_CPU=; DET_CORES=; DET_THREADS=; DET_PCORES=
  if [ "$DET_OS" = macos ]; then
    DET_CPU=$(sysctl -n machdep.cpu.brand_string 2>/dev/null)
    DET_CORES=$(sysctl -n hw.physicalcpu 2>/dev/null); DET_THREADS=$(sysctl -n hw.logicalcpu 2>/dev/null)
    return
  fi
  DET_CPU=$(sed -n 's/^model name[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo 2>/dev/null | head -n 1)
  DET_THREADS=$(getconf _NPROCESSORS_ONLN 2>/dev/null)
  if c3_have lscpu; then
    DET_CORES=$(lscpu -p=core,socket 2>/dev/null | grep -v '^#' | sort -u | wc -l | tr -d ' ')
  fi
  if [ -r /sys/devices/cpu_core/cpus ]; then
    # Intel hybrid (12th gen+): P-cores are listed here; llama.cpp itself
    # already prefers them on Linux, this is only for the report.
    local n
    n=$(tr ',' '\n' < /sys/devices/cpu_core/cpus | awk -F- '{ n += (NF == 2) ? $2 - $1 + 1 : 1 } END { print n }')
    DET_PCORES=$((n / 2))
  fi
}

_det_ram() {
  DET_RAM_MIB=; DET_DIMMS=; DET_RAM_TYPE=; DET_RAM_SPEED=; DET_HOST_RAM_MIB=
  if [ "$DET_OS" = macos ]; then
    DET_RAM_MIB=$(( $(sysctl -n hw.memsize 2>/dev/null || echo 0) / 1048576 )); return
  fi
  DET_RAM_MIB=$(awk '/^MemTotal:/ { printf "%d", $2 / 1024 }' /proc/meminfo 2>/dev/null)
  if [ "$DET_OS" = wsl ]; then
    local out
    out=$(_det_ps '$m = @(Get-CimInstance Win32_PhysicalMemory); $t = (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory; "$($m.Count)|$($m[0].SMBIOSMemoryType)|$($m[0].ConfiguredClockSpeed)|$([math]::Round($t / 1MB))"' | tail -n 1)
    if [ -n "$out" ]; then
      DET_DIMMS=${out%%|*}; out=${out#*|}
      case ${out%%|*} in 26) DET_RAM_TYPE=DDR4;; 34) DET_RAM_TYPE=DDR5;; esac; out=${out#*|}
      DET_RAM_SPEED=${out%%|*}; DET_HOST_RAM_MIB=${out#*|}
    fi
    return
  fi
  if c3_have udevadm; then
    # systemd's dmi_memory_id exposes the SMBIOS memory table to normal users
    local props
    props=$(udevadm info -q property -p /sys/devices/virtual/dmi/id 2>/dev/null)
    if echo "$props" | grep -q '^MEMORY_DEVICE_'; then
      DET_DIMMS=$(echo "$props" | grep -c '^MEMORY_DEVICE_[0-9]*_SIZE=[1-9]')
      DET_RAM_TYPE=$(echo "$props" | sed -n 's/^MEMORY_DEVICE_[0-9]*_TYPE=//p' | grep -iv unknown | head -n 1)
      DET_RAM_SPEED=$(echo "$props" | sed -n 's/^MEMORY_DEVICE_[0-9]*_CONFIGURED_SPEED_MTS=//p' | head -n 1)
      [ -n "$DET_RAM_SPEED" ] || DET_RAM_SPEED=$(echo "$props" | sed -n 's/^MEMORY_DEVICE_[0-9]*_SPEED_MTS=//p' | head -n 1)
    fi
  fi
}

_det_power() {
  DET_AC=; DET_PPROFILE=; DET_PCHOICES=; DET_POWERD=
  local d
  for d in /sys/class/power_supply/*; do
    [ -r "$d/type" ] || continue
    [ "$(cat "$d/type" 2>/dev/null)" = Mains ] && DET_AC=$(cat "$d/online" 2>/dev/null)
  done
  DET_PPROFILE=$(_det_read /sys/firmware/acpi/platform_profile)
  DET_PCHOICES=$(_det_read /sys/firmware/acpi/platform_profile_choices)
  if c3_have systemctl && systemctl list-unit-files nvidia-powerd.service 2>/dev/null | grep -q nvidia-powerd; then
    DET_POWERD=$(systemctl is-active nvidia-powerd 2>/dev/null)
  fi
}

_det_pick_profile() { # -> DET_PROFILE_ID, DET_PROFILE_WHY
  local gen vram=${DET_VRAM:-0}
  gen=$(c3_legion_gen "$DET_VENDOR $DET_PRODUCT")
  DET_LEGION_GEN=$gen
  if [ -z "$DET_GPU" ]; then
    DET_PROFILE_ID=rtx3060-laptop-6gb; DET_PROFILE_WHY="no NVIDIA GPU found; assuming a 6 GB laptop"
    return
  fi
  case $DET_GPU in
    *Laptop*)
      if { [ "$gen" = 6 ] || [ "$gen" = 7 ]; } && case $DET_GPU in *3060*) true;; *) false;; esac; then
        DET_PROFILE_ID=legion5-gen$gen-rtx3060; DET_PROFILE_WHY="Legion 5 Gen $gen with RTX 3060 Laptop"
      elif [ "$vram" -ge 7500 ]; then
        DET_PROFILE_ID=rtx3060-8gb; DET_PROFILE_WHY="laptop GPU with ${vram} MiB: using the 8 GB profile"
      else
        DET_PROFILE_ID=rtx3060-laptop-6gb; DET_PROFILE_WHY="laptop GPU with ${vram} MiB"
      fi;;
    *"3060 Ti"*)
      DET_PROFILE_ID=rtx3060ti-8gb; DET_PROFILE_WHY="desktop RTX 3060 Ti";;
    *)
      if [ "$vram" -ge 11000 ]; then DET_PROFILE_ID=rtx3060-12gb
      elif [ "$vram" -ge 7500 ]; then DET_PROFILE_ID=rtx3060-8gb
      else DET_PROFILE_ID=rtx3060-laptop-6gb
      fi
      DET_PROFILE_WHY="desktop GPU with ${vram} MiB";;
  esac
  case $DET_GPU in *3060*) ;; *) DET_PROFILE_WHY="$DET_PROFILE_WHY (not an RTX 3060: speed estimates will be off)";; esac
}

c3_detect_all() { # fills DET_* (no output)
  DET_OS=$(c3_os)
  _det_machine; _det_gpu; _det_cpu; _det_ram; _det_power; _det_pick_profile
  DET_DISTRO=
  if [ -r /etc/os-release ]; then DET_DISTRO=$(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-$NAME}"); fi
  [ "$DET_OS" = macos ] && DET_DISTRO="macOS $(sw_vers -productVersion 2>/dev/null)"
}

_det_write() {
  local f cfg cache_ram=1024 fit=
  cfg=$(c3_config_dir); mkdir -p "$cfg" || c3_die "cannot create $cfg"
  f="$cfg/hardware.env"
  if [ -n "$DET_RAM_MIB" ]; then
    if [ "$DET_RAM_MIB" -gt 33000 ]; then cache_ram=8192
    elif [ "$DET_RAM_MIB" -gt 17000 ]; then cache_ram=4096
    fi
  fi
  # the RTX card also drives a screen: Windows/X/Wayland keep a few hundred MiB on it
  if [ "$DET_DISPLAY" = Enabled ]; then
    case $DET_PROFILE_ID in legion5-*|rtx3060-laptop-6gb) fit=768;; esac
  fi
  {
    echo "# Written by \`c3060 detect\` on $(date '+%Y-%m-%d %H:%M'). Re-run it after changing"
    echo "# RAM, GPU driver or the Hybrid/dGPU switch. Override anything with \`c3060 settings\`."
    echo "C3_HW_PROFILE=$DET_PROFILE_ID"
    echo "C3_DETECTED_OS=$DET_OS"
    [ -n "$DET_PRODUCT" ] && echo "C3_DETECTED_MACHINE=$DET_VENDOR $DET_PRODUCT${DET_MTM:+ ($DET_MTM)}"
    [ -n "$DET_LEGION_GEN" ] && echo "C3_DETECTED_LEGION_GEN=$DET_LEGION_GEN"
    [ -n "$DET_GPU" ] && echo "C3_DETECTED_GPU=$DET_GPU"
    [ -n "$DET_VRAM" ] && echo "C3_DETECTED_VRAM_MIB=$DET_VRAM"
    [ -n "$DET_DRIVER" ] && echo "C3_DETECTED_DRIVER=$DET_DRIVER"
    [ -n "$DET_CUDA" ] && echo "C3_DETECTED_CUDA=$DET_CUDA"
    [ -n "$DET_DISPLAY" ] && echo "C3_DETECTED_DISPLAY_ON_DGPU=$([ "$DET_DISPLAY" = Enabled ] && echo 1 || echo 0)"
    [ -n "$DET_RAM_MIB" ] && echo "C3_DETECTED_RAM_MIB=$DET_RAM_MIB"
    echo
    echo "# Host-RAM prompt cache sized to this machine's RAM"
    echo "LLAMA_ARG_CACHE_RAM=$cache_ram"
    if [ -n "$fit" ]; then
      echo "# The RTX GPU drives a display, so keep more VRAM spare"
      echo "LLAMA_ARG_FIT_TARGET=$fit"
    fi
  } > "$f" || c3_die "cannot write $f"
  DET_FILE=$f
}

_det_report() {
  local mach gpu_line ram_line
  c3_step "Hardware"
  mach="${DET_VENDOR:-unknown} ${DET_PRODUCT}${DET_MTM:+ ($DET_MTM)}"
  [ -n "$DET_LEGION_GEN" ] && mach="$mach  → Legion Gen $DET_LEGION_GEN"
  printf '  %-9s %s\n' Machine "$mach"
  if [ -n "$DET_GPU" ]; then
    printf '  %-9s %s · %s MiB · driver %s · CUDA %s\n' GPU "$DET_GPU" "$DET_VRAM" "$DET_DRIVER" "${DET_CUDA:-?}"
    gpu_line="${DET_VUSED:-?} MiB in use"
    [ -n "$DET_PCIEGEN" ] && gpu_line="$gpu_line · PCIe Gen$DET_PCIEGEN x$DET_PCIEW max"
    case $DET_PLIMIT in ''|*N/A*) ;; *) gpu_line="$gpu_line · power limit ${DET_PLIMIT} W";; esac
    printf '  %-9s %s\n' "" "$gpu_line"
  else
    printf '  %-9s %s\n' GPU "no NVIDIA GPU visible (nvidia-smi missing or no driver)"
  fi
  printf '  %-9s %s\n' CPU "${DET_CPU:-?} · ${DET_CORES:-?} cores / ${DET_THREADS:-?} threads${DET_PCORES:+ ($DET_PCORES P-cores)}"
  ram_line="$(awk -v m="${DET_RAM_MIB:-0}" 'BEGIN { printf "%.1f GiB", m / 1024 }')"
  [ "$DET_OS" = wsl ] && [ -n "$DET_HOST_RAM_MIB" ] && ram_line="$ram_line visible to WSL (Windows has $(awk -v m="$DET_HOST_RAM_MIB" 'BEGIN { printf "%.1f GiB", m / 1024 }'))"
  [ -n "$DET_DIMMS" ] && ram_line="$ram_line · $DET_DIMMS module(s) ${DET_RAM_TYPE:-} ${DET_RAM_SPEED:+$DET_RAM_SPEED MT/s}"
  printf '  %-9s %s\n' RAM "$ram_line"
  printf '  %-9s %s\n' OS "${DET_DISTRO:-?} ($DET_OS)"
  printf '  %-9s %s%s\n' Profile "$_B$DET_PROFILE_ID$_N" "  — $DET_PROFILE_WHY"
}

_det_advice() { # warnings that matter for LLM speed; returns the number printed
  local n=0
  if [ -n "$DET_GPU" ] && [ "$DET_DISPLAY" = Enabled ]; then
    case $DET_GPU in *Laptop*)
      c3_warn "the RTX GPU is driving a display (dGPU-only/MUX mode or an external monitor on a dGPU port)."
      c3_note "Hybrid mode lets the integrated GPU run the screen and frees VRAM for the model."
      c3_note "Legion: Fn+Q does not switch it; use Lenovo Vantage / Legion Space on Windows or the BIOS."
      n=$((n + 1));;
    esac
  fi
  if [ -n "$DET_VUSED" ] && [ "${DET_VUSED:-0}" -gt 400 ] 2>/dev/null; then
    c3_warn "$DET_VUSED MiB of VRAM is already in use by other programs. Close browsers/games or they take it from the model."
    n=$((n + 1))
  fi
  if [ "$DET_AC" = 0 ]; then
    c3_warn "running on battery: the GPU is power-limited hard. Plug in the charger for real speed."
    n=$((n + 1))
  fi
  case $DET_PPROFILE in low-power|quiet|cool)
    c3_warn "platform profile is '$DET_PPROFILE' (Quiet). Fn+Q or \`c3060 tune --apply\` switches to performance."
    n=$((n + 1));;
  esac
  if [ "$DET_POWERD" = inactive ] || [ "$DET_POWERD" = failed ]; then
    c3_warn "nvidia-powerd is not running: Dynamic Boost cannot shift power to the GPU (\`c3060 tune\`)."
    n=$((n + 1))
  fi
  if [ "${DET_DIMMS:-2}" = 1 ]; then
    c3_warn "only one RAM module: single channel halves RAM bandwidth, which hurts MoE models and partial offload."
    n=$((n + 1))
  fi
  if [ "$DET_OS" = wsl ] && [ -n "$DET_HOST_RAM_MIB" ] && [ -n "$DET_RAM_MIB" ] \
     && [ "$DET_RAM_MIB" -lt $((DET_HOST_RAM_MIB * 70 / 100)) ]; then
    c3_warn "WSL2 sees only part of your RAM. For MoE models raise it in %UserProfile%\\.wslconfig (docs/WSL2.md)."
    n=$((n + 1))
  fi
  if [ -n "$DET_CUDA" ]; then
    local major=${DET_CUDA%%.*} minor
    minor=${DET_CUDA#*.}; minor=${minor%%.*}
    if [ "$major" -lt 12 ] || { [ "$major" = 12 ] && [ "${minor:-0}" -lt 4 ]; }; then
      c3_warn "driver supports CUDA $DET_CUDA; the llama.cpp builds here need CUDA 12.4+ (update the NVIDIA driver)."
      n=$((n + 1))
    fi
  fi
  return $n
}

cmd_detect() {
  local write=1
  while [ $# -gt 0 ]; do
    case $1 in
      --print|--dry-run) write=0;;
      -h|--help) c3_say "usage: c3060 detect [--print]   (--print: show, do not write hardware.env)"; return 0;;
      *) c3_die "detect: unknown option $1";;
    esac
    shift
  done
  c3_detect_all
  _det_report
  echo
  _det_advice
  [ $? = 0 ] && c3_ok "nothing on this machine is holding the GPU back"
  if [ "$write" = 1 ]; then
    _det_write
    c3_ok "saved $(c3_tilde "$DET_FILE")"
    c3_note "default model for this profile: $(c3_file_get "$C3_ROOT/profiles/hardware/$DET_PROFILE_ID.env" C3_DEFAULT_SLUG)"
  fi
}

c3_ensure_detected() { # run detect once, quietly, before the first launch
  [ -f "$(c3_config_dir)/hardware.env" ] && return 0
  c3_step "First run: detecting hardware (re-run any time with ./c3060 detect)"
  c3_detect_all
  _det_write
  c3_ok "profile $DET_PROFILE_ID ($DET_PROFILE_WHY)"
  _det_advice
  return 0
}
