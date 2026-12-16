# =============================================================================
# config-3060 Windows tests - no GPU, no network. Keep this file ASCII-only.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\test_windows.ps1        (5.1, through c3060.cmd)
#   pwsh -NoProfile -File tests\test_windows.ps1 -Pwsh                                (PowerShell 7, c3060.ps1)
#
# Uses a temporary config and data folder, so your own settings are not touched.
# =============================================================================
param([switch]$Pwsh)

$root = Split-Path -Parent $PSScriptRoot
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('c3test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
$env:C3_CONFIG_DIR = Join-Path $tmp 'config'
$env:C3_DATA_DIR = Join-Path $tmp 'data'
$env:NO_COLOR = '1'
foreach ($n in @('C3_MODEL_DIR', 'C3_HW_PROFILE', 'C3_LLAMA_SERVER', 'C3_ENGINE', 'C3_PORT', 'LLAMA_API_KEY')) {
    Remove-Item -LiteralPath "Env:$n" -ErrorAction SilentlyContinue
}
foreach ($e in @(Get-ChildItem Env: | Where-Object { $_.Name -like 'LLAMA_ARG_*' })) { Remove-Item -LiteralPath ('Env:' + $e.Name) }

$script:Pass = 0
$script:Fail = 0
function Add-Failure([string]$Message) {
    $script:Fail++
    Write-Output "FAIL $Message"
    if ($env:GITHUB_ACTIONS -eq 'true') {  # an annotation, so the failure shows on the pull request
        $m = $Message.Replace('%', '%25').Replace("`r", '').Replace("`n", '%0A')
        if ($m.Length -gt 4000) { $m = $m.Substring(0, 4000) }
        Write-Output "::error title=tests/test_windows.ps1 (PowerShell $($PSVersionTable.PSVersion.Major))::$m"
    }
}
function Assert-Eq([string]$Name, $Expected, $Actual) {
    if ([string]$Expected -ceq [string]$Actual) { $script:Pass++ }
    else { Add-Failure ("{0}`n  expected: [{1}]`n  actual:   [{2}]" -f $Name, $Expected, $Actual) }
}

# anything that throws counts as a failure, and the remaining tests still run
trap { Add-Failure ("unexpected error: {0}`n{1}" -f $_.Exception.Message, $_.InvocationInfo.PositionMessage); continue }

Import-Module (Join-Path $root 'windows\lib\Config3060.psm1') -Force -DisableNameChecking

# --------------------------------------------------------------- env parsing (same cases as tests/test_cli.sh)
$text = "A=1`r`n# comment`n  B = two words  `nC=""quoted # not a comment""`nD='single'`nE=`nF=x=y`nG=""`n"
$envFile = Join-Path $tmp 'a.env'
[IO.File]::WriteAllBytes($envFile, [byte[]](@(0xEF, 0xBB, 0xBF) + [Text.Encoding]::ASCII.GetBytes($text)))
$kv = Read-C3EnvFile $envFile
Assert-Eq 'BOM + CRLF' '1' $kv['A']
Assert-Eq 'trim around =' 'two words' $kv['B']
Assert-Eq 'double quotes' 'quoted # not a comment' $kv['C']
Assert-Eq 'single quotes' 'single' $kv['D']
Assert-Eq 'empty value kept by the reader' '' $kv['E']
Assert-Eq '= inside value' 'x=y' $kv['F']
Assert-Eq 'lone quote kept' '"' $kv['G']
Assert-Eq 'order kept' 'A B C D E F G' (@($kv.Keys) -join ' ')
$bad = Join-Path $tmp 'bad.env'
[IO.File]::WriteAllText($bad, "BAD-KEY=1`n")
$threw = $false; try { [void](Read-C3EnvFile $bad) } catch { $threw = $true }
Assert-Eq 'invalid key throws' 'True' $threw

# --------------------------------------------------------------- Legion generation (same cases as tests/test_cli.sh)
Assert-Eq 'gen6 AMD' '6' (Get-C3LegionGen 'LENOVO Legion 5 15ACH6H')
Assert-Eq 'gen6 Intel' '6' (Get-C3LegionGen 'LENOVO Legion 5 Pro 16ITH6H')
Assert-Eq 'gen7 AMD' '7' (Get-C3LegionGen 'LENOVO Legion 5 15ARH7H')
Assert-Eq 'gen7 Intel' '7' (Get-C3LegionGen 'LENOVO Legion 5i Pro 16IAH7H')
Assert-Eq 'not a Legion' '' (Get-C3LegionGen 'LENOVO IdeaPad Gaming 3 15ACH6')
Assert-Eq 'China R7000P 2021' '6' (Get-C3LegionGen 'LENOVO Legion R7000P2021H')
Assert-Eq 'China Y9000P 2022' '7' (Get-C3LegionGen 'LENOVO Legion Y9000P 2022')
Assert-Eq 'Legion 7 2021 is not a 5' '' (Get-C3LegionGen 'LENOVO Legion 7 16ACHg6')

# --------------------------------------------------------------- merge order
$s = Get-C3Merged 'qwen3.5-4b/q6k'
Assert-Eq 'slug sets the context' '65536' (Get-C3Value $s 'LLAMA_ARG_CTX_SIZE')
$env:LLAMA_ARG_CTX_SIZE = '8192'
$s = Get-C3Merged 'qwen3.5-4b/q6k'
Assert-Eq 'environment beats the slug' '8192' (Get-C3Value $s 'LLAMA_ARG_CTX_SIZE')
Remove-Item Env:LLAMA_ARG_CTX_SIZE

# --------------------------------------------------------------- the CLI, as a user runs it
function Test-Cli([string]$Name, [string[]]$CmdArgs, [int]$ExitCode = 0, [string]$Match = '') {
    # $ExitCode -1 means "any failure"
    if ($Pwsh) { $out = & pwsh -NoProfile -File (Join-Path $root 'c3060.ps1') @CmdArgs 2>&1 | Out-String }
    else { $out = & (Join-Path $root 'c3060.cmd') @CmdArgs 2>&1 | Out-String }
    $rc = $LASTEXITCODE
    $okCode = if ($ExitCode -lt 0) { $rc -ne 0 } else { $rc -eq $ExitCode }
    if (-not $okCode) {
        Add-Failure ("{0}: exit code {1}, expected {2}`n{3}" -f $Name, $rc, $ExitCode, $out)
    } elseif ($Match -and $out -notmatch $Match) {
        Add-Failure ("{0}: output does not match /{1}/`n{2}" -f $Name, $Match, $out)
    } else { $script:Pass++ }
}

Test-Cli 'version' @('version') 0 'config-3060 0\.1\.0'
Test-Cli 'help' @('help') 0 'launch \[slug\]'
Test-Cli 'detect --print' @('detect', '--print') 0 'Profile'
Test-Cli 'list' @('list') 0 'qwen3\.5-4b/q6k'
Test-Cli 'list --pick coding' @('list', '--pick', 'coding') 0 'qwen2\.5-coder-1\.5b/fim'
Test-Cli 'list --all' @('list', '--all') 0 'qwen3\.6-35b-a3b/ud-q4kxl'
Test-Cli 'config <slug>' @('config', 'qwen3.5-4b/q6k') 0 'LLAMA_ARG_CTX_SIZE=65536'
Test-Cli 'launch --dry-run' @('launch', 'qwen3.5-4b/q6k', '--dry-run') 0 'Would run'
Test-Cli 'launch --dry-run --ctx' @('launch', 'qwen3.5-4b/q6k', '--ctx', '16384', '--dry-run') 0 'LLAMA_ARG_CTX_SIZE=16384'
Test-Cli 'launch default slug' @('launch', '--dry-run') 0 'qwen3\.5-4b/q6k'
Test-Cli 'hardware.env written' @('config', '--all') 0 'C3_HW_PROFILE='
Test-Cli 'settings set' @('settings', 'set', 'C3_PORT=8070') 0 'C3_PORT=8070'
Test-Cli 'settings reach config' @('config') 0 'C3_PORT=8070'
Test-Cli 'settings unset' @('settings', 'unset', 'C3_PORT') 0 'removed C3_PORT'
Test-Cli 'unknown llama setting refused' @('settings', 'set', 'LLAMA_ARG_NOT_A_SETTING=1') -1
Test-Cli 'unknown slug refused' @('launch', 'no-such/model', '--dry-run') -1
Test-Cli 'show --help' @('show', '--help') 0 'usage'
Test-Cli 'unknown command' @('frobnicate') -1

# hardware.env must hold the profile on a line of its own (a comma/plus precedence bug once folded it into a comment)
$hw = Read-C3EnvFile (Join-Path $env:C3_CONFIG_DIR 'hardware.env')
$hwp = [string]$hw['C3_HW_PROFILE']
Assert-Eq 'hardware.env names a known profile' 'True' ([string]($hwp -ne '' -and (Test-Path -LiteralPath (Join-Path $root "profiles\hardware\$hwp.env"))))
Assert-Eq 'hardware.env names the OS' 'windows' $hw['C3_DETECTED_OS']

# router preset: a fake download (right size, no content) gives the router one model to list
$emb = Read-C3EnvFile (Join-Path $root 'models\embeddinggemma-300m\q8.env')
$dir = Join-Path $env:C3_DATA_DIR ('models\' + ($emb['C3_HF_REPO'] -replace '/', '__'))
New-Item -ItemType Directory -Path $dir -Force | Out-Null
$fs = [IO.File]::Create((Join-Path $dir $emb['C3_HF_FILE'])); $fs.SetLength([int64]$emb['C3_FILE_BYTES']); $fs.Close()
Test-Cli 'router preset starts with version = 1' @('router', '--dry-run', '--with-helpers') 0 '(?m)^\s*version = 1\s*$'

Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
$ver = $PSVersionTable.PSVersion
Write-Output ("PowerShell {0}.{1}: passed {2}, failed {3}" -f $ver.Major, $ver.Minor, $script:Pass, $script:Fail)
if ($script:Fail -gt 0) { exit 1 }
exit 0
