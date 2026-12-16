## What changes

<!-- One topic per pull request. -->

## How I checked it

<!-- For example: "ran it on a Legion 5 15ACH6H with Windows 11", or "tests only, no RTX 3060 here". -->

- [ ] `bash tests/test_cli.sh`, `python3 tests/test_tools.py` and `python3 tools/catalog.py lint` pass
- [ ] Changes to a command are made in both `scripts/lib/` (bash) and `windows/lib/Config3060.psm1` (PowerShell), or I explain why not
- [ ] New numbers come from `c3060 bench`, and estimates are labelled as estimates
