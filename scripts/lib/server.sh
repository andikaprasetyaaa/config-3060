# shellcheck shell=bash
# =============================================================================
# c3060 install | launch | stop | status | logs | router
# One llama-server per port; state in .run/p<port>.{meta,env,log}
# =============================================================================

c3_native_dir() { echo "$(c3_data_dir)/llama.cpp"; }

c3_native_bin() { # -> path of llama-server, or return 1
  local b=${C3_LLAMA_SERVER:-}
  [ -n "$b" ] || b=$(c3_file_get "$(c3_config_dir)/settings.env" C3_LLAMA_SERVER)
  if [ -n "$b" ]; then
    case $b in "~"/*) b="$HOME/${b#\~/}";; esac
    [ -x "$b" ] && { echo "$b"; return 0; }
    c3_die "C3_LLAMA_SERVER=$b is not an executable file"
  fi
  b="$(c3_native_dir)/current/llama-server"
  [ -x "$b" ] && { echo "$b"; return 0; }
  b=$(command -v llama-server 2>/dev/null) && [ -n "$b" ] && { echo "$b"; return 0; }
  return 1
}

c3_docker_ok() { c3_have docker && docker info >/dev/null 2>&1; }

c3_compose() { # docker compose v2, or the old docker-compose
  if docker compose version >/dev/null 2>&1; then docker compose "$@"
  elif c3_have docker-compose; then docker-compose "$@"
  else c3_die "Docker Compose is missing (install the docker-compose-plugin package)"
  fi
}

c3_pick_engine() { # [requested] -> native | docker
  local want=${1:-}
  [ -n "$want" ] || want=$(c3_env_get C3_ENGINE auto)
  case $want in
    native)
      c3_native_bin >/dev/null || c3_die "no llama-server binary: run ./c3060 install (or set C3_LLAMA_SERVER=/path/to/llama-server)"
      echo native;;
    docker)
      c3_docker_ok || c3_die "Docker is not usable here (not installed, not running, or your user is not in the docker group)"
      echo docker;;
    auto)
      if c3_native_bin >/dev/null; then echo native
      elif c3_docker_ok; then echo docker
      else c3_die "nothing to run models with yet: ./c3060 install (native llama.cpp, recommended) or install Docker + NVIDIA Container Toolkit (docs/LINUX.md)"
      fi;;
    *) c3_die "C3_ENGINE must be native, docker or auto (got '$want')";;
  esac
}

# ----------------------------------------------------------------------------- install

cmd_install() {
  local cuda=12 force=0 build=$C3_LLAMACPP_BUILD cv asset cudart base dest tmp
  while [ $# -gt 0 ]; do
    case $1 in
      --cuda) cuda=$2; shift;;
      --force) force=1;;
      --build) build=$2; shift;;
      -h|--help)
        c3_say "usage: c3060 install [--cuda 12|13] [--force]"
        c3_say "  downloads the official llama.cpp $C3_LLAMACPP_BUILD CUDA build (~800 MB) into $(c3_tilde "$(c3_native_dir)")"
        return 0;;
      *) c3_die "install: unknown option $1";;
    esac
    shift
  done
  case "$(c3_os)" in linux|wsl) ;; *) c3_die "the native install is for Linux and WSL2 (x86-64). On Windows use .\\c3060.ps1 install";; esac
  [ "$(uname -m)" = x86_64 ] || c3_die "only x86-64 builds are published with CUDA"
  case $cuda in 12) cv=12.8;; 13) cv=13.5;; *) c3_die "--cuda must be 12 or 13";; esac
  c3_have curl || c3_die "curl is required"
  c3_have tar || c3_die "tar is required"
  asset="llama-$build-bin-ubuntu-cuda-$cv-x64.tar.gz"
  cudart="cudart-llama-$build-bin-ubuntu-cuda-$cv-x64.tar.gz"
  base="https://github.com/ggml-org/llama.cpp/releases/download/$build"
  dest="$(c3_native_dir)/$build-cuda$cuda"
  if [ -x "$dest/llama-server" ] && [ "$force" = 0 ]; then
    c3_ok "llama.cpp $build (CUDA $cv) is already installed"
  else
    c3_step "Installing llama.cpp $build, CUDA $cv build → $(c3_tilde "$dest")"
    tmp="$dest.tmp"
    rm -rf "$tmp"; mkdir -p "$tmp/dl" "$tmp/x" || c3_die "cannot create $tmp"
    c3_say "  $asset"
    c3_curl -fL --progress-bar -o "$tmp/dl/$asset" "$base/$asset" || c3_die "download failed: $base/$asset"
    c3_say "  $cudart"
    c3_curl -fL --progress-bar -o "$tmp/dl/$cudart" "$base/$cudart" || c3_die "download failed: $base/$cudart"
    tar -xzf "$tmp/dl/$asset" -C "$tmp/x" --strip-components=1 || c3_die "could not unpack $asset"
    tar -xzf "$tmp/dl/$cudart" -C "$tmp/x" --strip-components=1 || c3_die "could not unpack $cudart"
    [ -x "$tmp/x/llama-server" ] || c3_die "llama-server not found in $asset (archive layout changed?)"
    rm -rf "$dest" && mv "$tmp/x" "$dest" && rm -rf "$tmp" || c3_die "could not move files into $dest"
  fi
  ln -sfn "$dest" "$(c3_native_dir)/current"
  c3_step "Checking the GPU from llama.cpp"
  LD_LIBRARY_PATH="$dest${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" "$dest/llama-server" --version 2>&1 \
    | grep -E 'CUDA|Device|version|built' | head -n 6 | sed 's/^/  /'
  local dc
  dc=$(c3_file_get "$(c3_config_dir)/hardware.env" C3_DETECTED_CUDA)
  if [ -n "$dc" ] && [ "$cuda" = 13 ] && [ "${dc%%.*}" -lt 13 ]; then
    c3_warn "your driver reports CUDA $dc; the CUDA 13 build needs a newer driver. Use: ./c3060 install --cuda 12 --force"
  fi
  c3_ok "installed. ./c3060 launch now uses it (engine 'native')"
}

# ----------------------------------------------------------------------------- launch

_launch_usage() {
  cat <<'EOF'
usage: c3060 launch [slug] [options]
  slug              catalog entry, e.g. qwen3.5-4b/q6k (default: this machine's default)
  --native          run the llama-server binary from ./c3060 install
  --docker          run the official llama.cpp CUDA image with Docker Compose
  --ctx N           context size for this run (LLAMA_ARG_CTX_SIZE)
  --port N          port for this run (default 8060; FIM/embedding slugs bring their own)
  --set KEY=VALUE   any LLAMA_ARG_* / C3_* override for this run (repeatable; KEY= removes)
  --download, -y    download the model first if it is missing, without asking
  --dry-run         show the merged settings and the command, start nothing
  --no-wait         return right after starting
EOF
}

_instance_logs() { # port -> full log of the running/last instance
  local port=$1
  case "$(c3_meta_get "$port" C3_ENGINE)" in
    docker) docker logs "$(c3_meta_get "$port" C3_CONTAINER)" 2>&1;;
    *) cat "$(c3_run_dir)/p$port.log" 2>/dev/null;;
  esac
}

_load_summary() { # port -> one or two lines of real numbers from the llama.cpp log
  _instance_logs "$1" | awk '
    /offloaded [0-9]+\/[0-9]+ layers to GPU/ { if (match($0, /[0-9]+\/[0-9]+/)) layers = substr($0, RSTART, RLENGTH) }
    /CUDA[0-9]+ model buffer size/   { gw += $(NF-1) }
    /CUDA[0-9]+ KV buffer size/      { gk += $(NF-1) }
    /CUDA[0-9]+ RS buffer size/      { gk += $(NF-1) }
    /CUDA[0-9]+ compute buffer size/ { gc  = $(NF-1) }
    /CPU(_Mapped|_REPACK)? model buffer size/ { cw += $(NF-1) }
    /n_ctx[ ]+=/ { if (!ctx) ctx = $NF }
    END {
      if (layers == "" && gw == 0) exit
      printf "  GPU layers %s · VRAM: weights %.2f GiB + KV %.2f GiB + compute %.2f GiB", (layers ? layers : "?"), gw/1024, gk/1024, gc/1024
      if (cw > 0) printf " · in RAM: %.2f GiB", cw/1024
      if (ctx) printf " · context %s", ctx
      printf "\n"
    }'
  if c3_have nvidia-smi; then
    nvidia-smi -i "${C3_GPU:-0}" --query-gpu=memory.used,memory.total --format=csv,noheader,nounits 2>/dev/null \
      | awk -F', *' '{ printf "  nvidia-smi: %s of %s MiB in use\n", $1, $2 }'
  fi
}

_failure_hints() { # port
  local logs
  logs=$(_instance_logs "$1" | tail -n 400)
  c3_err "llama-server did not come up. Last lines of its log:"
  echo "$logs" | tail -n 25 | sed 's/^/    /' >&2
  case $logs in
    *"out of memory"*|*"cudaMalloc failed"*|*"failed to allocate"*|*"unable to allocate"*)
      c3_note "VRAM ran out: try --ctx 16384, close other GPU programs, or a smaller quant (./c3060 list)";;
    *"unknown model architecture"*|*"unknown architecture"*)
      c3_note "this llama.cpp is too old for the model: ./c3060 install --force (or a newer C3_IMAGE)";;
    *"CUDA driver version is insufficient"*|*"no CUDA-capable device"*|*"PTX was compiled"*)
      c3_note "NVIDIA driver too old or missing: update it (570+ recommended), then ./c3060 detect";;
    *"could not select device driver"*)
      c3_note "Docker cannot reach the GPU: install the NVIDIA Container Toolkit (docs/LINUX.md)";;
    *"address already in use"*|*"bind"*"failed"*)
      c3_note "the port is taken: --port 8070, or stop the other server";;
    *"failed to load model"*|*"error loading model"*)
      c3_note "the GGUF did not load: check the log above; ./c3060 download <slug> re-verifies the file";;
  esac
  c3_note "full log: ./c3060 logs --port $1"
}

_start_native() { # port extra-args -> sets START_PID
  local port=$1 extra=$2 bin log name i n k libdir
  local -a ea
  bin=$(c3_native_bin) || c3_die "no llama-server binary"
  log="$(c3_run_dir)/p$port.log"
  ea=()
  # start from a clean slate: no stray LLAMA_ARG_* from the shell (empty ones would crash it)
  for name in $(compgen -e); do
    case $name in LLAMA_ARG_*|LLAMA_API_KEY) ea[${#ea[@]}]=-u; ea[${#ea[@]}]=$name;; esac
  done
  i=0; n=${#C3E_KEYS[@]}
  while [ "$i" -lt "$n" ]; do
    k=${C3E_KEYS[$i]}
    case $k in LLAMA_ARG_*|LLAMA_API_KEY) ea[${#ea[@]}]="$k=${C3E_VALS[$i]}";; esac
    i=$((i + 1))
  done
  libdir=$(dirname "$bin")
  ea[${#ea[@]}]="LD_LIBRARY_PATH=$libdir${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
  { echo "# c3060 launch $(date '+%Y-%m-%d %H:%M:%S'): $bin $extra"; } > "$log"
  set -f
  if c3_have setsid; then
    setsid nohup env "${ea[@]}" "$bin" $extra >> "$log" 2>&1 < /dev/null &
  else
    nohup env "${ea[@]}" "$bin" $extra >> "$log" 2>&1 < /dev/null &
  fi
  START_PID=$!
  set +f
}

_start_docker() { # port bind extra image slug -> sets START_CONTAINER
  local port=$1 bind=$2 extra=$3 image=$4 slug=$5 ctr dc nv=false
  ctr="config3060-p$port"
  dc=$(c3_file_get "$(c3_config_dir)/hardware.env" C3_DETECTED_CUDA)
  # the CUDA 12.8 image refuses drivers older than 570 unless told otherwise;
  # llama.cpp itself runs fine on older 12.x drivers
  if [ -n "$dc" ]; then
    case $dc in 12.[0-7]|12.[0-7].*) nv=true;; esac
  fi
  START_CONTAINER=$ctr
  C3_ENV_FILE="$(c3_run_dir)/p$port.env" C3_MODEL_DIR="$(c3_model_dir)" C3_BIND="$bind" C3_PORT="$port" \
  C3_EXTRA_ARGS="$extra" C3_IMAGE="$image" C3_CONTAINER="$ctr" C3_SLUG="$slug" C3_GPU="${C3_GPU:-0}" \
  C3_NVIDIA_DISABLE_REQUIRE="$nv" C3_RESTART="$(c3_env_get C3_RESTART no)" \
    c3_compose -p "$ctr" -f "$C3_ROOT/compose/llama-server.yml" up -d --force-recreate >/dev/null \
    || c3_die "docker compose failed (try: ./c3060 launch --docker --dry-run, then the printed command)"
}

_write_meta() { # port key=value...
  local f port=$1
  f="$(c3_run_dir)/p$port.meta"; shift
  : > "$f"
  while [ $# -gt 0 ]; do echo "$1" >> "$f"; shift; done
}

_wait_ready() { # port bind timeout -> 0 ready, 1 timeout, 2 died
  local url code t0=$SECONDS
  url="http://$(c3_probe_host "$2"):$1/health"
  printf '  loading the model '
  while :; do
    code=$(c3_http_code "$url" 2)
    if [ "$code" = 200 ]; then echo " ready ($((SECONDS - t0)) s)"; return 0; fi
    if ! c3_instance_alive "$1"; then echo; return 2; fi
    if [ $((SECONDS - t0)) -ge "$3" ]; then echo; return 1; fi
    printf '.'
    sleep 2
  done
}

cmd_launch() {
  local slug= eng_req= dry=0 wait=1 dl=0 ctx= port= sets= kv k v
  while [ $# -gt 0 ]; do
    case $1 in
      --native) eng_req=native;;
      --docker) eng_req=docker;;
      --ctx) ctx=$2; shift;;
      --port) port=$2; shift;;
      --set) sets="$sets
$2"; shift;;
      --download|-y|--yes) dl=1; C3_YES=1;;
      --dry-run) dry=1;;
      --no-wait) wait=0;;
      -h|--help) _launch_usage; return 0;;
      -*) c3_die "launch: unknown option $1 (./c3060 launch --help)";;
      *) [ -z "$slug" ] || c3_die "launch: one slug at a time"; slug=$1;;
    esac
    shift
  done
  c3_ensure_detected
  if [ -z "$slug" ]; then
    c3_merge; slug=$(c3_env_get C3_DEFAULT_SLUG)
    [ -n "$slug" ] || c3_die "no slug given and no default for this profile"
    c3_say "No model given: using this machine's default, ${_B}$slug${_N}"
  fi
  c3_require_slug "$slug"
  c3_merge "$slug"
  [ -n "$ctx" ] && c3_env_set LLAMA_ARG_CTX_SIZE "$ctx" "--ctx"
  [ -n "$port" ] && c3_env_set C3_PORT "$port" "--port"
  if [ -n "$sets" ]; then
    while IFS= read -r kv; do
      [ -n "$kv" ] || continue
      case $kv in *=*) ;; *) c3_die "--set needs KEY=VALUE, got '$kv'";; esac
      k=${kv%%=*}; v=${kv#*=}
      case $k in LLAMA_ARG_*|LLAMA_API_KEY|C3_*) ;; *) c3_die "--set: only LLAMA_ARG_*, LLAMA_API_KEY and C3_* keys";; esac
      if [ -z "$v" ]; then c3_env_unset "$k"; else c3_env_set "$k" "$v" "--set"; fi
    done <<EOF
$sets
EOF
  fi
  port=$(c3_env_get C3_PORT 8060)
  case $port in ''|*[!0-9]*) c3_die "port must be a number, got '$port'";; esac
  local bind alias model mmproj md engine envf extra sleep image rel
  bind=$(c3_env_get C3_BIND 127.0.0.1)
  alias=$(c3_env_get C3_ALIAS "$slug")

  if [ "$dry" = 0 ]; then
    if c3_instance_alive "$port"; then
      c3_die "port $port already runs $(c3_meta_get "$port" C3_SLUG): ./c3060 stop --port $port (or --port N for a second server)"
    fi
    [ "$(c3_http_code "http://$(c3_probe_host "$bind"):$port/health" 2)" = 000 ] \
      || c3_die "something else already answers on port $port"
    if ! c3_is_downloaded "$slug"; then
      local bytes
      bytes=$(( $(c3_file_get "$(c3_slug_path "$slug")" C3_FILE_BYTES) + $(c3_file_get "$(c3_slug_path "$slug")" C3_MMPROJ_BYTES 0) ))
      if [ "$dl" = 1 ] || c3_confirm "$slug is not downloaded yet ($(c3_human "$bytes")). Download it now?"; then
        c3_download_slug "$slug"
      else
        c3_die "download it first: ./c3060 download $slug"
      fi
    fi
  fi
  if [ "$dry" = 1 ]; then
    engine=$(c3_pick_engine "$eng_req" 2>/dev/null) || engine=${eng_req:-native}
  else
    engine=$(c3_pick_engine "$eng_req") || exit 1
  fi

  md=$(c3_model_dir)
  model=$(c3_model_path "$slug"); mmproj=$(c3_mmproj_path "$slug")
  if [ "$engine" = docker ]; then
    rel=${model#"$md"/}; c3_env_set LLAMA_ARG_MODEL "/models/$rel" "c3060"
    [ -n "$mmproj" ] && c3_env_set LLAMA_ARG_MMPROJ "/models/${mmproj#"$md"/}" "c3060"
    c3_env_unset LLAMA_ARG_HOST; c3_env_unset LLAMA_ARG_PORT
  else
    c3_env_set LLAMA_ARG_MODEL "$model" "c3060"
    [ -n "$mmproj" ] && c3_env_set LLAMA_ARG_MMPROJ "$mmproj" "c3060"
    c3_env_set LLAMA_ARG_HOST "$bind" "c3060"; c3_env_set LLAMA_ARG_PORT "$port" "c3060"
  fi
  c3_env_set LLAMA_ARG_ALIAS "$alias" "c3060"
  extra=$(c3_env_get C3_EXTRA_ARGS)
  sleep=$(c3_env_get C3_SLEEP_IDLE_SECONDS -1)
  case $sleep in ''|-*|*[!0-9]*) ;; *) extra="$extra --sleep-idle-seconds $sleep";; esac
  extra=$(c3_trim "$extra")
  image=$(c3_env_get C3_IMAGE "$C3_DEFAULT_IMAGE")

  case $bind in 127.0.0.1|localhost|::1) ;; *)
    [ -n "$(c3_env_get LLAMA_API_KEY)" ] \
      || c3_warn "C3_BIND=$bind exposes the API to your network without a key: c3060 settings set LLAMA_API_KEY=<secret>";;
  esac

  envf="$(c3_run_dir)/p$port.env"
  if [ "$dry" = 1 ]; then
    c3_step "Merged settings for $slug (engine: $engine)"
    _print_store "$C3_RUNTIME_KEYS"
    c3_step "Would run"
    if [ "$engine" = docker ]; then
      c3_say "  C3_ENV_FILE=$(c3_tilde "$envf") C3_MODEL_DIR=$(c3_tilde "$md") C3_PORT=$port C3_BIND=$bind C3_IMAGE=$image \\"
      c3_say "    docker compose -p config3060-p$port -f compose/llama-server.yml up -d"
    else
      c3_say "  $(c3_tilde "$(c3_native_bin 2>/dev/null || echo llama-server)") $extra   (settings go in as LLAMA_ARG_* environment variables)"
    fi
    return 0
  fi
  c3_env_write "$envf"

  c3_step "Starting $slug ($engine) on $bind:$port"
  START_PID=; START_CONTAINER=
  if [ "$engine" = docker ]; then
    _start_docker "$port" "$bind" "$extra" "$image" "$slug"
  else
    _start_native "$port" "$extra"
  fi
  _write_meta "$port" "C3_SLUG=$slug" "C3_ENGINE=$engine" "C3_PID=$START_PID" "C3_CONTAINER=$START_CONTAINER" \
    "C3_PORT=$port" "C3_BIND=$bind" "C3_ALIAS=$alias" "C3_STARTED=$(date '+%Y-%m-%d %H:%M:%S')" \
    "C3_MODEL_DIR=$md" "C3_ENV_FILE=$envf" "C3_IMAGE=$image" "C3_EXTRA_ARGS=$extra"
  [ "$wait" = 1 ] || { c3_ok "started; ./c3060 status shows when it is ready"; return 0; }

  local rc
  _wait_ready "$port" "$bind" "$(c3_env_get C3_START_TIMEOUT 600)"; rc=$?
  if [ "$rc" != 0 ]; then
    [ "$rc" = 1 ] && c3_err "still not ready after $(c3_env_get C3_START_TIMEOUT 600) s (it keeps loading in the background)"
    _failure_hints "$port"
    exit 1
  fi
  _load_summary "$port"
  local host url
  host=$(c3_probe_host "$bind"); url="http://$host:$port"
  c3_ok "$slug is ready"
  printf '  %-8s %s\n' "Chat UI" "$url"
  printf '  %-8s %s   model: "%s"\n' "API" "$url/v1" "$alias"
  printf '  %-8s %s\n' "Next" "./c3060 verify · ./c3060 bench · ./c3060 stop"
}

_print_store() { # regex -> KEY=VALUE  (source), secrets hidden
  local i=0 n=${#C3E_KEYS[@]} k v
  while [ "$i" -lt "$n" ]; do
    k=${C3E_KEYS[$i]}; v=${C3E_VALS[$i]}
    if [[ $k =~ $1 ]]; then
      case $k in LLAMA_API_KEY|*TOKEN*) v="(hidden)";; esac
      if [ "${#k}" -gt 40 ] || [ $(( ${#k} + ${#v} )) -gt 46 ]; then
        printf '  %s\n  %-46s %s\n' "$k=$v" "" "$_D${C3E_SRCS[$i]}$_N"
      else
        printf '  %-46s %s\n' "$k=$v" "$_D${C3E_SRCS[$i]}$_N"
      fi
    fi
    i=$((i + 1))
  done
}

# ----------------------------------------------------------------------------- stop / status / logs

_ports_from_args() { # sets PORTS from --port N | --all | <slug> | (the only instance)
  local all=0 p= s= cand n=0
  PORTS=
  while [ $# -gt 0 ]; do
    case $1 in
      --port) p=$2; shift;;
      --all|-a) all=1;;
      -f|--follow) ;;
      -*) c3_die "unknown option $1";;
      *) s=$1;;
    esac
    shift
  done
  if [ -n "$p" ]; then PORTS=$p; return; fi
  for cand in $(c3_instances); do
    if [ -n "$s" ] && [ "$(c3_meta_get "$cand" C3_SLUG)" != "$s" ]; then continue; fi
    PORTS="$PORTS $cand"; n=$((n + 1))
  done
  if [ "$all" = 0 ] && [ -z "$s" ] && [ "$n" -gt 1 ]; then
    c3_die "several servers are known ($(echo $PORTS)): pick one with --port N, or --all"
  fi
}

_stop_one() { # port
  local port=$1 engine pid ctr i
  engine=$(c3_meta_get "$port" C3_ENGINE)
  case $engine in
    native)
      pid=$(c3_meta_get "$port" C3_PID)
      if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
        case "$(ps -p "$pid" -o args= 2>/dev/null)" in
          *llama-server*) ;;
          *) c3_warn "pid $pid is no longer llama-server; not touching it"; pid=;;
        esac
      else
        pid=
      fi
      if [ -n "$pid" ]; then
        kill -TERM "$pid" 2>/dev/null
        i=0
        while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 20 ]; do sleep 1; i=$((i + 1)); done
        kill -0 "$pid" 2>/dev/null && kill -KILL "$pid" 2>/dev/null
      fi;;
    docker)
      ctr=$(c3_meta_get "$port" C3_CONTAINER)
      C3_ENV_FILE="$(c3_meta_get "$port" C3_ENV_FILE)" C3_MODEL_DIR="$(c3_meta_get "$port" C3_MODEL_DIR)" \
      C3_PORT="$port" C3_CONTAINER="$ctr" C3_IMAGE="$(c3_meta_get "$port" C3_IMAGE)" \
        c3_compose -p "$ctr" -f "$C3_ROOT/compose/$(c3_file_get "$(c3_run_dir)/p$port.meta" C3_COMPOSE llama-server.yml)" \
        down --timeout 20 >/dev/null 2>&1 || docker rm -f "$ctr" >/dev/null 2>&1;;
  esac
  rm -f "$(c3_run_dir)/p$port.meta"
  c3_ok "stopped port $port"
}

cmd_stop() {
  local p
  case ${1:-} in -h|--help) c3_say "usage: c3060 stop [--port N | --all | <slug>]"; return 0;; esac
  _ports_from_args "$@"
  [ -n "$(echo $PORTS)" ] || { c3_say "nothing is running"; return 0; }
  for p in $PORTS; do _stop_one "$p"; done
}

cmd_status() {
  local p state code props host any=0
  case ${1:-} in -h|--help) c3_say "usage: c3060 status"; return 0;; esac
  c3_step "Servers"
  for p in $(c3_instances); do
    any=1
    host=$(c3_probe_host "$(c3_meta_get "$p" C3_BIND)")
    if ! c3_instance_alive "$p"; then
      state="${_R}stopped${_N} (crashed? ./c3060 logs --port $p)"
    else
      code=$(c3_http_code "http://$host:$p/health" 2)
      case $code in
        200) state="${_G}ready${_N}";;
        503) state="${_Y}loading${_N}";;
        *) state="${_Y}starting${_N}";;
      esac
      props=$(curl -s --max-time 2 "http://$host:$p/props" 2>/dev/null)
      case $props in *'"is_sleeping":true'*|*'"is_sleeping": true'*) state="${_D}sleeping (model unloaded until the next request)${_N}";; esac
      local nctx
      nctx=$(printf '%s' "$props" | grep -o '"n_ctx": *[0-9]*' | head -n 1 | tr -dc '0-9')
      [ -n "$nctx" ] && state="$state · ctx $nctx"
    fi
    printf '  :%-5s %-30s %-7s %s\n' "$p" "$(c3_meta_get "$p" C3_SLUG)" "$(c3_meta_get "$p" C3_ENGINE)" "$state"
  done
  [ "$any" = 1 ] || c3_say "  none (start one: ./c3060 launch)"
  if c3_have nvidia-smi; then
    c3_step "GPU"
    nvidia-smi -i "${C3_GPU:-0}" --format=csv,noheader,nounits \
      --query-gpu=name,memory.used,memory.total,utilization.gpu,temperature.gpu,power.draw,clocks.sm,pstate 2>/dev/null |
      awk -F', *' '{ printf "  %s · %s/%s MiB · %s%% busy · %s°C · %s W · %s MHz · %s\n", $1, $2, $3, $4, $5, $6, $7, $8 }'
  fi
}

cmd_logs() {
  local follow=0 a p
  for a in "$@"; do case $a in -f|--follow) follow=1;; -h|--help) c3_say "usage: c3060 logs [--port N] [-f]"; return 0;; esac; done
  _ports_from_args "$@"
  p=$(echo $PORTS | awk '{print $1}')
  if [ -z "$p" ]; then
    for a in "$C3_ROOT"/.run/p*.log; do [ -f "$a" ] && p=$(basename "$a" .log) && p=${p#p}; done
    [ -n "$p" ] || c3_die "no logs yet"
  fi
  if [ "$(c3_meta_get "$p" C3_ENGINE)" = docker ]; then
    if [ "$follow" = 1 ]; then docker logs -f --tail 100 "$(c3_meta_get "$p" C3_CONTAINER)"
    else docker logs --tail 100 "$(c3_meta_get "$p" C3_CONTAINER)" 2>&1; fi
  else
    if [ "$follow" = 1 ]; then tail -n 100 -f "$(c3_run_dir)/p$p.log"
    else tail -n 100 "$(c3_run_dir)/p$p.log"; fi
  fi
}

# ----------------------------------------------------------------------------- router

cmd_router() {
  local eng_req= port=8060 max=1 helpers=0 dry=0 ini slug f name md engine n=0 i k v sleep extra mp mm bind key image
  while [ $# -gt 0 ]; do
    case $1 in
      --native) eng_req=native;;
      --docker) eng_req=docker;;
      --port) port=$2; shift;;
      --max) max=$2; shift;;
      --with-helpers) helpers=1;;
      --dry-run) dry=1;;
      -h|--help)
        cat <<'EOF'
usage: c3060 router [--port 8060] [--max 1] [--native|--docker] [--with-helpers] [--dry-run]
  One llama-server that serves every downloaded chat model under its own name
  and swaps them on demand: pick a model in Open WebUI and it loads; with
  --max 1 the previous one is unloaded first, so a 6 GB card is never shared.
  FIM and embedding slugs are left out unless --with-helpers.
EOF
        return 0;;
      *) c3_die "router: unknown option $1";;
    esac
    shift
  done
  c3_ensure_detected
  c3_merge
  if [ "$dry" = 1 ]; then
    engine=$(c3_pick_engine "$eng_req" 2>/dev/null) || engine=${eng_req:-native}
  else
    engine=$(c3_pick_engine "$eng_req") || exit 1
  fi
  if [ "$dry" = 0 ] && c3_instance_alive "$port"; then c3_die "port $port is busy: ./c3060 stop --port $port"; fi
  md=$(c3_model_dir)
  ini="$(c3_run_dir)/router-$engine.ini"
  {
    echo "; generated by c3060 router $(date '+%Y-%m-%d %H:%M:%S'): one section per downloaded slug,"
    echo "; each with the fully merged settings (base < profile < detect < slug < settings)"
    echo "version = 1"
  } > "$ini"
  for slug in $(c3_slugs); do
    c3_is_downloaded "$slug" || continue
    f=$(c3_slug_path "$slug")
    if [ "$helpers" = 0 ]; then
      case ",$(c3_file_get "$f" C3_PICK)," in *,fim,*|*,embed,*) continue;; esac
    fi
    c3_merge "$slug"
    name=$(c3_env_get C3_ALIAS "$slug")
    mp=$(c3_model_path "$slug"); mm=$(c3_mmproj_path "$slug")
    if [ "$engine" = docker ]; then
      mp="/models/${mp#"$md"/}"
      [ -n "$mm" ] && mm="/models/${mm#"$md"/}"
    fi
    {
      echo
      echo "[$name]"
      echo "model = $mp"
      [ -n "$mm" ] && echo "mmproj = $mm"
      i=0
      while [ "$i" -lt "${#C3E_KEYS[@]}" ]; do
        k=${C3E_KEYS[$i]}; v=${C3E_VALS[$i]}; i=$((i + 1))
        case $k in
          LLAMA_ARG_HOST|LLAMA_ARG_PORT|LLAMA_ARG_ALIAS|LLAMA_ARG_MODEL|LLAMA_ARG_MMPROJ) continue;;
          LLAMA_ARG_*) echo "$k = $v";;
        esac
      done
    } >> "$ini"
    n=$((n + 1))
  done
  [ "$n" -gt 0 ] || c3_die "no chat model is downloaded yet: ./c3060 download <slug>"

  c3_merge
  bind=$(c3_env_get C3_BIND 127.0.0.1)
  key=$(c3_env_get LLAMA_API_KEY)
  image=$(c3_env_get C3_IMAGE "$C3_DEFAULT_IMAGE")
  if [ "$engine" = docker ]; then extra="--models-preset /config/router.ini"; else extra="--models-preset $ini"; fi
  extra="$extra --models-max $max"
  sleep=$(c3_env_get C3_SLEEP_IDLE_SECONDS -1)
  case $sleep in ''|-*|*[!0-9]*) ;; *) extra="$extra --sleep-idle-seconds $sleep";; esac
  if [ "$dry" = 1 ]; then
    c3_step "Router preset with $n model(s): $(c3_tilde "$ini")"
    sed 's/^/  /' "$ini"
    c3_step "Would run"
    c3_say "  llama-server $extra"
    return 0
  fi
  case $ini in *" "*)
    [ "$engine" = native ] && c3_die "the preset path contains a space ($ini): move the config-3060 folder to a path without spaces";;
  esac

  # the router process itself gets only host/port/key; every model setting is in the preset
  c3_env_reset
  [ -n "$key" ] && c3_env_set LLAMA_API_KEY "$key"
  if [ "$engine" = native ]; then
    c3_env_set LLAMA_ARG_HOST "$bind"; c3_env_set LLAMA_ARG_PORT "$port"
  fi
  c3_env_write "$(c3_run_dir)/p$port.env"
  c3_step "Starting the model router on $bind:$port ($n models, at most $max loaded at a time)"
  START_PID=; START_CONTAINER=
  if [ "$engine" = native ]; then
    _start_native "$port" "$extra"
  else
    START_CONTAINER="config3060-p$port"
    C3_ENV_FILE="$(c3_run_dir)/p$port.env" C3_MODEL_DIR="$md" C3_BIND="$bind" C3_PORT="$port" \
    C3_EXTRA_ARGS="$extra" C3_IMAGE="$image" \
    C3_CONTAINER="$START_CONTAINER" C3_ROUTER_INI="$ini" C3_GPU="${C3_GPU:-0}" \
      c3_compose -p "$START_CONTAINER" -f "$C3_ROOT/compose/router.yml" up -d --force-recreate >/dev/null \
      || c3_die "docker compose failed"
  fi
  _write_meta "$port" "C3_SLUG=router" "C3_ENGINE=$engine" "C3_PID=$START_PID" "C3_CONTAINER=$START_CONTAINER" \
    "C3_PORT=$port" "C3_BIND=$bind" "C3_STARTED=$(date '+%Y-%m-%d %H:%M:%S')" "C3_MODEL_DIR=$md" \
    "C3_ENV_FILE=$(c3_run_dir)/p$port.env" "C3_COMPOSE=router.yml" "C3_ROUTER_INI=$ini"
  if _wait_ready "$port" "$bind" 120; then
    c3_ok "router is up: http://$(c3_probe_host "$bind"):$port/v1 (a model loads on its first request)"
    curl -s --max-time 3 "http://$(c3_probe_host "$bind"):$port/v1/models" | grep -o '"id":"[^"]*"' | sed 's/"id":"/  • /; s/"$//'
  else
    _failure_hints "$port"
    exit 1
  fi
}
