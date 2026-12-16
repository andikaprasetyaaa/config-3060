#!/usr/bin/env bash
# =============================================================================
# config-3060 shell tests — no GPU, no network. Run: bash tests/test_cli.sh
# Works with bash 3.2 (macOS) and 5.x (Linux).
# =============================================================================
C3_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/c3test.XXXXXX")
export C3_CONFIG_DIR="$TMP/config" C3_DATA_DIR="$TMP/data" NO_COLOR=1
unset C3_MODEL_DIR C3_HW_PROFILE C3_LLAMA_SERVER LLAMA_API_KEY
for v in $(compgen -e | grep '^LLAMA_ARG_'); do unset "$v"; done
. "$C3_ROOT/scripts/lib/common.sh"
. "$C3_ROOT/scripts/lib/detect.sh"
. "$C3_ROOT/scripts/lib/models.sh"
. "$C3_ROOT/scripts/lib/server.sh"
. "$C3_ROOT/scripts/lib/misc.sh"

PASS=0; FAIL=0
eq() { # name expected actual
  if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL %s\n  expected: [%s]\n  actual:   [%s]\n' "$1" "$2" "$3"; fi
}
cleanup() { if [ -n "${SRV:-}" ]; then kill "$SRV" 2>/dev/null; wait "$SRV" 2>/dev/null; fi; rm -rf "$TMP"; }
trap cleanup EXIT

# --------------------------------------------------------------- env parsing
printf '\xef\xbb\xbfA=1\r\n# comment\n  B = two words  \nC="quoted # not a comment"\nD='"'"'single'"'"'\nE=\nF=x=y\nG="\n' > "$TMP/a.env"
c3_env_reset; c3_env_set E keep; c3_env_load "$TMP/a.env"
eq "BOM + CRLF"          "1" "$(c3_env_get A)"
eq "trim around ="       "two words" "$(c3_env_get B)"
eq "double quotes"       "quoted # not a comment" "$(c3_env_get C)"
eq "single quotes"       "single" "$(c3_env_get D)"
eq "empty value unsets"  "absent" "$(c3_env_has E && echo present || echo absent)"
eq "= inside value"      "x=y" "$(c3_env_get F)"
eq "lone quote kept"     '"' "$(c3_env_get G)"
eq "order kept"          "A B C D F G" "$(echo ${C3E_KEYS[@]})"
printf 'BAD-KEY=1\n' > "$TMP/bad.env"
eq "invalid key dies"    "1" "$( (c3_env_load "$TMP/bad.env") >/dev/null 2>&1; echo $?)"

# --------------------------------------------------------------- python parser agrees
if PY=$(c3_python); then
  got=$("$PY" -c "import sys; sys.path.insert(0, '$C3_ROOT/tools'); import c3lib; d = c3lib.parse_env_file('$TMP/a.env'); print('|'.join(k + '=' + v for k, v in d.items() if v))")
  eq "python parser agrees" "A=1|B=two words|C=quoted # not a comment|D=single|F=x=y|G=\"" "$got"
fi

# --------------------------------------------------------------- writer quoting (docker env_file)
c3_env_reset
c3_env_set LLAMA_ARG_A plain; c3_env_set LLAMA_ARG_B 'has space'; c3_env_set LLAMA_ARG_C 'cost$5 #1'; c3_env_set C3_X skip
c3_env_write "$TMP/out.env"
eq "writer plain"   "LLAMA_ARG_A=plain" "$(grep '^LLAMA_ARG_A=' "$TMP/out.env")"
eq "writer quotes"  "LLAMA_ARG_B='has space'" "$(grep '^LLAMA_ARG_B=' "$TMP/out.env")"
eq "writer literal" "LLAMA_ARG_C='cost\$5 #1'" "$(grep '^LLAMA_ARG_C=' "$TMP/out.env")"
eq "writer filters" "0" "$(grep -c '^C3_X' "$TMP/out.env")"
c3_env_reset; c3_env_load "$TMP/out.env"
eq "round trip"     'cost$5 #1' "$(c3_env_get LLAMA_ARG_C)"

# --------------------------------------------------------------- merge order
mkdir -p "$C3_CONFIG_DIR"
printf 'C3_HW_PROFILE=legion5-gen7-rtx3060\nLLAMA_ARG_CACHE_RAM=4096\n' > "$C3_CONFIG_DIR/hardware.env"
printf 'LLAMA_ARG_CTX_SIZE=8192\nLLAMA_ARG_CACHE_TYPE_K=\n' > "$C3_CONFIG_DIR/settings.env"
LLAMA_ARG_TOP_K=7 c3_merge qwen3.5-4b/q6k
eq "profile picked from hardware.env" "legion5-gen7-rtx3060" "$(c3_profile_id)"
eq "profile layer"      "512"  "$(c3_env_get LLAMA_ARG_FIT_TARGET)"
eq "hardware.env layer" "4096" "$(c3_env_get LLAMA_ARG_CACHE_RAM)"
eq "settings > slug"    "8192" "$(c3_env_get LLAMA_ARG_CTX_SIZE)"
eq "settings unsets"    "absent" "$(c3_env_has LLAMA_ARG_CACHE_TYPE_K && echo present || echo absent)"
eq "slug value kept"    "q8_0" "$(c3_env_get LLAMA_ARG_CACHE_TYPE_V)"
eq "shell wins"         "7"    "$(c3_env_get LLAMA_ARG_TOP_K)"
rm -f "$C3_CONFIG_DIR/settings.env"

# --------------------------------------------------------------- catalog helpers
eq "slug valid"     "0" "$(c3_slug_valid qwen3.5-4b/q6k; echo $?)"
eq "slug invalid"   "1" "$(c3_slug_valid 'Qwen/Bad Slug'; echo $?)"
eq "every slug file parses" "0" "$(for s in $(c3_slugs); do (c3_env_reset; c3_env_load "$(c3_slug_path "$s")") || exit 1; done; echo $?)"
eq "default slugs exist" "" "$(for f in "$C3_ROOT"/profiles/hardware/*.env; do s=$(c3_file_get "$f" C3_DEFAULT_SLUG); c3_slug_exists "$s" || echo "$f"; done)"
eq "file_get default" "0" "$(c3_file_get "$(c3_slug_path qwen3.5-4b/q6k)" C3_MMPROJ_BYTES 0)"
eq "file_get value"   "unsloth/Qwen3.5-4B-GGUF" "$(c3_file_get "$(c3_slug_path qwen3.5-4b/q6k)" C3_HF_REPO)"

# --------------------------------------------------------------- Legion generation
eq "gen6 AMD"     "6" "$(c3_legion_gen 'LENOVO Legion 5 15ACH6H')"
eq "gen6 Intel"   "6" "$(c3_legion_gen 'LENOVO Legion 5 Pro 16ITH6H')"
eq "gen7 AMD"     "7" "$(c3_legion_gen 'LENOVO Legion 5 15ARH7H')"
eq "gen7 Intel"   "7" "$(c3_legion_gen 'LENOVO Legion 5i Pro 16IAH7H')"
eq "not a Legion" ""  "$(c3_legion_gen 'LENOVO IdeaPad Gaming 3 15ACH6')"
eq "China R7000P 2021" "6" "$(c3_legion_gen 'LENOVO Legion R7000P2021H')"
eq "China Y9000P 2022"  "7" "$(c3_legion_gen 'LENOVO Legion Y9000P 2022')"
eq "Legion 7 2021 is not a 5" "" "$(c3_legion_gen 'LENOVO Legion 7 16ACHg6')"
DET_VENDOR=LENOVO; DET_PRODUCT="Legion 5 15ACH6H"; DET_GPU="NVIDIA GeForce RTX 3060 Laptop GPU"; DET_VRAM=6144
_det_pick_profile; eq "profile gen6" "legion5-gen6-rtx3060" "$DET_PROFILE_ID"
DET_PRODUCT="Legion 5 15IAH7H"; _det_pick_profile; eq "profile gen7" "legion5-gen7-rtx3060" "$DET_PROFILE_ID"
DET_PRODUCT="Some Laptop"; _det_pick_profile; eq "generic laptop" "rtx3060-laptop-6gb" "$DET_PROFILE_ID"
DET_GPU="NVIDIA GeForce RTX 3060"; DET_VRAM=12288; _det_pick_profile; eq "desktop 12GB" "rtx3060-12gb" "$DET_PROFILE_ID"
DET_VRAM=8192; _det_pick_profile; eq "desktop 8GB" "rtx3060-8gb" "$DET_PROFILE_ID"
DET_GPU="NVIDIA GeForce RTX 3060 Ti"; _det_pick_profile; eq "3060 Ti" "rtx3060ti-8gb" "$DET_PROFILE_ID"

# --------------------------------------------------------------- download: resume + sha256
if [ -n "${PY:-}" ] && c3_have curl; then
  mkdir -p "$TMP/srv"
  "$PY" -c "import os; open('$TMP/srv/m.gguf','wb').write(os.urandom(3 * 1024 * 1024 + 123))"
  SHA=$(c3_sha256 "$TMP/srv/m.gguf"); SIZE=$(c3_file_size "$TMP/srv/m.gguf")
  PORT=$(( 20000 + RANDOM % 20000 ))
  "$PY" "$C3_ROOT/tests/fixtures/range_server.py" "$TMP/srv" "$PORT" --fail-after 1000000 & SRV=$!
  i=0; while [ "$(c3_http_code "http://127.0.0.1:$PORT/x/resolve/r/m.gguf" 1)" = 000 ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
  export HF_ENDPOINT="http://127.0.0.1:$PORT"
  out=$( (_dl_file test/repo rev m.gguf "$SHA" "$SIZE" "$TMP/models/test__repo") 2>&1 )
  eq "download completes after a dropped connection" "$SIZE" "$(c3_file_size "$TMP/models/test__repo/m.gguf")"
  eq "sha marker written" "$SHA" "$(cat "$TMP/models/test__repo/.m.gguf.sha256" 2>/dev/null)"
  out=$( (_dl_file test/repo rev m.gguf "$SHA" "$SIZE" "$TMP/models/test__repo") 2>&1 )
  eq "second run skips" "1" "$(echo "$out" | grep -c 'already downloaded')"
  out=$( (_dl_file test/repo rev m.gguf "0000000000000000000000000000000000000000000000000000000000000000" "$SIZE" "$TMP/models/bad") 2>&1 )
  eq "bad sha is rejected" "0" "$(ls "$TMP/models/bad" 2>/dev/null | grep -c 'm.gguf')"
  unset HF_ENDPOINT
fi

echo "passed $PASS, failed $FAIL"
[ "$FAIL" = 0 ]
