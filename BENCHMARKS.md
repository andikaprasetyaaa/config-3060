# Benchmarks

**Only measured results go here.** The speeds in the README, [MODELS.md](docs/MODELS.md) and `c3060 show` are
estimates from [`tools/vram_calc.py`](tools/vram_calc.py). This page is where they get replaced by real numbers.

> [!NOTE]
> **No results yet.** config-3060 0.1.0 has not been measured on a real RTX 3060, so every slug is 🧪. The first rows
> posted here will be the first real numbers. Yours could be one of them.

## How to measure

1. **Power:** plug in the charger. On a Legion, pick Performance (red) with Fn+Q. On battery, numbers are far lower and
   do not belong here.
2. **A quiet GPU:** close browsers, game launchers and overlays. `./c3060 status` should show only a few MiB in use
   before the model loads.
3. **Settings as shipped:** launch the slug without `--set` or `--ctx` overrides. If you changed something, say so in
   the notes.
4. **Run it:**

   ```bash
   ./c3060 launch qwen3.5-4b/q6k
   ./c3060 verify                       # must pass: a fast but broken server is not a result
   ./c3060 bench --notes "Performance, Hybrid, 16 GB dual channel"
   ```

   Windows: `.\c3060.cmd` in place of `./c3060`.

`bench` runs one warm-up and three measured runs per prompt size and reports the median. It prints a ready-made row for
the tables below. Copy it as printed; do not type numbers by hand. On Linux the full result is also saved as JSON under
`.run/bench/`.

### What to put in the notes

- The power mode, and Hybrid or dGPU-only (on laptops)
- RAM size and whether it runs in dual channel (it matters for the MoE slugs)
- Anything that differs from a default setup: another llama.cpp build, an overclock or undervolt, a changed setting
- WSL2, if that is where it ran

## Columns

| Column | Meaning |
|---|---|
| Date | When it was measured |
| Machine | The hardware profile or laptop model, then the GPU (`c3060 detect`) |
| Slug | What ran |
| Engine | `native` or `docker` |
| Ctx | Context size the server ran with |
| Prefill | Prompt processing speed (tokens/s) at each prompt size, as `pp512 … · pp4096 …` |
| Gen | Generation speed (tokens/s), measured after the shortest prompt |
| VRAM | Peak VRAM use during the run |
| Power · temp | Average GPU power while busy, and the highest GPU temperature |
| Notes | See above |

## Laptop RTX 3060, 6 GB (Legion 5 and others)

| Date | Machine | Slug | Engine | Ctx | Prefill | Gen | VRAM | Power · temp | Notes |
|---|---|---|---|---|---|---|---|---|---|

## Desktop RTX 3060, 12 GB and 8 GB

| Date | Machine | Slug | Engine | Ctx | Prefill | Gen | VRAM | Power · temp | Notes |
|---|---|---|---|---|---|---|---|---|---|

## Other cards (3060 Ti and anything else)

| Date | Machine | Slug | Engine | Ctx | Prefill | Gen | VRAM | Power · temp | Notes |
|---|---|---|---|---|---|---|---|---|---|

## How to submit

- **Pull request:** add your row to the right table, newest first. If the slug now runs well for you, you can also
  change its `C3_STATUS` from `untested` to `verified` in the same pull request.
- **Issue:** if you would rather not open a pull request, use the *Benchmark result* issue template and paste the row.

A slug becomes ✅ once it has a row here and `c3060 verify` passed on that machine. Results that look far off are
welcome too: they are how wrong estimates get fixed. Please say so in the notes rather than leaving them out.
