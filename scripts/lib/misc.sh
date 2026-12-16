# shellcheck shell=bash
# =============================================================================
# c3060 setup | settings | config | calc | verify | bench | tune | report
# =============================================================================

C3_SETTING_KEYS="C3_MODEL_DIR C3_ENGINE C3_IMAGE C3_BIND C3_PORT C3_HW_PROFILE C3_DEFAULT_SLUG \
C3_SLEEP_IDLE_SECONDS C3_EXTRA_ARGS C3_LLAMA_SERVER C3_START_TIMEOUT C3_RESTART"

_valid_llama_env() { grep -qx "$1" "$C3_ROOT/tools/llama_arg_env.txt"; }

_check_setting() { # key value -> dies on a bad pair
  local k=$1 v=$2 re='^[A-Za-z_][A-Za-z0-9_]*$'
  [[ $k =~ $re ]] || c3_die "invalid key '$k'"
  case $v in *\'*) c3_die "$k: values cannot contain a single quote";; esac
  case $k in
    LLAMA_API_KEY) ;;
    LLAMA_ARG_MODEL|LLAMA_ARG_MMPROJ|LLAMA_ARG_HOST|LLAMA_ARG_PORT|LLAMA_ARG_ALIAS)
      c3_die "$k is set by c3060 itself (use C3_BIND / C3_PORT / a slug instead)";;
    LLAMA_ARG_*) _valid_llama_env "$k" || c3_die "$k is not a llama-server setting in llama.cpp $C3_LLAMACPP_BUILD (see tools/llama_arg_env.txt)";;
    C3_*) case " $C3_SETTING_KEYS " in *" $k "*) ;; *) c3_die "unknown setting $k (known: $C3_SETTING_KEYS)";; esac;;
    *) c3_die "settings take LLAMA_ARG_*, LLAMA_API_KEY or C3_* keys";;
  esac
}

_settings_put() { # file key value  (value empty = explicit removal marker "KEY=")
  local f=$1 k=$2 v=$3 tmp
  mkdir -p "$(dirname "$f")"
  [ -f "$f" ] || printf '# config-3060 user settings (c3060 settings set KEY=VALUE). Applied after the slug.\n' > "$f"
  tmp="$f.tmp.$$"
  awk -v k="$k" '{ line = $0; sub(/^[ \t]+/, "", line); if (index(line, k "=") == 1) next; print }' "$f" > "$tmp" && mv "$tmp" "$f"
  printf '%s=%s\n' "$k" "$v" >> "$f"
  chmod 600 "$f" 2>/dev/null
}

_settings_del() { # file key
  local f=$1 k=$2 tmp
  [ -f "$f" ] || return 0
  tmp="$f.tmp.$$"
  awk -v k="$k" '{ line = $0; sub(/^[ \t]+/, "", line); if (index(line, k "=") == 1) next; print }' "$f" > "$tmp" && mv "$tmp" "$f"
}

cmd_settings() {
  local f action=${1:-show} kv k v
  f="$(c3_config_dir)/settings.env"
  [ $# -gt 0 ] && shift
  case $action in
    show)
      if [ -f "$f" ] && grep -q '^[[:space:]]*[A-Za-z_]' "$f"; then
        c3_step "$(c3_tilde "$f")"
        grep '^[[:space:]]*[A-Za-z_]' "$f" | sed -E 's/^(LLAMA_API_KEY|[A-Z_]*TOKEN[A-Z_]*)=.+/\1=(hidden)/; s/^/  /'
      else
        c3_say "no settings yet. Examples:"
        c3_say "  ./c3060 settings set C3_MODEL_DIR=/data/models"
        c3_say "  ./c3060 settings set LLAMA_ARG_CTX_SIZE=32768     (applies to every model)"
        c3_say "  ./c3060 settings set C3_BIND=0.0.0.0 LLAMA_API_KEY=change-me"
      fi;;
    set)
      [ $# -gt 0 ] || c3_die "usage: c3060 settings set KEY=VALUE [KEY=VALUE...]"
      for kv in "$@"; do
        case $kv in *=*) ;; *) c3_die "expected KEY=VALUE, got '$kv'";; esac
        k=${kv%%=*}; v=${kv#*=}
        _check_setting "$k" "$v"
      done
      for kv in "$@"; do
        k=${kv%%=*}; v=${kv#*=}
        _settings_put "$f" "$k" "$v"
        if [ -z "$v" ]; then
          c3_ok "$k= (removes it for every model)"
        elif [ "$k" = LLAMA_API_KEY ]; then
          c3_ok "$k=(hidden)"
        else
          c3_ok "$k=$v"
        fi
      done;;
    unset)
      [ $# -gt 0 ] || c3_die "usage: c3060 settings unset KEY..."
      for k in "$@"; do _settings_del "$f" "$k"; c3_ok "removed $k"; done;;
    path) echo "$f";;
    edit) mkdir -p "$(dirname "$f")"; [ -f "$f" ] || _settings_put "$f" C3_ENGINE auto; "${EDITOR:-nano}" "$f";;
    -h|--help|*)
      c3_say "usage: c3060 settings [show | set KEY=VALUE... | unset KEY... | path | edit]"
      c3_say "  Saved in $(c3_tilde "$f") and applied to every launch, after the slug."
      c3_say "  A value left empty (KEY=) removes that key, e.g. LLAMA_ARG_CACHE_TYPE_K= for f16 KV."
      [ "$action" = -h ] || [ "$action" = --help ] || [ "$action" = help ] || return 1;;
  esac
}

C3_RUNTIME_KEYS='^(LLAMA_ARG_|LLAMA_API_KEY$|C3_(BIND|PORT|ENGINE|IMAGE|SLEEP_IDLE_SECONDS|EXTRA_ARGS|DEFAULT_SLUG|HW_PROFILE|MODEL_DIR|ALIAS|LLAMA_SERVER|START_TIMEOUT|RESTART)$)'

cmd_config() { # the merged configuration with the origin of every value
  local slug= all=0
  while [ $# -gt 0 ]; do
    case $1 in
      --all|-a) all=1;;
      -h|--help) c3_say "usage: c3060 config [slug] [--all]   (merged settings and where each comes from)"; return 0;;
      *) slug=$1;;
    esac
    shift
  done
  [ -n "$slug" ] && c3_require_slug "$slug"
  c3_merge "$slug"
  c3_step "Merged configuration${slug:+ for $slug} (profile $(c3_profile_id))"
  if [ "$all" = 1 ]; then _print_store '.'; else _print_store "$C3_RUNTIME_KEYS"; fi
  c3_dim "  later layers win: base < hardware profile < hardware.env < slug < settings.env < shell"
}

cmd_calc() {
  c3_need_python
  local prof
  prof=$(c3_profile_id) || exit 1
  if [ $# = 0 ]; then set -- --all
  else
    case $1 in
      -h|--help) "$C3_PY" "$C3_ROOT/tools/vram_calc.py" --help; return 0;;
      -*|hf:*|http*|/*|./*) ;;
      */*) local s=$1; shift; set -- --slug "$s" "$@";;
    esac
  fi
  "$C3_PY" "$C3_ROOT/tools/vram_calc.py" --hw "$prof" "$@"
}

_target_port() { # pick the server to talk to; sets TP_PORT TP_SLUG TP_HOST
  _ports_from_args "$@"
  TP_PORT=$(echo $PORTS | awk '{print $1}')
  [ -n "$TP_PORT" ] || c3_die "no server is running: ./c3060 launch"
  TP_SLUG=$(c3_meta_get "$TP_PORT" C3_SLUG)
  TP_HOST=$(c3_probe_host "$(c3_meta_get "$TP_PORT" C3_BIND)")
}

cmd_verify() {
  local long=0 rest="" a kind=chat vision="" key alias f
  for a in "$@"; do
    case $a in
      --long) long=1;;
      -h|--help) c3_say "usage: c3060 verify [--port N] [--long]   (--long adds a long-context recall test)"; return 0;;
      *) rest="$rest $a";;
    esac
  done
  c3_need_python
  # shellcheck disable=SC2086
  _target_port $rest
  alias=$(c3_meta_get "$TP_PORT" C3_ALIAS)
  if [ "$TP_SLUG" != router ] && c3_slug_exists "$TP_SLUG"; then
    f=$(c3_slug_path "$TP_SLUG")
    case ",$(c3_file_get "$f" C3_PICK)," in *,fim,*) kind=fim;; *,embed,*) kind=embed;; esac
    [ -n "$(c3_file_get "$f" C3_MMPROJ_FILE)" ] && vision=--vision
    c3_merge "$TP_SLUG"
  else
    c3_merge
  fi
  key=$(c3_env_get LLAMA_API_KEY)
  c3_step "Verifying $TP_SLUG on port $TP_PORT"
  LLAMA_API_KEY="$key" "$C3_PY" "$C3_ROOT/tools/c3bench.py" verify --url "http://$TP_HOST:$TP_PORT" \
    ${alias:+--model "$alias"} --kind "$kind" $vision $( [ "$long" = 1 ] && echo --long )
}

cmd_bench() {
  local rest="" pass="" a machine key out notes=""
  while [ $# -gt 0 ]; do
    case $1 in
      --pp|--tg|--runs) pass="$pass $1 $2"; shift;;
      --notes) notes=$2; shift;;
      -h|--help)
        c3_say "usage: c3060 bench [--port N] [--pp 512,4096] [--tg 256] [--runs 3] [--notes TEXT]"
        c3_say "  Measures prefill and generation speed of the running server and prints a"
        c3_say "  row for BENCHMARKS.md. Close other GPU programs and plug in the charger first."
        return 0;;
      *) rest="$rest $1";;
    esac
    shift
  done
  c3_need_python
  # shellcheck disable=SC2086
  _target_port $rest
  [ "$TP_SLUG" = router ] && c3_die "bench one model at a time: ./c3060 launch <slug> (not the router)"
  c3_merge "$TP_SLUG"
  key=$(c3_env_get LLAMA_API_KEY)
  machine=$(c3_file_get "$(c3_config_dir)/hardware.env" C3_DETECTED_MACHINE "$(c3_profile_id)")
  machine="$machine · $(c3_file_get "$(c3_config_dir)/hardware.env" C3_DETECTED_GPU "?" | sed 's/NVIDIA GeForce //')"
  out="$(c3_run_dir)/bench/$(date +%Y%m%d-%H%M%S)-$(echo "$TP_SLUG" | tr '/' '_').json"
  if c3_have nvidia-smi; then
    local ac
    ac=$(cat /sys/class/power_supply/*/online 2>/dev/null | head -n 1)
    [ "$ac" = 0 ] && c3_warn "on battery: numbers will be far below what the machine does on AC"
  fi
  c3_step "Benchmarking $TP_SLUG on port $TP_PORT"
  # shellcheck disable=SC2086
  LLAMA_API_KEY="$key" "$C3_PY" "$C3_ROOT/tools/c3bench.py" bench --url "http://$TP_HOST:$TP_PORT" $pass \
    --slug "$TP_SLUG" --machine "$machine" --engine "$(c3_meta_get "$TP_PORT" C3_ENGINE)" \
    --notes "$notes" --json "$out"
}

# ----------------------------------------------------------------------------- tune (Linux)

_tune_item() { # title status fix-cmd revert-cmd
  TUNE_N=$((TUNE_N + 1))
  printf '  %s%s%s\n' "$_B" "$1" "$_N"
  printf '    now:  %s\n' "$2"
  [ -n "$3" ] && printf '    fix:  %s\n' "$3"
  [ -n "$4" ] && printf '    undo: %s\n' "$4"
}

cmd_tune() {
  local apply=0 fixes="" pp cmd
  while [ $# -gt 0 ]; do
    case $1 in
      --apply) apply=1;;
      -y|--yes) C3_YES=1;;
      -h|--help)
        c3_say "usage: c3060 tune [--apply] [-y]"
        c3_say "  Checks the OS-side settings that decide how fast a laptop GPU runs and prints"
        c3_say "  the fix and the undo for each. Nothing changes without --apply."
        return 0;;
      *) c3_die "tune: unknown option $1";;
    esac
    shift
  done
  case "$(c3_os)" in linux|wsl) ;; *) c3_die "tune is for Linux/WSL2; on Windows run .\\c3060.ps1 tune";; esac
  c3_detect_all
  TUNE_N=0
  c3_step "Power and performance (${DET_PRODUCT:-this machine})"
  if [ "$DET_AC" = 0 ]; then
    _tune_item "Charger" "on battery: the GPU runs at a fraction of its power" "plug in the charger" ""
  fi
  if [ -n "$DET_PPROFILE" ] && [ "$DET_PPROFILE" != performance ]; then
    case " $DET_PCHOICES " in *" performance "*)
      if c3_have powerprofilesctl; then
        cmd="powerprofilesctl set performance"
        _tune_item "Power mode (Fn+Q on Legion)" "$DET_PPROFILE" "$cmd" "powerprofilesctl set balanced"
      else
        cmd="echo performance | sudo tee /sys/firmware/acpi/platform_profile"
        _tune_item "Power mode (Fn+Q on Legion)" "$DET_PPROFILE" "$cmd" "echo balanced | sudo tee /sys/firmware/acpi/platform_profile"
      fi
      fixes="$fixes
$cmd";;
    esac
  fi
  if [ "$DET_POWERD" = inactive ] || [ "$DET_POWERD" = failed ]; then
    cmd="sudo systemctl enable --now nvidia-powerd"
    _tune_item "NVIDIA Dynamic Boost (nvidia-powerd)" "$DET_POWERD" "$cmd" "sudo systemctl disable --now nvidia-powerd"
    fixes="$fixes
$cmd"
  fi
  if [ "$DET_DISPLAY" = Enabled ]; then
    case $DET_GPU in *Laptop*)
      _tune_item "Display on the RTX GPU" "the RTX GPU drives a screen and keeps VRAM for it" \
        "switch to Hybrid mode (Lenovo Vantage / Legion Space on Windows, or the BIOS) and reboot" "";;
    esac
  fi
  case $DET_GPU in *Laptop*) ;; ?*)
    if [ "$(nvidia-smi -i "${C3_GPU:-0}" --query-gpu=persistence_mode --format=csv,noheader 2>/dev/null)" = Disabled ]; then
      cmd="sudo nvidia-smi -i ${C3_GPU:-0} -pm 1"
      _tune_item "Persistence mode (desktop GPUs)" "off: every launch pays the driver start-up" "$cmd" "sudo nvidia-smi -i ${C3_GPU:-0} -pm 0"
      fixes="$fixes
$cmd"
    fi;;
  esac
  local swap_mib
  swap_mib=$(awk '/^SwapTotal:/ { printf "%d", $2 / 1024 }' /proc/meminfo 2>/dev/null)
  if [ -n "$DET_RAM_MIB" ] && [ "$DET_RAM_MIB" -lt 17000 ] && [ "${swap_mib:-0}" -lt 4096 ]; then
    _tune_item "Swap" "${swap_mib:-0} MiB of swap with ${DET_RAM_MIB} MiB RAM" \
      "MoE models keep experts in RAM: 4-8 GB of swap or zram keeps the desktop alive (docs/TUNING.md)" ""
  fi
  if [ "$DET_OS" = wsl ] && [ -n "$DET_HOST_RAM_MIB" ] && [ "$DET_RAM_MIB" -lt $((DET_HOST_RAM_MIB * 70 / 100)) ]; then
    _tune_item "WSL2 memory" "WSL sees ${DET_RAM_MIB} MiB of ${DET_HOST_RAM_MIB} MiB" \
      "in %UserProfile%\\.wslconfig: [wsl2] memory=12GB, then wsl --shutdown (docs/WSL2.md)" ""
    case "$(c3_model_dir)" in /mnt/*)
      _tune_item "Model folder" "$(c3_model_dir) is on the Windows drive (slow 9P file access)" \
        "./c3060 settings set C3_MODEL_DIR=~/models (Linux side of WSL)" "";;
    esac
  fi
  if [ "$TUNE_N" = 0 ]; then c3_ok "nothing to tune: plugged in, performance mode, GPU free"; return 0; fi
  echo
  if [ "$apply" = 0 ]; then
    [ -n "$fixes" ] && c3_say "Run ./c3060 tune --apply to run the 'fix' commands above (each one is asked first)."
    return 0
  fi
  [ -n "$fixes" ] || { c3_say "nothing here can be changed automatically; see the notes above."; return 0; }
  while IFS= read -r cmd; do
    [ -n "$cmd" ] || continue
    if c3_confirm "Run: $cmd ?"; then
      sh -c "$cmd" >/dev/null && c3_ok "$cmd" || c3_warn "failed: $cmd"
    fi
  done <<EOF
$fixes
EOF
}

# ----------------------------------------------------------------------------- report

cmd_report() {
  local out p tmp
  out="$(c3_run_dir)/report-$(date +%Y%m%d-%H%M%S).md"
  c3_step "Collecting a report (no secrets, home folder shown as ~)"
  {
    echo "# config-3060 report"
    echo
    echo "- config-3060 $C3_VERSION, catalog built for llama.cpp $C3_LLAMACPP_BUILD"
    echo "- $(uname -srm)"
    echo
    echo '## Hardware'
    echo '```'
    NO_COLOR=1 cmd_detect --print 2>&1 | sed $'s/\033\\[[0-9;]*m//g'
    echo '```'
    echo
    echo '## hardware.env / settings.env'
    echo '```'
    cat "$(c3_config_dir)/hardware.env" 2>/dev/null | grep -v '^#'
    echo '---'
    cat "$(c3_config_dir)/settings.env" 2>/dev/null | grep -v '^#' | sed -E 's/^(LLAMA_API_KEY|[A-Z_]*TOKEN[A-Z_]*)=.*/\1=(hidden)/'
    echo '```'
    echo
    echo '## Engines'
    echo '```'
    if p=$(c3_native_bin 2>/dev/null); then
      echo "native: $p"
      LD_LIBRARY_PATH="$(dirname "$p")" "$p" --version 2>&1 | head -n 8
    else
      echo "native: not installed"
    fi
    if c3_have docker; then
      docker version --format 'docker {{.Server.Version}}' 2>&1 | head -n 1
      c3_compose version 2>&1 | head -n 1
      c3_have nvidia-ctk && nvidia-ctk --version 2>&1 | head -n 1
    else
      echo "docker: not installed"
    fi
    echo '```'
    echo
    echo '## Servers'
    echo '```'
    NO_COLOR=1 cmd_status 2>&1 | sed $'s/\033\\[[0-9;]*m//g'
    echo '```'
    for p in $(c3_instances); do
      echo
      echo "### port $p: $(c3_meta_get "$p" C3_SLUG)"
      echo '```'
      grep -v '^#' "$(c3_run_dir)/p$p.env" 2>/dev/null | sed -E 's/^(LLAMA_API_KEY)=.*/\1=(hidden)/'
      echo '--- last 60 log lines'
      _instance_logs "$p" | tail -n 60
      echo '```'
    done
    if c3_have nvidia-smi; then
      echo
      echo '## nvidia-smi'
      echo '```'
      nvidia-smi 2>&1
      echo '```'
    fi
  } > "$out" 2>&1
  tmp="$out.tmp"
  sed "s#$HOME#~#g" "$out" > "$tmp" && mv "$tmp" "$out"
  c3_ok "wrote $(c3_tilde "$out")"
  c3_note "read it before posting it anywhere; attach it to a GitHub issue to get help"
}

# ----------------------------------------------------------------------------- setup

cmd_setup() {
  local def
  c3_step "config-3060 setup"
  c3_have curl && c3_ok "curl" || c3_die "install curl first (sudo apt install curl)"
  if C3_PY=$(c3_python); then c3_ok "python3 ($("$C3_PY" -V 2>&1))"; else c3_warn "python3 missing: verify/bench/calc need it (sudo apt install python3)"; fi
  if c3_have nvidia-smi; then c3_ok "NVIDIA driver $(nvidia-smi --query-gpu=driver_version --format=csv,noheader 2>/dev/null | head -n 1)"
  else c3_warn "nvidia-smi not found: install the NVIDIA driver first (docs/LINUX.md, docs/WSL2.md)"; fi
  echo
  cmd_detect
  echo
  c3_step "Engine"
  if c3_native_bin >/dev/null; then
    c3_ok "native llama-server: $(c3_tilde "$(c3_native_bin)")"
  elif c3_docker_ok; then
    c3_ok "Docker is available: launches will use $C3_DEFAULT_IMAGE"
    c3_note "prefer no Docker? ./c3060 install"
  else
    c3_note "no llama-server yet. The native build (~800 MB download) is the simplest option."
    if c3_confirm "Install llama.cpp $C3_LLAMACPP_BUILD (CUDA) now?"; then cmd_install; else c3_note "later: ./c3060 install"; fi
  fi
  echo
  c3_merge; def=$(c3_env_get C3_DEFAULT_SLUG)
  c3_step "Model"
  if [ -n "$def" ] && ! c3_is_downloaded "$def"; then
    c3_say "  The default model for this machine is $_B$def$_N ($(c3_file_get "$(c3_slug_path "$def")" C3_TITLE))."
    if c3_confirm "Download it now ($(c3_human "$(c3_file_get "$(c3_slug_path "$def")" C3_FILE_BYTES)"))?"; then
      c3_download_slug "$def"
    fi
  elif [ -n "$def" ]; then
    c3_ok "$def is downloaded"
  fi
  echo
  c3_step "Next"
  c3_say "  ./c3060 launch            start the default model"
  c3_say "  ./c3060 list              everything that fits this machine"
  c3_say "  ./c3060 tune              laptop power settings that matter"
}

# ----------------------------------------------------------------------------- webui

cmd_webui() {
  local action=${1:-up} profile key port url
  case $action in -h|--help)
    c3_say "usage: c3060 webui [up|down|logs]   Open WebUI on http://127.0.0.1:3000 (Docker)"
    return 0;;
  esac
  c3_docker_ok || c3_die "Open WebUI runs in Docker here; install Docker, or see docs/INTEGRATIONS.md for pip/uv"
  if docker info --format '{{.OperatingSystem}}' 2>/dev/null | grep -qi 'docker desktop'; then profile=desktop; else profile=host; fi
  c3_merge
  key=$(c3_env_get LLAMA_API_KEY); port=$(c3_env_get C3_PORT 8060)
  case $action in
    up|start)
      c3_step "Starting Open WebUI (profile: $profile; the first start downloads a ~4 GB image)"
      LLAMA_API_KEY="$key" C3_PORT="$port" \
        c3_compose -p config3060-webui -f "$C3_ROOT/compose/openwebui.yml" --profile "$profile" up -d || c3_die "docker compose failed"
      url="http://127.0.0.1:${WEBUI_PORT:-3000}"
      c3_ok "Open WebUI: $url (it takes ~30 s to start the first time)"
      [ -n "$(c3_instances)" ] || c3_note "no model server is running yet: ./c3060 router (all models) or ./c3060 launch";;
    down|stop)
      c3_compose -p config3060-webui -f "$C3_ROOT/compose/openwebui.yml" --profile host --profile desktop down \
        && c3_ok "Open WebUI stopped (chats are kept in the open-webui volume)";;
    logs) docker logs -f --tail 100 config3060-openwebui;;
    *) c3_die "usage: c3060 webui [up|down|logs]";;
  esac
}
