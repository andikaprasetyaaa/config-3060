# Slugs and settings

## What a slug is

A slug is `<model>/<variant>`, for example `qwen3.5-4b/q6k`. It is one file, `models/qwen3.5-4b/q6k.env`, that says:

1. **which file** to run: a Hugging Face repo, file name, commit, size and SHA-256;
2. **how** to run it: llama-server settings as `LLAMA_ARG_*` variables;
3. **who it is for**: minimum VRAM and RAM, purpose tags, and a header comment that `c3060 show` prints.

Variants of one model share a folder. Variants that use the same file (`q6k` and `q6k-think`) share the download too.

## The file format

Plain `KEY=VALUE` lines, readable by bash, PowerShell and Python alike:

- `#` starts a comment **only at the beginning of a line**. There are no inline comments, so `KEY=value # note` would
  include `# note` in the value.
- Surrounding quotes are stripped, so `KEY="a b"` and `KEY=a b` are the same.
- **An empty value removes the key** from the merged result, so the next layer's value (or llama-server's default) applies.
- UTF-8, with or without a BOM, and with LF or CRLF line endings.

## Keys

### Catalog keys (`C3_*`)

| Key | Required | Meaning |
|---|:---:|---|
| `C3_TITLE` | ✓ | One line for `list` and the tables |
| `C3_FAMILY` | ✓ | The model, for example `Qwen3.5-4B` |
| `C3_LICENSE` | ✓ | The model's licence id (`apache-2.0`, `gemma`, `lfm1.0`, …) |
| `C3_STATUS` | ✓ | `untested` 🧪, `experimental` ⚗️, `verified` ✅ (measured, with a BENCHMARKS row), `deprecated` 🗑️ |
| `C3_TAGS` | ✓ | Free-form tags (`chat,tools,vision,…`) |
| `C3_PICK` | | Purpose tags for `list --pick`: `default daily quality vision fast bigbrain battery coding fim embed reasoning longctx` |
| `C3_MIN_VRAM_MIB` | ✓ | Hidden from `list` on smaller GPUs |
| `C3_MIN_MEM_GB` | ✓ | Hidden when VRAM + RAM is smaller (for models that spill into RAM) |
| `C3_HF_REPO`, `C3_HF_FILE` | ✓ | Where the GGUF lives |
| `C3_HF_REVISION` | ✓ | The commit the file is pinned to |
| `C3_SHA256`, `C3_FILE_BYTES` | ✓ | Checked after every download |
| `C3_MMPROJ_FILE`, `C3_MMPROJ_SHA256`, `C3_MMPROJ_BYTES` | | The vision projector, from the same repo and revision |
| `C3_ALIAS` | | Model name for the API (default: the slug) |
| `C3_PORT` | | Default port for this slug (FIM 8012, embeddings 8061) |
| `C3_EXTRA_ARGS` | | llama-server flags that have no environment variable |
| `C3_SLEEP_IDLE_SECONDS` | | Unload after N idle seconds (overrides the profile) |

`C3_TIER`, `C3_NOTES_URL`, `C3_ROUTER` and `C3_MODE` are accepted by the linter but reserved: nothing reads them yet.

`python3 tools/catalog.py pin <slug>` fills in `C3_HF_REVISION`, `C3_SHA256` and `C3_FILE_BYTES` (and the mmproj
twins) from the Hugging Face API. Write the repo and file name, run `pin`, and the rest is done.

### llama-server keys (`LLAMA_ARG_*`)

Every llama-server flag has an environment variable: `--ctx-size` is `LLAMA_ARG_CTX_SIZE`, `--cache-type-k` is
`LLAMA_ARG_CACHE_TYPE_K`, `--temp` is `LLAMA_ARG_TEMPERATURE`, and so on. The 191 names valid for llama.cpp b12977 are listed
in [`tools/llama_arg_env.txt`](../tools/llama_arg_env.txt). The linter and `settings set` reject anything else.

Slugs normally set:

| Key | Typical | Why |
|---|---|---|
| `LLAMA_ARG_CTX_SIZE` | 32768–131072 | Required. Chosen so the model stays on the GPU on the target card |
| `LLAMA_ARG_CACHE_TYPE_K` / `_V` | `q8_0` | Half the KV cache of f16 |
| `LLAMA_ARG_TEMPERATURE`, `_TOP_P`, `_TOP_K`, `_MIN_P`, `_PRESENCE_PENALTY`, `_REPEAT_PENALTY` | from the model card | The authors' recommended sampling as server defaults |
| `LLAMA_ARG_REASONING` | `on` / `off` | Thinking mode for Qwen3.5/3.6 |
| `LLAMA_ARG_UBATCH` | 256–1024 | Only when the default 512 is wrong for this model |

Do **not** set `LLAMA_ARG_MODEL`, `_MMPROJ`, `_HOST`, `_PORT` or `_ALIAS` in a slug. The launcher derives them.

## How settings are layered

```
1. profiles/base.env                       global defaults
2. profiles/hardware/<profile>.env         the hardware profile (picked by c3060 detect)
3. <config>/hardware.env                   facts c3060 detect measured on this machine
4. models/<model>/<variant>.env            the slug
5. <config>/settings.env                   c3060 settings set KEY=VALUE
6. your shell environment                  LLAMA_ARG_CTX_SIZE=8192 ./c3060 launch …
7. --set KEY=VALUE / --ctx / --port        this launch only
```

Later layers win, and an empty value removes the key. `./c3060 config <slug>` prints the result with the source of every
value (`--all` also shows the catalog and hardware keys). `./c3060 launch <slug> --dry-run` shows the final command.

Only `LLAMA_ARG_*`, `LLAMA_API_KEY` and `C3_*` keys are read from your shell. Unrelated environment variables never leak in.

### Settings you can save

`./c3060 settings set` accepts any valid `LLAMA_ARG_*`, `LLAMA_API_KEY`, and these `C3_*` keys:

| Key | Meaning |
|---|---|
| `C3_MODEL_DIR` | Where models are stored |
| `C3_ENGINE` | `auto` (default: native if installed, else Docker), `native`, `docker` |
| `C3_IMAGE` | The Docker image (default `ghcr.io/ggml-org/llama.cpp:server-cuda12-v1.1.1`) |
| `C3_BIND` | Listen address (default `127.0.0.1`) |
| `C3_PORT` | Default port (8060) |
| `C3_HW_PROFILE` | Force a hardware profile |
| `C3_DEFAULT_SLUG` | What `launch` starts without a slug |
| `C3_SLEEP_IDLE_SECONDS` | Idle unload (`-1` = never) |
| `C3_EXTRA_ARGS` | Extra llama-server flags |
| `C3_LLAMA_SERVER` | Path to your own `llama-server` binary |
| `C3_START_TIMEOUT` | Seconds to wait for the server to become ready (600) |
| `C3_RESTART` | Docker restart policy (`no`, `unless-stopped`, …) |

`C3_CONFIG_DIR`, `C3_DATA_DIR` and `C3_GPU` (the GPU index, for machines with two NVIDIA GPUs) are read from the
environment only.

## Adding a model

1. **Estimate first.** Will it fit, and at which context?

   ```bash
   ./c3060 calc hf:owner/Model-GGUF/Model-Q4_K_M.gguf --ctx 32768 --ctk q8_0 --ctv q8_0
   ```

2. **Copy the closest slug** and edit the header comment, `C3_TITLE`, `C3_FAMILY`, `C3_LICENSE`, `C3_TAGS`, `C3_PICK`,
   `C3_HF_REPO`, `C3_HF_FILE`, the minimums and the `LLAMA_ARG_*` lines. Leave the pins empty.

   ```bash
   cp models/qwen3.5-9b/iq4xs.env models/mymodel-7b/q4km.env
   ```

3. **Pin it:** `python3 tools/catalog.py pin mymodel-7b/q4km`
4. **Lint it:** `python3 tools/catalog.py lint` (add `--online` to compare the pins with Hugging Face)
5. **Run it:** `./c3060 launch mymodel-7b/q4km`, then `./c3060 verify` and `./c3060 bench`
6. **Share it:** open a pull request with the slug and the `bench` row ([CONTRIBUTING.md](../CONTRIBUTING.md)).

Personal variants work the same way, for example `models/qwen3.5-4b/q6k-32k.env` with a different context. Git keeps them
apart from upstream changes.

## Hardware profiles

The same format is used in `profiles/hardware/*.env`. See [HARDWARE.md](HARDWARE.md#hardware-profile-files) for their keys.
Adding a profile for another laptop means copying the closest one, changing the `C3_HW_*` facts, and running `lint`.
