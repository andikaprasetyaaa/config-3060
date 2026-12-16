# Contributing to config-3060

Thank you for helping. config-3060 is young: every slug ships as 🧪, so the most useful thing anyone with an RTX 3060
can do is **measure**.

## Ways to help

| You have… | Please… |
|---|---|
| An RTX 3060 of any kind | Run `./c3060 bench` and add the row to [BENCHMARKS.md](BENCHMARKS.md) |
| A Legion 5 that `c3060 detect` gets wrong | Open an issue with `c3060 report` attached; the model name is what we need |
| Another laptop with a 3060 (ASUS, MSI, HP, Dell…) | A hardware profile for it ([docs/HARDWARE.md](docs/HARDWARE.md#hardware-profile-files)) |
| A model that runs well on 6–12 GB | A new slug ([docs/SLUGS.md](docs/SLUGS.md#adding-a-model)) |
| A language you write well | A README translation, or fixes to an existing one |
| A bug | An issue with `c3060 report`, or a pull request that fixes it |

## Ground rules

- **Honest numbers.** Results come from `c3060 bench`, not from memory or other people's posts. Estimates are always
  labelled as estimates. A slug becomes ✅ only with a measured row in BENCHMARKS.md.
- **Pin everything.** Slugs name an exact Hugging Face commit, size and SHA-256 (`python3 tools/catalog.py pin`), and
  the engine is a fixed llama.cpp release. "Latest" is never a version.
- **Both platforms.** Every command exists in bash ([`c3060`](c3060), [`scripts/lib/`](scripts/lib)) and in PowerShell
  ([`windows/lib/Config3060.psm1`](windows/lib/Config3060.psm1)). A change to one needs the same change in the other,
  or a note in the pull request saying why not.
- **No new dependencies.** bash, curl and coreutils on Linux; Windows PowerShell 5.1 on Windows; Python 3.8+ standard
  library for the optional tools. Docker stays optional.

## Code style

| Language | Rules |
|---|---|
| bash | Must run on bash 3.2 (macOS) as well as 5.x: no associative arrays, no `${var,,}`, no `mapfile`. Quote every expansion. Messages go through `c3_say`, `c3_warn`, `c3_die` |
| PowerShell | Must run on Windows PowerShell 5.1 and PowerShell 7. **ASCII only** in `.ps1` and `.psm1` files (5.1 misreads UTF-8 without a BOM). Format numbers with the invariant culture where they end up in files or tables |
| Python | Standard library only, 3.8+, type hints welcome. Treat GGUF files and API replies as untrusted input |
| Markdown | One sentence or clause per line is fine; tables over long lists; escape `\|` inside code spans in tables |

## Tests

They need no GPU and no network. Run them before opening a pull request:

```bash
bash tests/test_cli.sh                 # the bash CLI (also: /bin/bash tests/test_cli.sh on macOS for bash 3.2)
python3 tests/test_tools.py            # GGUF reader, VRAM calculator, catalog
python3 tools/catalog.py lint          # every slug and hardware profile
python3 tests/check_docs.py            # every relative link and #anchor in the Markdown files
```

On Windows:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\test_windows.ps1   # Windows PowerShell 5.1, through c3060.cmd
pwsh -NoProfile -File tests\test_windows.ps1 -Pwsh                          # PowerShell 7
```

CI runs the first four on Linux, the shell tests again on macOS with bash 3.2, and the Windows tests with both
PowerShell versions, after checking that every PowerShell file parses and is ASCII-only.

If you change a slug, refresh the tables in [docs/MODELS.md](docs/MODELS.md) with the output of
`python3 tools/catalog.py table --markdown` and `python3 tools/vram_calc.py --all --markdown --hw <profile>`.

## Translations

[README.md](README.md) is the source. Translations live next to it as `README.<language>.md`: `id`, `zh-CN` and `es`
so far.

- Keep the structure and the language bar at the top the same in every file, and add the new language to that bar in
  all of them.
- Translate the meaning, not word by word. Leave commands, slugs, paths and code as they are.
- Keep the "Inspired by club-3090 … not affiliated" note and the trademark line, translated.
- The docs in `docs/` are English only for now. A translated page goes in `docs/<language>/` with the same file name.

## Pull requests

- One topic per pull request. Say what you changed and how you checked it: "ran on a Legion 5 15ACH6H, Windows 11"
  is worth more than a long description.
- For PowerShell changes, say whether you ran them on Windows or only checked that they parse.
- Do not commit models, `.run/`, API keys or tokens. `c3060 report` hides keys and your home folder, but read it before
  you post it.

## Licence

config-3060 is under the [Apache License 2.0](LICENSE). By sending a contribution you agree that it is licensed under
the same terms. Model weights are never part of this repo; each keeps its own licence.

## Be kind

People come here with different hardware, budgets and experience. Answer the question that was asked, assume good
faith, and keep it friendly. Maintainers may close issues or remove comments that are not.
