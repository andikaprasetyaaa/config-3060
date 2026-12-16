# shellcheck shell=bash
# =============================================================================
# config-3060 shared helpers, sourced by ./c3060
#
# Bash 3.2 compatible on purpose (macOS ships it; Linux has 5.x): no
# associative arrays, no mapfile, no ${var,,}, no `set -u` (bash < 4.4 treats
# an empty "${array[@]}" as unbound).
#
# The env-file rules implemented here are the same as tools/c3lib.py and
# windows/lib/Config3060.psm1:
#   * one KEY=VALUE per line, KEY matches [A-Za-z_][A-Za-z0-9_]*
#   * a line whose first non-blank character is '#' is a comment
#   * no inline comments: '#' inside a value is part of the value
#   * one pair of matching outer quotes ('...' or "...") is stripped
#   * no escapes, no variable expansion
#   * an empty value removes the key when files are merged
# =============================================================================

C3_VERSION="0.1.0"
C3_LLAMACPP_BUILD="b12977"            # llama.cpp release the catalog is tested against
C3_LLAMACPP_VERSION="v1.1.1"          # same build, as named by the Docker image tags
C3_DEFAULT_IMAGE="ghcr.io/ggml-org/llama.cpp:server-cuda12-v1.1.1"
C3_UA="config-3060/${C3_VERSION}"

# ----------------------------------------------------------------------------- output

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-}" != dumb ]; then
  _B=$'\033[1m'; _D=$'\033[2m'; _R=$'\033[31m'; _G=$'\033[32m'; _Y=$'\033[33m'; _C=$'\033[36m'; _N=$'\033[0m'
else
  _B=; _D=; _R=; _G=; _Y=; _C=; _N=
fi

c3_say()  { printf '%s\n' "$*"; }
c3_step() { printf '%s==>%s %s%s%s\n' "$_C" "$_N" "$_B" "$*" "$_N"; }
c3_ok()   { printf '  %s✓%s %s\n' "$_G" "$_N" "$*"; }
c3_note() { printf '  %s•%s %s\n' "$_D" "$_N" "$*"; }
c3_warn() { printf '  %s!%s %s\n' "$_Y" "$_N" "$*" >&2; }
c3_err()  { printf '%s✗ %s%s\n' "$_R" "$*" "$_N" >&2; }
c3_die()  { c3_err "$*"; exit 1; }
c3_dim()  { printf '%s%s%s\n' "$_D" "$*" "$_N"; }

c3_have() { command -v "$1" >/dev/null 2>&1; }

c3_confirm() { # question; honours C3_YES=1 / --yes
  [ "${C3_YES:-0}" = 1 ] && return 0
  [ -t 0 ] || return 1
  local a
  printf '%s [y/N] ' "$1"
  read -r a || return 1
  case $a in y|Y|yes|YES|Yes) return 0;; esac
  return 1
}

# ----------------------------------------------------------------------------- platform & paths

c3_os() { # linux | wsl | macos | other
  case "$(uname -s 2>/dev/null)" in
    Linux)
      if grep -qi microsoft /proc/version 2>/dev/null || [ -e /proc/sys/fs/binfmt_misc/WSLInterop ]; then
        echo wsl
      else
        echo linux
      fi;;
    Darwin) echo macos;;
    *) echo other;;
  esac
}

c3_config_dir() {
  if [ -n "${C3_CONFIG_DIR:-}" ]; then echo "$C3_CONFIG_DIR"; return; fi
  echo "${XDG_CONFIG_HOME:-$HOME/.config}/config-3060"
}

c3_data_dir() {
  if [ -n "${C3_DATA_DIR:-}" ]; then echo "$C3_DATA_DIR"; return; fi
  echo "${XDG_DATA_HOME:-$HOME/.local/share}/config-3060"
}

c3_run_dir() {
  mkdir -p "$C3_ROOT/.run" 2>/dev/null
  echo "$C3_ROOT/.run"
}

c3_model_dir() {
  local d
  if [ -n "${C3_MODEL_DIR:-}" ]; then d=$C3_MODEL_DIR
  else d=$(c3_file_get "$(c3_config_dir)/settings.env" C3_MODEL_DIR)
  fi
  [ -n "$d" ] || d="$(c3_data_dir)/models"
  case $d in "~"/*) d="$HOME/${d#\~/}";; esac
  echo "$d"
}

c3_repo_dirname() { echo "$1" | sed 's#/#__#g'; }

c3_tilde() { # print a path with $HOME shortened to ~ (for logs and reports)
  case $1 in "$HOME"/*) echo "~/${1#"$HOME"/}";; *) echo "$1";; esac
}

c3_python() {
  local p
  for p in python3 python; do
    if c3_have "$p" && "$p" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 8) else 1)' 2>/dev/null; then
      echo "$p"; return 0
    fi
  done
  return 1
}

c3_need_python() {
  C3_PY=$(c3_python) || c3_die "this command needs Python 3.8+ (sudo apt install python3)"
}

c3_human() { # bytes -> "3.5 GB"
  awk -v b="${1:-0}" 'BEGIN { if (b >= 1e9) printf "%.1f GB", b/1e9; else if (b >= 1e6) printf "%.0f MB", b/1e6; else printf "%d B", b }'
}

c3_sha256() { # file -> hex digest
  if c3_have sha256sum; then sha256sum "$1" | awk '{print $1}'
  elif c3_have shasum; then shasum -a 256 "$1" | awk '{print $1}'
  else c3_die "need sha256sum or shasum"
  fi
}

c3_file_size() { # portable stat
  if [ ! -e "$1" ]; then echo 0; return; fi
  wc -c < "$1" | tr -d ' '
}

c3_free_bytes() { # free space on the filesystem holding $1
  local d=$1
  while [ ! -d "$d" ]; do d=$(dirname "$d"); done
  df -Pk "$d" 2>/dev/null | awk 'NR==2 { printf "%.0f", $4 * 1024 }'
}

c3_curl() { curl -A "$C3_UA" "$@"; }

c3_http_code() { # url -> HTTP status code ("000" when unreachable)
  curl -s -o /dev/null -w '%{http_code}' --max-time "${2:-3}" "$1" 2>/dev/null || true
}

# ----------------------------------------------------------------------------- env store
# One merged store at a time: three parallel arrays (key, value, where it came from).

C3E_KEYS=(); C3E_VALS=(); C3E_SRCS=(); C3E_I=-1; C3E_SRC="?"

c3_env_reset() { C3E_KEYS=(); C3E_VALS=(); C3E_SRCS=(); }

c3_env_find() { # key -> sets C3E_I, returns 1 when absent
  local i=0 n=${#C3E_KEYS[@]}
  while [ "$i" -lt "$n" ]; do
    if [ "${C3E_KEYS[$i]}" = "$1" ]; then C3E_I=$i; return 0; fi
    i=$((i + 1))
  done
  C3E_I=-1
  return 1
}

c3_env_set() { # key value [source]
  if c3_env_find "$1"; then
    C3E_VALS[$C3E_I]=$2
    C3E_SRCS[$C3E_I]=${3:-$C3E_SRC}
  else
    local n=${#C3E_KEYS[@]}
    C3E_KEYS[$n]=$1
    C3E_VALS[$n]=$2
    C3E_SRCS[$n]=${3:-$C3E_SRC}
  fi
}

c3_env_unset() {
  c3_env_find "$1" || return 0
  local i=0 n=${#C3E_KEYS[@]} drop=$C3E_I
  local -a k v s
  k=(); v=(); s=()
  while [ "$i" -lt "$n" ]; do
    if [ "$i" -ne "$drop" ]; then
      k[${#k[@]}]=${C3E_KEYS[$i]}; v[${#v[@]}]=${C3E_VALS[$i]}; s[${#s[@]}]=${C3E_SRCS[$i]}
    fi
    i=$((i + 1))
  done
  C3E_KEYS=("${k[@]}"); C3E_VALS=("${v[@]}"); C3E_SRCS=("${s[@]}")
}

c3_env_get() { # key [default]
  if c3_env_find "$1"; then printf '%s' "${C3E_VALS[$C3E_I]}"; else printf '%s' "${2:-}"; fi
}

c3_env_has() { c3_env_find "$1"; }

c3_trim() { # trims leading/trailing whitespace of $1
  local s=$1
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

c3_env_load() { # file [optional] [source-label]
  local file=$1 line key val n=0 re='^[A-Za-z_][A-Za-z0-9_]*$'
  if [ ! -f "$file" ]; then
    [ "${2:-}" = optional ] && return 0
    c3_die "missing file: $file"
  fi
  C3E_SRC=${3:-$(c3_tilde "$file")}
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    [ "$n" = 1 ] && line=${line#$'\xef\xbb\xbf'}
    line=${line%$'\r'}
    line=$(c3_trim "$line")
    case $line in ''|'#'*) continue;; esac
    case $line in *=*) ;; *) c3_die "$file:$n: expected KEY=VALUE, got: $line";; esac
    key=$(c3_trim "${line%%=*}")
    val=$(c3_trim "${line#*=}")
    [[ $key =~ $re ]] || c3_die "$file:$n: invalid key '$key'"
    if [ "${#val}" -ge 2 ]; then
      case $val in
        \"*\") val=${val:1:$((${#val} - 2))};;
        \'*\') val=${val:1:$((${#val} - 2))};;
      esac
    fi
    if [ -z "$val" ]; then c3_env_unset "$key"; else c3_env_set "$key" "$val"; fi
  done < "$file"
}

c3_env_load_shell() { # top layer: LLAMA_ARG_*, LLAMA_API_KEY and C3_* from the environment
  local name val
  C3E_SRC="shell environment"
  for name in $(compgen -e); do
    case $name in LLAMA_ARG_*|LLAMA_API_KEY|C3_*) ;; *) continue;; esac
    case $name in C3_CONFIG_DIR|C3_DATA_DIR|C3_ROOT) continue;; esac
    val=${!name}
    if [ -z "$val" ]; then c3_env_unset "$name"; else c3_env_set "$name" "$val"; fi
  done
}

c3_file_get() { # file key [default] -> value of the last KEY= line (quotes stripped)
  local file=$1 key=$2 v
  [ -f "$file" ] || { printf '%s' "${3:-}"; return 0; }
  v=$(sed -n "s/^[[:space:]]*$key[[:space:]]*=[[:space:]]*//p" "$file" | tail -n 1 | tr -d '\r')
  v=$(c3_trim "$v")
  case $v in \"*\"|\'*\') [ "${#v}" -ge 2 ] && v=${v:1:$((${#v} - 2))};; esac
  printf '%s' "${v:-${3:-}}"
}

c3_env_write() { # file [prefix-regex]  writes the store (filtered) in a format Docker's env_file also reads
  local file=$1 filter=${2:-'^(LLAMA_ARG_|LLAMA_API_KEY$)'} i=0 n=${#C3E_KEYS[@]} k v
  : > "$file" || c3_die "cannot write $file"
  chmod 600 "$file" 2>/dev/null
  {
    echo "# generated by c3060 $(date '+%Y-%m-%d %H:%M:%S'); do not edit, it is rewritten on every launch"
    while [ "$i" -lt "$n" ]; do
      k=${C3E_KEYS[$i]}; v=${C3E_VALS[$i]}
      i=$((i + 1))
      [[ $k =~ $filter ]] || continue
      case $v in
        *\'*) c3_die "$k: values containing a single quote are not supported";;
      esac
      if [[ $v =~ ^[A-Za-z0-9_./:,+=@%-]*$ ]]; then
        printf '%s=%s\n' "$k" "$v"
      else
        # single quotes: Docker reads the value literally ($, #, spaces stay as-is)
        printf "%s='%s'\n" "$k" "$v"
      fi
    done
  } >> "$file"
}

# ----------------------------------------------------------------------------- catalog

c3_slug_valid() {
  local re='^[a-z0-9][a-z0-9._-]*/[a-z0-9][a-z0-9._-]*$'
  [[ $1 =~ $re ]]
}

c3_slug_path() { echo "$C3_ROOT/models/${1%%/*}/${1#*/}.env"; }

c3_slug_exists() { c3_slug_valid "$1" && [ -f "$(c3_slug_path "$1")" ]; }

c3_slugs() { # all slugs, sorted
  local f m v
  for f in "$C3_ROOT"/models/*/*.env; do
    [ -f "$f" ] || continue
    m=$(basename "$(dirname "$f")"); v=$(basename "$f" .env)
    echo "$m/$v"
  done
}

c3_require_slug() {
  [ -n "$1" ] || c3_die "which model? Run ./c3060 list to see the slugs"
  c3_slug_valid "$1" || c3_die "'$1' is not a slug (format: <model>/<variant>, e.g. qwen3.5-4b/q6k)"
  if [ ! -f "$(c3_slug_path "$1")" ]; then
    local near
    near=$(c3_slugs | grep -F "${1%%/*}/" | tr '\n' ' ')
    [ -n "$near" ] && c3_die "no slug '$1'. Variants of ${1%%/*}: $near"
    c3_die "no slug '$1'. Run ./c3060 list"
  fi
}

c3_model_path() { # slug -> host path of the main GGUF (from the slug file only)
  local f repo file
  f=$(c3_slug_path "$1")
  repo=$(c3_file_get "$f" C3_HF_REPO); file=$(c3_file_get "$f" C3_HF_FILE)
  echo "$(c3_model_dir)/$(c3_repo_dirname "$repo")/$file"
}

c3_mmproj_path() { # slug -> host path of the mmproj, or empty
  local f repo mm
  f=$(c3_slug_path "$1")
  mm=$(c3_file_get "$f" C3_MMPROJ_FILE)
  [ -n "$mm" ] || return 0
  repo=$(c3_file_get "$f" C3_HF_REPO)
  echo "$(c3_model_dir)/$(c3_repo_dirname "$repo")/$mm"
}

c3_is_downloaded() { # slug -> 0 when the GGUF (and mmproj) are complete
  local f want mp
  f=$(c3_slug_path "$1")
  want=$(c3_file_get "$f" C3_FILE_BYTES)
  [ "$(c3_file_size "$(c3_model_path "$1")")" = "${want:-x}" ] || return 1
  mp=$(c3_mmproj_path "$1")
  if [ -n "$mp" ]; then
    want=$(c3_file_get "$f" C3_MMPROJ_BYTES)
    [ "$(c3_file_size "$mp")" = "${want:-x}" ] || return 1
  fi
  return 0
}

# ----------------------------------------------------------------------------- hardware profile

c3_profile_id() { # profile chosen by: shell env > settings > detect > fallback
  local p=${C3_HW_PROFILE:-}
  [ -n "$p" ] || p=$(c3_file_get "$(c3_config_dir)/settings.env" C3_HW_PROFILE)
  [ -n "$p" ] || p=$(c3_file_get "$(c3_config_dir)/hardware.env" C3_HW_PROFILE)
  [ -n "$p" ] || p=rtx3060-laptop-6gb
  [ -f "$C3_ROOT/profiles/hardware/$p.env" ] || c3_die "unknown hardware profile '$p' (see profiles/hardware/)"
  echo "$p"
}

c3_merge() { # [slug] -> fills the store: base < profile < hardware.env < slug < settings < shell
  local slug=${1:-} prof cfg
  prof=$(c3_profile_id) || exit 1
  cfg=$(c3_config_dir)
  c3_env_reset
  c3_env_load "$C3_ROOT/profiles/base.env" "" "profiles/base.env"
  c3_env_load "$C3_ROOT/profiles/hardware/$prof.env" "" "profiles/hardware/$prof.env"
  c3_env_load "$cfg/hardware.env" optional "hardware.env (c3060 detect)"
  [ -n "$slug" ] && c3_env_load "$(c3_slug_path "$slug")" "" "models/$slug.env"
  c3_env_load "$cfg/settings.env" optional "settings.env (c3060 settings)"
  c3_env_load_shell
}

# ----------------------------------------------------------------------------- instances
# One llama-server per port. State lives in .run/p<port>.{meta,env,log,pid}.

c3_meta_get() { c3_file_get "$(c3_run_dir)/p$1.meta" "$2"; }

c3_instances() { # ports with a meta file
  local f
  for f in "$C3_ROOT"/.run/p*.meta; do
    [ -f "$f" ] || continue
    f=$(basename "$f" .meta); echo "${f#p}"
  done
}

c3_instance_alive() { # port -> 0 when its process/container runs
  local port=$1 engine pid ctr
  engine=$(c3_meta_get "$port" C3_ENGINE)
  case $engine in
    native)
      pid=$(c3_meta_get "$port" C3_PID)
      [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null;;
    docker)
      ctr=$(c3_meta_get "$port" C3_CONTAINER)
      [ "$(docker inspect -f '{{.State.Running}}' "$ctr" 2>/dev/null)" = true ];;
    *) return 1;;
  esac
}

c3_probe_host() { # bind address -> address to probe from this machine
  case $1 in ''|0.0.0.0|'*'|::) echo 127.0.0.1;; *) echo "$1";; esac
}
