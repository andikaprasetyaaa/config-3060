# shellcheck shell=bash
# =============================================================================
# c3060 list | show | download | models | rm — the model catalog on disk
# =============================================================================

_hw_budget() { # -> HW_VRAM_MIB HW_RAM_MIB HW_PROFILE (detected values win over the profile)
  local cfg prof
  cfg=$(c3_config_dir)
  HW_PROFILE=$(c3_profile_id) || exit 1
  prof="$C3_ROOT/profiles/hardware/$HW_PROFILE.env"
  HW_VRAM_MIB=$(c3_file_get "$cfg/hardware.env" C3_DETECTED_VRAM_MIB)
  [ -n "$HW_VRAM_MIB" ] || HW_VRAM_MIB=$(c3_file_get "$prof" C3_HW_VRAM_MIB)
  HW_RAM_MIB=$(c3_file_get "$cfg/hardware.env" C3_DETECTED_RAM_MIB)
  [ -n "$HW_RAM_MIB" ] || HW_RAM_MIB=$(( $(c3_file_get "$prof" C3_HW_RAM_GB) * 1024 ))
}

_slug_fits() { # slugfile -> 0 when VRAM and VRAM+RAM requirements are met
  local f=$1 v m
  v=$(c3_file_get "$f" C3_MIN_VRAM_MIB); m=$(c3_file_get "$f" C3_MIN_MEM_GB)
  [ "${v:-0}" -le "$HW_VRAM_MIB" ] || return 1
  # VRAM + RAM, in GB as the catalog states them (1 GB = 1000 MiB is close enough here)
  [ $(( ${m:-0} * 1000 )) -le $(( HW_VRAM_MIB + HW_RAM_MIB )) ] || return 1
}

cmd_list() {
  local all=0 pick= only_dl=0 slug f size ctx picks title mark star shown=0 hidden=0 def st
  while [ $# -gt 0 ]; do
    case $1 in
      --all|-a) all=1;;
      --pick) pick=$2; shift;;
      --downloaded|-d) only_dl=1;;
      -h|--help)
        c3_say "usage: c3060 list [--all] [--pick NAME] [--downloaded]"
        c3_say "  picks: default daily quality vision fast bigbrain battery coding fim embed reasoning longctx"
        return 0;;
      *) c3_die "list: unknown option $1";;
    esac
    shift
  done
  _hw_budget
  def=$(c3_merge >/dev/null; c3_env_get C3_DEFAULT_SLUG)
  c3_step "Models for $HW_PROFILE ($HW_VRAM_MIB MiB VRAM + $(awk -v m="$HW_RAM_MIB" 'BEGIN { printf "%.0f", m / 1024 }') GiB RAM)"
  printf "  %s%-30s %7s %5s  %-22s %s  %s%s\n" "$_D" "SLUG" "SIZE" "CTX" "GOOD FOR" " " "WHAT" "$_N"
  for slug in $(c3_slugs); do
    f=$(c3_slug_path "$slug")
    picks=$(c3_file_get "$f" C3_PICK)
    if [ -n "$pick" ]; then
      case ",$picks," in *",$pick,"*) ;; *) continue;; esac
    fi
    if [ "$only_dl" = 1 ] && ! c3_is_downloaded "$slug"; then continue; fi
    if ! _slug_fits "$f"; then
      hidden=$((hidden + 1))
      [ "$all" = 1 ] || continue
      mark="${_D}✗${_N}"
    elif c3_is_downloaded "$slug"; then mark="${_G}↓${_N}"
    else mark=" "
    fi
    size=$(( $(c3_file_get "$f" C3_FILE_BYTES) + $(c3_file_get "$f" C3_MMPROJ_BYTES 0) ))
    ctx=$(( $(c3_file_get "$f" LLAMA_ARG_CTX_SIZE) / 1024 ))K
    title=$(c3_file_get "$f" C3_TITLE)
    st=$(c3_file_get "$f" C3_STATUS)
    star=" "; [ "$slug" = "$def" ] && star="${_Y}★${_N}"
    [ "$st" = verified ] || title="$title ${_D}[$st]${_N}"
    printf "%s %-30s %7s %5s  %-22s %s  %s\n" "$star" "$slug" "$(c3_human "$size")" "$ctx" "${picks:--}" "$mark" "$title"
    shown=$((shown + 1))
  done
  echo
  c3_dim "  ★ default for this machine   ↓ downloaded   ✗ needs more VRAM/RAM than detected"
  if [ "$all" = 0 ] && [ "$hidden" -gt 0 ]; then
    c3_dim "  $hidden more slug(s) need a bigger GPU or more RAM: ./c3060 list --all"
  fi
  c3_dim "  details: ./c3060 show <slug>    get one: ./c3060 download <slug>"
}

cmd_show() {
  local slug=$1 f
  c3_require_slug "$slug"
  f=$(c3_slug_path "$slug")
  # the slug's own documentation block
  awk '/^#/ { sub(/^# ?/, ""); if ($0 !~ /^=+$/ && $0 !~ /^-+$/) print "  " $0; next } { exit }' "$f"
  echo
  c3_step "Files"
  printf '  %s/%s @ %s\n' "$(c3_file_get "$f" C3_HF_REPO)" "$(c3_file_get "$f" C3_HF_FILE)" "$(c3_file_get "$f" C3_HF_REVISION | cut -c1-10)"
  printf '  local: %s %s\n' "$(c3_tilde "$(c3_model_path "$slug")")" "$(c3_is_downloaded "$slug" && echo "(downloaded)" || echo "(not downloaded)")"
  c3_step "llama-server settings from this slug"
  grep -E '^LLAMA_ARG_' "$f" | sed 's/^/  /'
  if C3_PY=$(c3_python); then
    c3_step "Estimate for this machine ($(c3_profile_id))"
    "$C3_PY" "$C3_ROOT/tools/vram_calc.py" --slug "$slug" --hw "$(c3_profile_id)" 2>&1 | sed -n '3,$p'
  fi
}

# ----------------------------------------------------------------------------- download

_dl_file() { # repo revision file sha256 bytes destdir
  local repo=$1 rev=$2 file=$3 sha=$4 bytes=$5 dir=$6 dest part url have free need ok_marker try got
  dest="$dir/$file"; part="$dest.part"; ok_marker="$dir/.$file.sha256"
  mkdir -p "$dir" || c3_die "cannot create $dir"
  if [ "$(c3_file_size "$dest")" = "$bytes" ]; then
    if [ -f "$ok_marker" ] && [ "$(cat "$ok_marker")" = "$sha" ]; then
      c3_ok "$file already downloaded"; return 0
    fi
    printf '  checking %s ... ' "$file"
    got=$(c3_sha256 "$dest")
    if [ "$got" = "$sha" ]; then echo ok; echo "$sha" > "$ok_marker"; return 0; fi
    echo "sha256 mismatch, downloading again"
    mv -f "$dest" "$part.bad" 2>/dev/null; rm -f "$part.bad"
  fi
  have=$(c3_file_size "$part")
  need=$(( bytes - have ))
  free=$(c3_free_bytes "$dir")
  if [ -n "$free" ] && [ "$free" -lt $(( need + 268435456 )) ]; then
    c3_die "not enough disk space in $(c3_tilde "$dir"): need $(c3_human "$need") more, $(c3_human "$free") free (set another place with ./c3060 settings set C3_MODEL_DIR=/path)"
  fi
  url="${HF_ENDPOINT:-https://huggingface.co}"; url="${url%/}/$repo/resolve/$rev/$file"
  if [ "$have" -gt 0 ]; then
    c3_say "  $file  $(c3_human "$bytes") (resuming at $(c3_human "$have"))"
  else
    c3_say "  $file  $(c3_human "$bytes")"
  fi
  try=0
  while :; do
    try=$((try + 1))
    if [ "$(c3_file_size "$part")" -lt "$bytes" ]; then
      if [ -n "${HF_TOKEN:-}" ]; then
        # token via stdin config, so it never shows up in `ps`
        printf 'header = "Authorization: Bearer %s"\n' "$HF_TOKEN" |
          c3_curl -K - -fL --progress-bar --connect-timeout 20 -C - -o "$part" "$url" && break
      else
        c3_curl -fL --progress-bar --connect-timeout 20 -C - -o "$part" "$url" && break
      fi
    else
      break
    fi
    [ "$try" -ge 4 ] && c3_die "download failed: $url (re-run the same command to resume)"
    c3_warn "download interrupted, retrying ($try/3) ..."
    sleep 5
  done
  got=$(c3_file_size "$part")
  [ "$got" = "$bytes" ] || c3_die "$file: got $got bytes, expected $bytes (re-run to resume)"
  printf '  verifying sha256 ... '
  got=$(c3_sha256 "$part")
  if [ "$got" != "$sha" ]; then
    echo "MISMATCH"
    rm -f "$part"
    c3_die "$file: sha256 $got does not match the catalog ($sha); the partial file was deleted"
  fi
  echo ok
  mv -f "$part" "$dest" || c3_die "cannot move $part"
  echo "$sha" > "$ok_marker"
}

c3_download_slug() {
  local slug=$1 f repo rev dir mm
  f=$(c3_slug_path "$slug")
  repo=$(c3_file_get "$f" C3_HF_REPO); rev=$(c3_file_get "$f" C3_HF_REVISION)
  [ -n "$rev" ] || c3_die "$slug is not pinned (C3_HF_REVISION empty): run python3 tools/catalog.py pin $slug"
  dir="$(c3_model_dir)/$(c3_repo_dirname "$repo")"
  c3_step "Downloading $slug → $(c3_tilde "$dir")"
  _dl_file "$repo" "$rev" "$(c3_file_get "$f" C3_HF_FILE)" "$(c3_file_get "$f" C3_SHA256)" "$(c3_file_get "$f" C3_FILE_BYTES)" "$dir"
  mm=$(c3_file_get "$f" C3_MMPROJ_FILE)
  if [ -n "$mm" ]; then
    _dl_file "$repo" "$rev" "$mm" "$(c3_file_get "$f" C3_MMPROJ_SHA256)" "$(c3_file_get "$f" C3_MMPROJ_BYTES)" "$dir"
  fi
}

cmd_download() {
  local slugs="" s
  c3_have curl || c3_die "curl is required (sudo apt install curl)"
  while [ $# -gt 0 ]; do
    case $1 in
      --default) c3_ensure_detected; slugs="$slugs $(c3_merge; c3_env_get C3_DEFAULT_SLUG)";;
      -h|--help) c3_say "usage: c3060 download <slug>... | --default"; return 0;;
      -*) c3_die "download: unknown option $1";;
      *) slugs="$slugs $1";;
    esac
    shift
  done
  [ -n "$slugs" ] || c3_die "usage: c3060 download <slug>... (see ./c3060 list)"
  for s in $slugs; do c3_require_slug "$s"; done
  for s in $slugs; do c3_download_slug "$s"; done
  c3_ok "done. Start it: ./c3060 launch $(echo $slugs | awk '{print $1}')"
}

cmd_models() { # what is on disk, and which slugs use it
  local md f slug users total=0 sz
  md=$(c3_model_dir)
  c3_step "Models in $(c3_tilde "$md")"
  if [ ! -d "$md" ]; then c3_note "nothing downloaded yet"; return 0; fi
  for f in "$md"/*/*.gguf; do
    [ -f "$f" ] || continue
    sz=$(c3_file_size "$f"); total=$((total + sz))
    users=""
    for slug in $(c3_slugs); do
      if [ "$(c3_model_path "$slug")" = "$f" ] || [ "$(c3_mmproj_path "$slug")" = "$f" ]; then users="$users $slug"; fi
    done
    printf '  %8s  %s%s\n' "$(c3_human "$sz")" "${f#"$md"/}" "${users:+  ${_D}←$users${_N}}"
  done
  for f in "$md"/*/*.part; do
    [ -f "$f" ] && printf '  %8s  %s %s(partial: re-run download to resume)%s\n' "$(c3_human "$(c3_file_size "$f")")" "${f#"$md"/}" "$_D" "$_N"
  done
  c3_say "  total $(c3_human "$total") · free $(c3_human "$(c3_free_bytes "$md")")"
}

cmd_rm() {
  local slug=$1 p mp other s
  c3_require_slug "$slug"
  p=$(c3_model_path "$slug"); mp=$(c3_mmproj_path "$slug")
  [ -e "$p" ] || [ -e "$p.part" ] || c3_die "$slug is not downloaded"
  other=""
  for s in $(c3_slugs); do
    [ "$s" = "$slug" ] && continue
    [ "$(c3_model_path "$s")" = "$p" ] && other="$other $s"
  done
  [ -n "$other" ] && c3_warn "the same file is used by:$other"
  c3_confirm "Delete $(c3_tilde "$p") ($(c3_human "$(c3_file_size "$p")"))?" || { c3_say "kept."; return 0; }
  rm -f "$p" "$p.part" "$(dirname "$p")/.$(basename "$p").sha256"
  if [ -n "$mp" ] && [ -e "$mp" ]; then
    other=""
    for s in $(c3_slugs); do
      [ "$s" = "$slug" ] && continue
      [ "$(c3_mmproj_path "$s")" = "$mp" ] && c3_is_downloaded "$s" && other="$other $s"
    done
    if [ -z "$other" ]; then rm -f "$mp" "$(dirname "$mp")/.$(basename "$mp").sha256"; fi
  fi
  rmdir "$(dirname "$p")" 2>/dev/null
  c3_ok "deleted"
}
