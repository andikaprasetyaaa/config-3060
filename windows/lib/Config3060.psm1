# =============================================================================
# config-3060 for Windows (PowerShell 5.1+). Same commands as ./c3060 on Linux.
#
# Keep this file ASCII-only: Windows PowerShell 5.1 reads scripts without a
# BOM as ANSI, so any non-ASCII character would turn into garbage.
#
# The env-file rules are the same as scripts/lib/common.sh and tools/c3lib.py:
#   KEY=VALUE per line, '#' comment lines only, one pair of outer quotes
#   stripped, no expansion, an empty value removes the key when merging.
# =============================================================================

$script:C3Version    = '0.1.0'
$script:LlamaBuild   = 'b12977'
$script:LlamaVersion = 'v1.1.1'
$script:DefaultImage = 'ghcr.io/ggml-org/llama.cpp:server-cuda12-v1.1.1'
$script:Root         = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$script:Utf8NoBom    = New-Object System.Text.UTF8Encoding($false)
$script:Yes          = $false

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch { }

# ----------------------------------------------------------------------------- output

function Write-C3Step([string]$m) { Write-Host "==> $m" -ForegroundColor Cyan }
function Write-C3Ok([string]$m)   { Write-Host "  [ok] $m" -ForegroundColor Green }
function Write-C3Note([string]$m) { Write-Host "  - $m" -ForegroundColor DarkGray }
function Write-C3Warn([string]$m) { Write-Host "  [!] $m" -ForegroundColor Yellow }
function Write-C3Err([string]$m)  { Write-Host "[x] $m" -ForegroundColor Red }
function Stop-C3([string]$m)      { throw (New-Object System.Exception($m)) }

function Confirm-C3([string]$q) {
    if ($script:Yes) { return $true }
    $a = Read-Host "$q [y/N]"
    return ($a -match '^(y|yes)$')
}

function Format-C3Bytes([double]$b) {
    if ($b -ge 1e9) { return ('{0:N1} GB' -f ($b / 1e9)) }
    if ($b -ge 1e6) { return ('{0:N0} MB' -f ($b / 1e6)) }
    return ('{0} B' -f $b)
}

function Get-C3Tilde([string]$p) {
    $h = $env:USERPROFILE
    if ($h -and $p.StartsWith($h, [StringComparison]::OrdinalIgnoreCase)) { return '%USERPROFILE%' + $p.Substring($h.Length) }
    return $p
}

# ----------------------------------------------------------------------------- paths

function Get-C3ConfigDir {
    if ($env:C3_CONFIG_DIR) { return $env:C3_CONFIG_DIR }
    return (Join-Path $env:APPDATA 'config-3060')
}
function Get-C3DataDir {
    if ($env:C3_DATA_DIR) { return $env:C3_DATA_DIR }
    return (Join-Path $env:LOCALAPPDATA 'config-3060')
}
function Get-C3RunDir {
    $d = Join-Path $script:Root '.run'
    if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
    return $d
}
function Get-C3ModelDir {
    $d = $env:C3_MODEL_DIR
    if (-not $d) { $d = Get-C3FileValue (Join-Path (Get-C3ConfigDir) 'settings.env') 'C3_MODEL_DIR' }
    if (-not $d) { $d = Join-Path (Get-C3DataDir) 'models' }
    return $d
}
function Get-C3RepoDir([string]$repo) { return ($repo -replace '/', '__') }

# ----------------------------------------------------------------------------- env files

function Read-C3EnvFile([string]$Path) {
    $out = New-Object System.Collections.Specialized.OrderedDictionary
    $lines = [System.IO.File]::ReadAllLines($Path, [System.Text.Encoding]::UTF8)
    $n = 0
    foreach ($raw in $lines) {
        $n++
        $line = $raw.Trim().TrimStart([char]0xFEFF)
        if ($line -eq '' -or $line.StartsWith('#')) { continue }
        $i = $line.IndexOf('=')
        if ($i -lt 0) { Stop-C3 "${Path}:${n}: expected KEY=VALUE" }
        $key = $line.Substring(0, $i).Trim()
        $val = $line.Substring($i + 1).Trim()
        if ($key -cnotmatch '^[A-Za-z_][A-Za-z0-9_]*$') { Stop-C3 "${Path}:${n}: invalid key '$key'" }
        if ($val.Length -ge 2 -and $val[0] -eq $val[$val.Length - 1] -and ($val[0] -eq [char]'"' -or $val[0] -eq [char]"'")) {
            $val = $val.Substring(1, $val.Length - 2)
        }
        $out[$key] = $val
    }
    return $out
}

function Get-C3FileValue([string]$Path, [string]$Key, [string]$Default = '') {
    if (-not (Test-Path -LiteralPath $Path)) { return $Default }
    $kv = Read-C3EnvFile $Path
    if ($kv.Contains($Key) -and $kv[$Key] -ne '') { return [string]$kv[$Key] }
    return $Default
}

function New-C3Store {
    return @{ Values = (New-Object System.Collections.Specialized.OrderedDictionary); Sources = @{} }
}

function Add-C3Layer($Store, [string]$Path, [string]$Label, [switch]$Optional) {
    if (-not (Test-Path -LiteralPath $Path)) {
        if ($Optional) { return }
        Stop-C3 "missing file: $Path"
    }
    $kv = Read-C3EnvFile $Path
    foreach ($k in @($kv.Keys)) {
        if ($kv[$k] -eq '') { $Store.Values.Remove($k); $Store.Sources.Remove($k) }
        else { $Store.Values[$k] = $kv[$k]; $Store.Sources[$k] = $Label }
    }
}

function Set-C3Value($Store, [string]$Key, [string]$Value, [string]$Label = 'c3060') {
    if ($Value -eq '') { $Store.Values.Remove($Key); $Store.Sources.Remove($Key) }
    else { $Store.Values[$Key] = $Value; $Store.Sources[$Key] = $Label }
}

function Get-C3Value($Store, [string]$Key, [string]$Default = '') {
    if ($Store.Values.Contains($Key)) { return [string]$Store.Values[$Key] }
    return $Default
}

function Get-C3ProfileId {
    $p = $env:C3_HW_PROFILE
    if (-not $p) { $p = Get-C3FileValue (Join-Path (Get-C3ConfigDir) 'settings.env') 'C3_HW_PROFILE' }
    if (-not $p) { $p = Get-C3FileValue (Join-Path (Get-C3ConfigDir) 'hardware.env') 'C3_HW_PROFILE' }
    if (-not $p) { $p = 'rtx3060-laptop-6gb' }
    if (-not (Test-Path -LiteralPath (Join-Path $script:Root "profiles\hardware\$p.env"))) { Stop-C3 "unknown hardware profile '$p'" }
    return $p
}

function Get-C3Merged([string]$Slug = '') {
    # base < hardware profile < hardware.env < slug < settings.env < environment
    $s = New-C3Store
    $prof = Get-C3ProfileId
    $cfg = Get-C3ConfigDir
    Add-C3Layer $s (Join-Path $script:Root 'profiles\base.env') 'profiles/base.env'
    Add-C3Layer $s (Join-Path $script:Root "profiles\hardware\$prof.env") "profiles/hardware/$prof.env"
    Add-C3Layer $s (Join-Path $cfg 'hardware.env') 'hardware.env (c3060 detect)' -Optional
    if ($Slug) { Add-C3Layer $s (Get-C3SlugPath $Slug) "models/$Slug.env" }
    Add-C3Layer $s (Join-Path $cfg 'settings.env') 'settings.env (c3060 settings)' -Optional
    foreach ($e in Get-ChildItem Env:) {
        if ($e.Name -cmatch '^(LLAMA_ARG_|LLAMA_API_KEY$|C3_)' -and $e.Name -notmatch '^C3_(CONFIG_DIR|DATA_DIR)$') {
            Set-C3Value $s $e.Name $e.Value 'environment'
        }
    }
    return $s
}

function Write-C3EnvFile($Store, [string]$Path, [string]$Filter = '^(LLAMA_ARG_|LLAMA_API_KEY$)') {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('# generated by c3060 ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '; rewritten on every launch')
    foreach ($k in $Store.Values.Keys) {
        if ($k -cnotmatch $Filter) { continue }
        $v = [string]$Store.Values[$k]
        if ($v.Contains("'")) { Stop-C3 "${k}: values containing a single quote are not supported" }
        if ($v -cmatch '^[A-Za-z0-9_./:,+=@%\\-]*$') { [void]$sb.AppendLine("$k=$v") }
        else { [void]$sb.AppendLine("$k='$v'") }
    }
    [System.IO.File]::WriteAllText($Path, $sb.ToString(), $script:Utf8NoBom)
}

# ----------------------------------------------------------------------------- catalog

function Test-C3SlugName([string]$s) { return ($s -cmatch '^[a-z0-9][a-z0-9._-]*/[a-z0-9][a-z0-9._-]*$') }

function Get-C3SlugPath([string]$Slug) {
    $m, $v = $Slug.Split('/', 2)
    return (Join-Path $script:Root ("models\{0}\{1}.env" -f $m, $v))
}

function Get-C3Slugs {
    $out = @()
    foreach ($f in Get-ChildItem -Path (Join-Path $script:Root 'models') -Filter '*.env' -Recurse | Sort-Object FullName) {
        $out += ('{0}/{1}' -f $f.Directory.Name, $f.BaseName)
    }
    return ,$out
}

function Assert-C3Slug([string]$Slug) {
    if (-not $Slug) { Stop-C3 'which model? Run .\c3060.ps1 list to see the slugs' }
    if (-not (Test-C3SlugName $Slug)) { Stop-C3 "'$Slug' is not a slug (format: <model>/<variant>, e.g. qwen3.5-4b/q6k)" }
    if (-not (Test-Path -LiteralPath (Get-C3SlugPath $Slug))) { Stop-C3 "no slug '$Slug'. Run .\c3060.ps1 list" }
}

function Get-C3SlugInfo([string]$Slug) {
    $kv = Read-C3EnvFile (Get-C3SlugPath $Slug)
    $md = Get-C3ModelDir
    $dir = Join-Path $md (Get-C3RepoDir $kv['C3_HF_REPO'])
    $info = @{ Slug = $Slug; Env = $kv; Dir = $dir; Model = (Join-Path $dir $kv['C3_HF_FILE']); Mmproj = '' }
    if ($kv.Contains('C3_MMPROJ_FILE') -and $kv['C3_MMPROJ_FILE']) { $info.Mmproj = Join-Path $dir $kv['C3_MMPROJ_FILE'] }
    $bytes = [int64]$kv['C3_FILE_BYTES']
    if ($info.Mmproj) { $bytes += [int64]$kv['C3_MMPROJ_BYTES'] }
    $info.Bytes = $bytes
    return $info
}

function Test-C3Downloaded([string]$Slug) {
    $i = Get-C3SlugInfo $Slug
    if (-not (Test-Path -LiteralPath $i.Model)) { return $false }
    if ((Get-Item -LiteralPath $i.Model).Length -ne [int64]$i.Env['C3_FILE_BYTES']) { return $false }
    if ($i.Mmproj) {
        if (-not (Test-Path -LiteralPath $i.Mmproj)) { return $false }
        if ((Get-Item -LiteralPath $i.Mmproj).Length -ne [int64]$i.Env['C3_MMPROJ_BYTES']) { return $false }
    }
    return $true
}

# ----------------------------------------------------------------------------- small helpers

function Get-C3HttpCode([string]$Url, [int]$TimeoutMs = 2000) {
    try {
        $req = [System.Net.HttpWebRequest]::Create($Url)
        $req.Timeout = $TimeoutMs
        $resp = $req.GetResponse()
        $code = [int]$resp.StatusCode
        $resp.Close()
        return $code
    } catch [System.Net.WebException] {
        if ($_.Exception.Response) { return [int]$_.Exception.Response.StatusCode }
        return 0
    } catch { return 0 }
}

function Invoke-C3Api([string]$Url, $Body = $null, [string]$Key = '', [int]$TimeoutSec = 900) {
    $h = @{}
    if ($Key) { $h['Authorization'] = "Bearer $Key" }
    if ($null -eq $Body) { return Invoke-RestMethod -Uri $Url -Headers $h -TimeoutSec $TimeoutSec -UseBasicParsing }
    $json = ConvertTo-Json -InputObject $Body -Depth 20 -Compress
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    return Invoke-RestMethod -Uri $Url -Method Post -Headers $h -Body $bytes -ContentType 'application/json; charset=utf-8' -TimeoutSec $TimeoutSec -UseBasicParsing
}

function Get-C3Python {
    foreach ($c in @(@('py', '-3'), @('python'), @('python3'))) {
        $cmd = Get-Command $c[0] -ErrorAction SilentlyContinue
        if (-not $cmd) { continue }
        if ($cmd.Source -like '*WindowsApps*') { continue }  # the Microsoft Store stub, not Python
        return $c
    }
    return $null
}

function Invoke-C3NvidiaSmi([string[]]$ArgList) {
    $exe = Get-Command 'nvidia-smi.exe' -ErrorAction SilentlyContinue
    if (-not $exe) {
        $p = Join-Path $env:SystemRoot 'System32\nvidia-smi.exe'
        if (Test-Path -LiteralPath $p) { $exe = Get-Item $p } else { return $null }
    }
    $path = if ($exe.Source) { $exe.Source } else { $exe.FullName }
    try { return (& $path @ArgList 2>$null) } catch { return $null }
}

# ----------------------------------------------------------------------------- detect

function Get-C3LegionGen([string]$s) {
    if ($s -notmatch '(?i)legion') { return '' }
    if ($s -cmatch '(ACH|ITH)6') { return '6' }
    if ($s -cmatch '(ARH|IAH)7') { return '7' }
    if ($s -cmatch '(APH|IRH|IRX|ARX)8') { return '8' }
    if ($s -cmatch '(IRX|AHP|IAX|IRH)9') { return '9' }
    # China-market names (Legion R7000P2021H, Legion Y9000P 2022 ...): the model year is the generation
    $m = [regex]::Match($s, '(?i)[RY]\d000.*?(202[1-4])')
    if ($m.Success) { return [string]([int]$m.Groups[1].Value - 2015) }
    return ''
}

function Get-C3Hardware {
    $d = [ordered]@{}
    $p = Get-CimInstance Win32_ComputerSystemProduct -ErrorAction SilentlyContinue
    $d.Vendor = if ($p) { $p.Vendor } else { '' }
    $d.Product = if ($p) { $p.Version } else { '' }
    $d.Mtm = if ($p) { $p.Name } else { '' }
    $d.LegionGen = Get-C3LegionGen ("{0} {1}" -f $d.Vendor, $d.Product)

    $d.Gpu = ''; $d.Vram = 0; $d.VramUsed = 0; $d.Driver = ''; $d.Display = ''; $d.Cuda = ''; $d.PowerLimit = ''
    $q = Invoke-C3NvidiaSmi @('--query-gpu=name,memory.total,memory.used,driver_version,display_active,power.limit', '--format=csv,noheader,nounits')
    # a broken driver makes nvidia-smi print an error message instead of CSV
    if ($q -and ([string]@($q)[0]) -match '^[^,]+,\s*\d+\s*,\s*\d+\s*,') {
        $f = ([string]@($q)[0]).Split(',') | ForEach-Object { $_.Trim() }
        $d.Gpu = $f[0]; $d.Vram = [int]$f[1]; $d.VramUsed = [int]$f[2]; $d.Driver = $f[3]; $d.Display = $f[4]; $d.PowerLimit = $f[5]
        $hdr = (Invoke-C3NvidiaSmi @()) -join "`n"
        if ($hdr -match 'CUDA Version:\s*([0-9.]+)') { $d.Cuda = $Matches[1] }
    }
    $vc = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue)
    $d.OtherGpus = @($vc | Where-Object { $_.Name -notmatch 'NVIDIA' -and $_.Status -eq 'OK' } | ForEach-Object { $_.Name }) -join ', '

    $cpu = @(Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue)[0]
    $d.Cpu = if ($cpu) { $cpu.Name.Trim() } else { '' }
    $d.Cores = if ($cpu) { [int]$cpu.NumberOfCores } else { 0 }
    $d.Threads = if ($cpu) { [int]$cpu.NumberOfLogicalProcessors } else { 0 }
    # Intel hybrid (12th gen+): P-cores have 2 threads, E-cores 1 -> P = threads - cores
    $d.PCores = 0
    if ($d.Threads -gt $d.Cores -and $d.Threads -lt 2 * $d.Cores) { $d.PCores = $d.Threads - $d.Cores }

    $mem = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue)
    $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
    $d.RamMiB = if ($cs) { [int]([int64]$cs.TotalPhysicalMemory / 1MB) } else { 0 }
    $d.Dimms = $mem.Count
    $d.RamType = ''
    if ($mem.Count -gt 0) {
        switch ([int]$mem[0].SMBIOSMemoryType) { 26 { $d.RamType = 'DDR4' } 34 { $d.RamType = 'DDR5' } default { } }
        $d.RamSpeed = $mem[0].ConfiguredClockSpeed
    } else { $d.RamSpeed = '' }

    $bat = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
    $d.OnAc = ''
    if ($bat.Count -gt 0) { $d.OnAc = if ([int]$bat[0].BatteryStatus -eq 2) { '1' } else { '0' } }

    # Lenovo GameZone power mode (Fn+Q): 1 quiet, 2 balanced, 3 performance, 255 custom. Best effort.
    $d.LenovoMode = ''
    try {
        $gz = Get-CimInstance -Namespace 'root\WMI' -ClassName 'LENOVO_GAMEZONE_DATA' -ErrorAction Stop | Select-Object -First 1
        $r = Invoke-CimMethod -InputObject $gz -MethodName 'GetSmartFanMode' -ErrorAction Stop
        switch ([int]$r.Data) { 1 { $d.LenovoMode = 'Quiet' } 2 { $d.LenovoMode = 'Balanced' } 3 { $d.LenovoMode = 'Performance' } 255 { $d.LenovoMode = 'Custom' } default { $d.LenovoMode = "mode $($r.Data)" } }
    } catch { }
    try {
        $plan = (& powercfg /getactivescheme) -join ' '
        if ($plan -match '\(([^)]+)\)') { $d.PowerPlan = $Matches[1] } else { $d.PowerPlan = '' }
    } catch { $d.PowerPlan = '' }

    # profile
    $vram = [int]$d.Vram
    if (-not $d.Gpu) { $d.Profile = 'rtx3060-laptop-6gb'; $d.Why = 'no NVIDIA GPU found; assuming a 6 GB laptop' }
    elseif ($d.Gpu -match 'Laptop') {
        if (($d.LegionGen -eq '6' -or $d.LegionGen -eq '7') -and $d.Gpu -match '3060') { $d.Profile = "legion5-gen$($d.LegionGen)-rtx3060"; $d.Why = "Legion 5 Gen $($d.LegionGen) with RTX 3060 Laptop" }
        elseif ($vram -ge 7500) { $d.Profile = 'rtx3060-8gb'; $d.Why = "laptop GPU with $vram MiB: using the 8 GB profile" }
        else { $d.Profile = 'rtx3060-laptop-6gb'; $d.Why = "laptop GPU with $vram MiB" }
    }
    elseif ($d.Gpu -match '3060 Ti') { $d.Profile = 'rtx3060ti-8gb'; $d.Why = 'desktop RTX 3060 Ti' }
    else {
        if ($vram -ge 11000) { $d.Profile = 'rtx3060-12gb' } elseif ($vram -ge 7500) { $d.Profile = 'rtx3060-8gb' } else { $d.Profile = 'rtx3060-laptop-6gb' }
        $d.Why = "desktop GPU with $vram MiB"
    }
    if ($d.Gpu -and $d.Gpu -notmatch '3060') { $d.Why += ' (not an RTX 3060: speed estimates will be off)' }
    return $d
}

function Write-C3HardwareEnv($d) {
    $cfg = Get-C3ConfigDir
    if (-not (Test-Path -LiteralPath $cfg)) { New-Item -ItemType Directory -Path $cfg -Force | Out-Null }
    $cache = 1024
    if ($d.RamMiB -gt 33000) { $cache = 8192 } elseif ($d.RamMiB -gt 17000) { $cache = 4096 }
    $lines = @(
        ('# Written by `c3060 detect` on ' + (Get-Date -Format 'yyyy-MM-dd HH:mm') + '. Re-run it after changing'),
        '# RAM, GPU driver or the Hybrid/dGPU switch. Override anything with `c3060 settings`.',
        "C3_HW_PROFILE=$($d.Profile)",
        'C3_DETECTED_OS=windows'
    )
    if ($d.Product) { $lines += ("C3_DETECTED_MACHINE={0} {1} ({2})" -f $d.Vendor, $d.Product, $d.Mtm) }
    if ($d.LegionGen) { $lines += "C3_DETECTED_LEGION_GEN=$($d.LegionGen)" }
    if ($d.Gpu) {
        $lines += "C3_DETECTED_GPU=$($d.Gpu)"; $lines += "C3_DETECTED_VRAM_MIB=$($d.Vram)"
        $lines += "C3_DETECTED_DRIVER=$($d.Driver)"; $lines += "C3_DETECTED_CUDA=$($d.Cuda)"
        $lines += ('C3_DETECTED_DISPLAY_ON_DGPU={0}' -f ([int]($d.Display -eq 'Enabled')))
    }
    if ($d.RamMiB) { $lines += "C3_DETECTED_RAM_MIB=$($d.RamMiB)" }
    $lines += ''
    $lines += '# Host-RAM prompt cache sized to this machine''s RAM'
    $lines += "LLAMA_ARG_CACHE_RAM=$cache"
    if ($d.PCores -gt 0) {
        $lines += '# Intel hybrid CPU: run CPU work on the P-cores only (E-cores slow it down)'
        $lines += "LLAMA_ARG_THREADS=$($d.PCores)"
    }
    if ($d.Display -eq 'Enabled' -and $d.Profile -match '^(legion5-|rtx3060-laptop)') {
        $lines += '# The RTX GPU drives a display, so keep more VRAM spare'
        $lines += 'LLAMA_ARG_FIT_TARGET=768'
    }
    $path = Join-Path $cfg 'hardware.env'
    [System.IO.File]::WriteAllText($path, (($lines -join "`r`n") + "`r`n"), $script:Utf8NoBom)
    return $path
}

function Show-C3Advice($d) {
    $n = 0
    if ($d.Gpu -match 'Laptop' -and $d.Display -eq 'Enabled') {
        Write-C3Warn 'the RTX GPU is driving a display (dGPU-only/MUX mode, or an external monitor on a dGPU port).'
        Write-C3Note 'Hybrid mode lets the integrated GPU run the screen and frees VRAM: Lenovo Vantage / Legion Space > GPU Working Mode.'
        $n++
    }
    if ($d.VramUsed -gt 400) { Write-C3Warn "$($d.VramUsed) MiB of VRAM is already used by other programs (browser, games, overlays)."; $n++ }
    if ($d.OnAc -eq '0') { Write-C3Warn 'running on battery: the GPU is power-limited hard. Plug in the charger.'; $n++ }
    if ($d.LenovoMode -eq 'Quiet') { Write-C3Warn 'Lenovo power mode is Quiet (blue): press Fn+Q until it is Performance (red) or Balanced (white).'; $n++ }
    if ($d.Dimms -eq 1) { Write-C3Warn 'one RAM module: single channel halves RAM bandwidth (hurts MoE models and partial offload).'; $n++ }
    if ($d.Cuda) {
        $v = [version]($d.Cuda + '.0')
        if ($v -lt [version]'12.4.0') { Write-C3Warn "driver supports CUDA $($d.Cuda); the llama.cpp build needs CUDA 12.4+. Update the NVIDIA driver."; $n++ }
    }
    if ($n -eq 0) { Write-C3Ok 'nothing on this machine is holding the GPU back' }
}

function Invoke-C3Detect([string[]]$A) {
    $write = -not ($A -contains '--print')
    $d = Get-C3Hardware
    Write-C3Step 'Hardware'
    $mach = "{0} {1} ({2})" -f $d.Vendor, $d.Product, $d.Mtm
    if ($d.LegionGen) { $mach += "  -> Legion Gen $($d.LegionGen)" }
    '  {0,-9} {1}' -f 'Machine', $mach | Write-Host
    if ($d.Gpu) {
        '  {0,-9} {1} | {2} MiB | driver {3} | CUDA {4}' -f 'GPU', $d.Gpu, $d.Vram, $d.Driver, $d.Cuda | Write-Host
        $disp = if ($d.Display -eq 'Enabled') { 'drives a display' } else { 'no display (Hybrid mode)' }
        '  {0,-9} {1} MiB in use | {2} | other GPUs: {3}' -f '', $d.VramUsed, $disp, $d.OtherGpus | Write-Host
    } else { '  {0,-9} {1}' -f 'GPU', 'no NVIDIA GPU visible (driver missing?)' | Write-Host }
    $pc = if ($d.PCores) { " ($($d.PCores) P-cores)" } else { '' }
    '  {0,-9} {1} | {2} cores / {3} threads{4}' -f 'CPU', $d.Cpu, $d.Cores, $d.Threads, $pc | Write-Host
    '  {0,-9} {1:N1} GiB | {2} module(s) {3} {4} MT/s' -f 'RAM', ($d.RamMiB / 1024), $d.Dimms, $d.RamType, $d.RamSpeed | Write-Host
    $ac = switch ($d.OnAc) { '1' { 'on AC' } '0' { 'ON BATTERY' } default { 'no battery' } }
    '  {0,-9} {1} | Lenovo mode: {2} | Windows plan: {3}' -f 'Power', $ac, $(if ($d.LenovoMode) { $d.LenovoMode } else { 'n/a' }), $d.PowerPlan | Write-Host
    Write-Host ('  {0,-9} {1}  - {2}' -f 'Profile', $d.Profile, $d.Why)
    Write-Host ''
    Show-C3Advice $d
    if ($write) {
        $p = Write-C3HardwareEnv $d
        Write-C3Ok ('saved ' + (Get-C3Tilde $p))
        Write-C3Note ('default model for this profile: ' + (Get-C3FileValue (Join-Path $script:Root "profiles\hardware\$($d.Profile).env") 'C3_DEFAULT_SLUG'))
    }
}

function Confirm-C3Detected {
    if (Test-Path -LiteralPath (Join-Path (Get-C3ConfigDir) 'hardware.env')) { return }
    Write-C3Step 'First run: detecting hardware (re-run any time with .\c3060.ps1 detect)'
    $d = Get-C3Hardware
    [void](Write-C3HardwareEnv $d)
    Write-C3Ok "profile $($d.Profile) ($($d.Why))"
    Show-C3Advice $d
}

# ----------------------------------------------------------------------------- list / show

function Get-C3Budget {
    $cfg = Get-C3ConfigDir
    $prof = Join-Path $script:Root ("profiles\hardware\{0}.env" -f (Get-C3ProfileId))
    $v = Get-C3FileValue (Join-Path $cfg 'hardware.env') 'C3_DETECTED_VRAM_MIB'
    if (-not $v) { $v = Get-C3FileValue $prof 'C3_HW_VRAM_MIB' }
    $r = Get-C3FileValue (Join-Path $cfg 'hardware.env') 'C3_DETECTED_RAM_MIB'
    if (-not $r) { $r = [int](Get-C3FileValue $prof 'C3_HW_RAM_GB') * 1024 }
    return @{ Vram = [int]$v; Ram = [int]$r }
}

function Invoke-C3List([string[]]$A) {
    $all = ($A -contains '--all') -or ($A -contains '-a')
    $pick = ''
    $i = [array]::IndexOf($A, '--pick'); if ($i -ge 0 -and $i + 1 -lt $A.Count) { $pick = $A[$i + 1] }
    $b = Get-C3Budget
    $def = Get-C3Value (Get-C3Merged) 'C3_DEFAULT_SLUG'
    Write-C3Step ("Models for {0} ({1} MiB VRAM + {2:N0} GiB RAM)" -f (Get-C3ProfileId), $b.Vram, ($b.Ram / 1024))
    Write-Host ('  {0,-30} {1,8} {2,5}  {3,-22} {4}' -f 'SLUG', 'SIZE', 'CTX', 'GOOD FOR', 'WHAT') -ForegroundColor DarkGray
    $hidden = 0
    foreach ($slug in (Get-C3Slugs)) {
        $kv = Read-C3EnvFile (Get-C3SlugPath $slug)
        $picks = [string]$kv['C3_PICK']
        if ($pick -and (",$picks," -notlike "*,$pick,*")) { continue }
        $fits = ([int]$kv['C3_MIN_VRAM_MIB'] -le $b.Vram) -and (([int]$kv['C3_MIN_MEM_GB'] * 1000) -le ($b.Vram + $b.Ram))
        if (-not $fits) { $hidden++; if (-not $all) { continue } }
        $size = [int64]$kv['C3_FILE_BYTES']; if ($kv.Contains('C3_MMPROJ_BYTES') -and $kv['C3_MMPROJ_BYTES']) { $size += [int64]$kv['C3_MMPROJ_BYTES'] }
        $mark = ' '; if (-not $fits) { $mark = 'x' } elseif (Test-C3Downloaded $slug) { $mark = 'v' }
        $star = ' '; if ($slug -eq $def) { $star = '*' }
        $title = [string]$kv['C3_TITLE']; if ($kv['C3_STATUS'] -ne 'verified') { $title += " [$($kv['C3_STATUS'])]" }
        $line = '{0} {1,-30} {2,8} {3,5}  {4,-22} {5} {6}' -f $star, $slug, (Format-C3Bytes $size), ('{0}K' -f ([int]$kv['LLAMA_ARG_CTX_SIZE'] / 1024)), $picks, $mark, $title
        if ($fits) { Write-Host $line } else { Write-Host $line -ForegroundColor DarkGray }
    }
    Write-Host ''
    Write-C3Note '* default for this machine   v downloaded   x needs more VRAM/RAM than detected'
    if (-not $all -and $hidden -gt 0) { Write-C3Note "$hidden more slug(s) need a bigger GPU or more RAM: .\c3060.ps1 list --all" }
}

function Invoke-C3Show([string[]]$A) {
    $slug = @($A | Where-Object { $_ -notlike '-*' })[0]
    Assert-C3Slug $slug
    $path = Get-C3SlugPath $slug
    foreach ($l in [System.IO.File]::ReadAllLines($path, [System.Text.Encoding]::UTF8)) {
        if (-not $l.StartsWith('#')) { break }
        $t = $l -replace '^# ?', ''
        if ($t -notmatch '^[=-]+$') { Write-Host "  $t" }
    }
    $i = Get-C3SlugInfo $slug
    Write-C3Step 'Files'
    Write-Host ("  {0}/{1} @ {2}" -f $i.Env['C3_HF_REPO'], $i.Env['C3_HF_FILE'], ([string]$i.Env['C3_HF_REVISION']).Substring(0, 10))
    $st = if (Test-C3Downloaded $slug) { '(downloaded)' } else { '(not downloaded)' }
    Write-Host ("  local: {0} {1}" -f (Get-C3Tilde $i.Model), $st)
    Write-C3Step 'llama-server settings from this slug'
    foreach ($k in $i.Env.Keys) { if ($k -like 'LLAMA_ARG_*') { Write-Host "  $k=$($i.Env[$k])" } }
    $py = Get-C3Python
    if ($py) {
        Write-C3Step "Estimate for this machine ($(Get-C3ProfileId))"
        $pyArgs = @(); if ($py.Count -gt 1) { $pyArgs += $py[1..($py.Count - 1)] }
        # Piped output: ask Python for UTF-8 and read it as UTF-8, or the ANSI code page mangles the estimate.
        $oldEnc = [Console]::OutputEncoding; $oldPyEnc = $env:PYTHONIOENCODING; $env:PYTHONIOENCODING = 'utf-8'
        try {
            try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch { }
            & $py[0] @pyArgs (Join-Path $script:Root 'tools\vram_calc.py') --slug $slug --hw (Get-C3ProfileId) | Select-Object -Skip 2 | ForEach-Object { Write-Host $_ }
        } finally {
            try { [Console]::OutputEncoding = $oldEnc } catch { }
            if ($null -eq $oldPyEnc) { Remove-Item Env:PYTHONIOENCODING -ErrorAction SilentlyContinue } else { $env:PYTHONIOENCODING = $oldPyEnc }
        }
    }
}

# ----------------------------------------------------------------------------- download

function Get-C3File([string]$Repo, [string]$Rev, [string]$File, [string]$Sha, [int64]$Bytes, [string]$Dir) {
    if (-not (Test-Path -LiteralPath $Dir)) { New-Item -ItemType Directory -Path $Dir -Force | Out-Null }
    $dest = Join-Path $Dir $File; $part = "$dest.part"; $marker = Join-Path $Dir ".$File.sha256"
    if ((Test-Path -LiteralPath $dest) -and (Get-Item -LiteralPath $dest).Length -eq $Bytes) {
        if ((Test-Path -LiteralPath $marker) -and ((Get-Content -LiteralPath $marker -Raw).Trim() -eq $Sha)) { Write-C3Ok "$File already downloaded"; return }
        Write-Host "  checking $File ..." -NoNewline
        if ((Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash.ToLower() -eq $Sha) {
            Write-Host ' ok'; [System.IO.File]::WriteAllText($marker, $Sha, $script:Utf8NoBom); return
        }
        Write-Host ' sha256 mismatch, downloading again'; Remove-Item -LiteralPath $dest -Force
    }
    $have = 0; if (Test-Path -LiteralPath $part) { $have = (Get-Item -LiteralPath $part).Length }
    $qual = Split-Path -Qualifier $Dir -ErrorAction SilentlyContinue
    if ($qual) {
        $free = (New-Object System.IO.DriveInfo($qual)).AvailableFreeSpace
        if ($free -lt ($Bytes - $have + 256MB)) {
            Stop-C3 ("not enough disk space on {0}: need {1} more, {2} free (.\c3060.ps1 settings set C3_MODEL_DIR=D:\models)" -f $qual, (Format-C3Bytes ($Bytes - $have)), (Format-C3Bytes $free))
        }
    }
    $endpoint = if ($env:HF_ENDPOINT) { $env:HF_ENDPOINT.TrimEnd('/') } else { 'https://huggingface.co' }
    $url = "$endpoint/$Repo/resolve/$Rev/$File"
    Write-Host ("  {0}  {1}{2}" -f $File, (Format-C3Bytes $Bytes), $(if ($have -gt 0) { " (resuming at $(Format-C3Bytes $have))" } else { '' }))
    $curl = Get-Command 'curl.exe' -ErrorAction SilentlyContinue
    for ($try = 1; $try -le 4; $try++) {
        if ((Test-Path -LiteralPath $part) -and (Get-Item -LiteralPath $part).Length -ge $Bytes) { break }
        if ($curl) {
            $cargs = @('-fL', '--progress-bar', '--connect-timeout', '20', '-A', "config-3060/$script:C3Version", '-C', '-', '-o', $part, $url)
            if ($env:HF_TOKEN) {
                ('header = "Authorization: Bearer {0}"' -f $env:HF_TOKEN) | & $curl.Source -K - @cargs
            } else {
                & $curl.Source @cargs
            }
            if ($LASTEXITCODE -eq 0) { break }
        } else {
            $old = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
            try {
                $h = @{}; if ($env:HF_TOKEN) { $h['Authorization'] = "Bearer $env:HF_TOKEN" }
                Invoke-WebRequest -Uri $url -OutFile $part -Headers $h -UseBasicParsing
                break
            } catch { } finally { $ProgressPreference = $old }
        }
        if ($try -eq 4) { Stop-C3 "download failed: $url (run the same command again to resume)" }
        Write-C3Warn "download interrupted, retrying ($try/3) ..."
        Start-Sleep -Seconds 5
    }
    $got = (Get-Item -LiteralPath $part).Length
    if ($got -ne $Bytes) { Stop-C3 "${File}: got $got bytes, expected $Bytes (run again to resume)" }
    Write-Host '  verifying sha256 ...' -NoNewline
    $h = (Get-FileHash -LiteralPath $part -Algorithm SHA256).Hash.ToLower()
    if ($h -ne $Sha) { Remove-Item -LiteralPath $part -Force; Write-Host ' MISMATCH'; Stop-C3 "${File}: sha256 does not match the catalog; the partial file was deleted" }
    Write-Host ' ok'
    Move-Item -LiteralPath $part -Destination $dest -Force
    [System.IO.File]::WriteAllText($marker, $Sha, $script:Utf8NoBom)
}

function Save-C3Slug([string]$Slug) {
    $i = Get-C3SlugInfo $Slug
    if (-not $i.Env['C3_HF_REVISION']) { Stop-C3 "$Slug is not pinned (python tools\catalog.py pin $Slug)" }
    Write-C3Step ("Downloading {0} -> {1}" -f $Slug, (Get-C3Tilde $i.Dir))
    Get-C3File $i.Env['C3_HF_REPO'] $i.Env['C3_HF_REVISION'] $i.Env['C3_HF_FILE'] $i.Env['C3_SHA256'] ([int64]$i.Env['C3_FILE_BYTES']) $i.Dir
    if ($i.Mmproj) {
        Get-C3File $i.Env['C3_HF_REPO'] $i.Env['C3_HF_REVISION'] $i.Env['C3_MMPROJ_FILE'] $i.Env['C3_MMPROJ_SHA256'] ([int64]$i.Env['C3_MMPROJ_BYTES']) $i.Dir
    }
}

function Invoke-C3Download([string[]]$A) {
    $slugs = @()
    foreach ($a in $A) {
        if ($a -eq '--default') { Confirm-C3Detected; $slugs += (Get-C3Value (Get-C3Merged) 'C3_DEFAULT_SLUG') }
        elseif ($a -like '-*') { Stop-C3 "download: unknown option $a" }
        else { $slugs += $a }
    }
    if ($slugs.Count -eq 0) { Stop-C3 'usage: .\c3060.ps1 download <slug>... | --default' }
    foreach ($s in $slugs) { Assert-C3Slug $s }
    foreach ($s in $slugs) { Save-C3Slug $s }
    Write-C3Ok "done. Start it: .\c3060.ps1 launch $($slugs[0])"
}

function Invoke-C3Models {
    $md = Get-C3ModelDir
    Write-C3Step ('Models in ' + (Get-C3Tilde $md))
    if (-not (Test-Path -LiteralPath $md)) { Write-C3Note 'nothing downloaded yet'; return }
    $total = 0
    foreach ($f in Get-ChildItem -LiteralPath $md -Recurse -File | Where-Object { $_.Name -like '*.gguf' -or $_.Name -like '*.part' }) {
        $total += $f.Length
        Write-Host ('  {0,9}  {1}' -f (Format-C3Bytes $f.Length), $f.FullName.Substring($md.Length + 1))
    }
    Write-Host ('  total {0}' -f (Format-C3Bytes $total))
}

function Invoke-C3Remove([string[]]$A) {
    $slug = @($A | Where-Object { $_ -notlike '-*' })[0]
    Assert-C3Slug $slug
    $i = Get-C3SlugInfo $slug
    if (-not (Test-Path -LiteralPath $i.Model)) { Stop-C3 "$slug is not downloaded" }
    $others = @(Get-C3Slugs | Where-Object { $_ -ne $slug -and (Get-C3SlugInfo $_).Model -eq $i.Model })
    if ($others.Count) { Write-C3Warn ('the same file is used by: ' + ($others -join ', ')) }
    if (-not (Confirm-C3 ("Delete {0} ({1})?" -f (Get-C3Tilde $i.Model), (Format-C3Bytes (Get-Item -LiteralPath $i.Model).Length)))) { return }
    Remove-Item -LiteralPath $i.Model -Force
    Remove-Item -LiteralPath (Join-Path $i.Dir (".{0}.sha256" -f $i.Env['C3_HF_FILE'])) -Force -ErrorAction SilentlyContinue
    Write-C3Ok 'deleted'
}

# ----------------------------------------------------------------------------- install (native llama.cpp)

function Get-C3NativeDir { return (Join-Path (Get-C3DataDir) 'llama.cpp') }

function Get-C3NativeExe {
    $b = $env:C3_LLAMA_SERVER
    if (-not $b) { $b = Get-C3FileValue (Join-Path (Get-C3ConfigDir) 'settings.env') 'C3_LLAMA_SERVER' }
    if ($b) { if (Test-Path -LiteralPath $b) { return $b } else { Stop-C3 "C3_LLAMA_SERVER=$b does not exist" } }
    $cur = Join-Path (Get-C3NativeDir) 'current.txt'
    if (Test-Path -LiteralPath $cur) {
        $p = Join-Path ((Get-Content -LiteralPath $cur -Raw).Trim()) 'llama-server.exe'
        if (Test-Path -LiteralPath $p) { return $p }
    }
    $c = Get-Command 'llama-server.exe' -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    return ''
}

function Invoke-C3Install([string[]]$A) {
    $cuda = '12'; $force = $A -contains '--force'
    $i = [array]::IndexOf($A, '--cuda'); if ($i -ge 0) { $cuda = $A[$i + 1] }
    switch ($cuda) { '12' { $cv = '12.4' } '13' { $cv = '13.5' } default { Stop-C3 '--cuda must be 12 or 13' } }
    $d = Get-C3Hardware
    if ($d.Cuda) {
        if ([version]($d.Cuda + '.0') -lt [version]($cv + '.0')) {
            Stop-C3 "the NVIDIA driver supports CUDA $($d.Cuda) but this build needs $cv. Update the driver (or try --cuda 12)."
        }
    } else { Write-C3Warn 'nvidia-smi not found; installing anyway' }
    $build = $script:LlamaBuild
    $asset = "llama-$build-bin-win-cuda-$cv-x64.zip"
    $cudart = "cudart-llama-bin-win-cuda-$cv-x64.zip"
    $base = "https://github.com/ggml-org/llama.cpp/releases/download/$build"
    $dest = Join-Path (Get-C3NativeDir) "$build-cuda$cuda"
    if ((Test-Path -LiteralPath (Join-Path $dest 'llama-server.exe')) -and -not $force) {
        Write-C3Ok "llama.cpp $build (CUDA $cv) is already installed"
    } else {
        Write-C3Step "Installing llama.cpp $build, CUDA $cv build (about 770 MB) -> $(Get-C3Tilde $dest)"
        $tmp = "$dest.tmp"
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
        New-Item -ItemType Directory -Path $tmp -Force | Out-Null
        $curl = Get-Command 'curl.exe' -ErrorAction SilentlyContinue
        foreach ($f in @($asset, $cudart)) {
            Write-Host "  $f"
            $out = Join-Path $tmp $f
            if ($curl) { & $curl.Source -fL --progress-bar -o $out "$base/$f"; if ($LASTEXITCODE -ne 0) { Stop-C3 "download failed: $base/$f" } }
            else { $ProgressPreference = 'SilentlyContinue'; Invoke-WebRequest -Uri "$base/$f" -OutFile $out -UseBasicParsing }
            Expand-Archive -LiteralPath $out -DestinationPath (Join-Path $tmp 'x') -Force
        }
        $exe = Get-ChildItem -LiteralPath (Join-Path $tmp 'x') -Recurse -Filter 'llama-server.exe' | Select-Object -First 1
        if (-not $exe) { Stop-C3 "llama-server.exe not found in $asset (archive layout changed?)" }
        # cudart DLLs must sit next to the exe
        Get-ChildItem -LiteralPath (Join-Path $tmp 'x') -Recurse -Filter '*.dll' | Where-Object { $_.DirectoryName -ne $exe.DirectoryName } |
            ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $exe.DirectoryName -Force }
        if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
        Move-Item -LiteralPath $exe.DirectoryName -Destination $dest
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
    [System.IO.File]::WriteAllText((Join-Path (Get-C3NativeDir) 'current.txt'), $dest, $script:Utf8NoBom)
    Write-C3Step 'Checking the GPU from llama.cpp'
    & (Join-Path $dest 'llama-server.exe') --version 2>&1 | ForEach-Object { "$_" } | Where-Object { $_ -match 'CUDA|Device|version|built' } | Select-Object -First 6 | ForEach-Object { Write-Host "  $_" }
    Write-C3Ok 'installed. .\c3060.ps1 launch now uses it'
    Write-C3Note 'recommended once: NVIDIA Control Panel > Manage 3D settings > Program settings > add llama-server.exe >'
    Write-C3Note '"CUDA - Sysmem Fallback Policy" = "Prefer No Sysmem Fallback" (docs/WINDOWS.md)'
}

# ----------------------------------------------------------------------------- instances

function Get-C3MetaPath([string]$Port) { return (Join-Path (Get-C3RunDir) "p$Port.meta") }
function Get-C3Meta([string]$Port, [string]$Key) { return (Get-C3FileValue (Get-C3MetaPath $Port) $Key) }
function Get-C3Instances {
    $out = @()
    foreach ($f in Get-ChildItem -LiteralPath (Get-C3RunDir) -Filter 'p*.meta' -ErrorAction SilentlyContinue) { $out += $f.BaseName.Substring(1) }
    return ,$out
}
function Test-C3Alive([string]$Port) {
    $engine = Get-C3Meta $Port 'C3_ENGINE'
    if ($engine -eq 'native') {
        $procId = Get-C3Meta $Port 'C3_PID'
        if (-not $procId) { return $false }
        $p = Get-Process -Id ([int]$procId) -ErrorAction SilentlyContinue
        return ($null -ne $p -and $p.ProcessName -eq 'llama-server')
    }
    if ($engine -eq 'docker') {
        $r = & docker inspect -f '{{.State.Running}}' (Get-C3Meta $Port 'C3_CONTAINER') 2>$null
        return ($r -eq 'true')
    }
    return $false
}
function Get-C3ProbeHost([string]$Bind) { if (-not $Bind -or $Bind -eq '0.0.0.0') { return '127.0.0.1' } return $Bind }

function Get-C3Logs([string]$Port) {
    if ((Get-C3Meta $Port 'C3_ENGINE') -eq 'docker') { return (& docker logs (Get-C3Meta $Port 'C3_CONTAINER') 2>&1 | ForEach-Object { "$_" }) }
    $log = Join-Path (Get-C3RunDir) "p$Port.log"
    if (Test-Path -LiteralPath $log) { return (Get-Content -LiteralPath $log) }
    return @()
}

function Show-C3LoadSummary([string]$Port) {
    $layers = ''; $gw = 0.0; $gk = 0.0; $gc = 0.0; $cw = 0.0; $ctx = ''
    foreach ($l in (Get-C3Logs $Port)) {
        if ($l -match 'offloaded (\d+/\d+) layers to GPU') { $layers = $Matches[1] }
        elseif ($l -match 'CUDA\d+ model buffer size\s*=\s*([\d.]+) MiB') { $gw += [double]$Matches[1] }
        elseif ($l -match 'CUDA\d+ (KV|RS) buffer size\s*=\s*([\d.]+) MiB') { $gk += [double]$Matches[2] }
        elseif ($l -match 'CUDA\d+ compute buffer size\s*=\s*([\d.]+) MiB') { $gc = [double]$Matches[1] }
        elseif ($l -match 'CPU(_Mapped|_REPACK)? model buffer size\s*=\s*([\d.]+) MiB') { $cw += [double]$Matches[2] }
        elseif ($l -match 'n_ctx\s+=\s*(\d+)' -and -not $ctx) { $ctx = $Matches[1] }
    }
    if ($layers -or $gw) {
        $s = '  GPU layers {0} | VRAM: weights {1:N2} GiB + KV {2:N2} GiB + compute {3:N2} GiB' -f $layers, ($gw / 1024), ($gk / 1024), ($gc / 1024)
        if ($cw -gt 0) { $s += (' | in RAM: {0:N2} GiB' -f ($cw / 1024)) }
        if ($ctx) { $s += " | context $ctx" }
        Write-Host $s
    }
    $q = Invoke-C3NvidiaSmi @('--query-gpu=memory.used,memory.total', '--format=csv,noheader,nounits')
    if ($q) { $f = ([string]@($q)[0]).Split(','); Write-Host ('  nvidia-smi: {0} of {1} MiB in use' -f $f[0].Trim(), $f[1].Trim()) }
}

function Show-C3FailureHints([string]$Port) {
    $logs = @(Get-C3Logs $Port)
    Write-C3Err 'llama-server did not come up. Last lines of its log:'
    $logs | Select-Object -Last 25 | ForEach-Object { Write-Host "    $_" }
    $all = $logs -join "`n"
    if ($all -match 'out of memory|cudaMalloc failed|failed to allocate|unable to allocate') { Write-C3Note 'VRAM ran out: try --ctx 16384, close other GPU programs, or a smaller quant (.\c3060.ps1 list)' }
    elseif ($all -match 'unknown model architecture') { Write-C3Note 'this llama.cpp is too old for the model: .\c3060.ps1 install --force' }
    elseif ($all -match 'CUDA driver version is insufficient|no CUDA-capable device') { Write-C3Note 'update the NVIDIA driver, then .\c3060.ps1 detect' }
    elseif ($all -match 'address already in use|bind') { Write-C3Note 'the port is taken: --port 8070, or stop the other server' }
    Write-C3Note "full log: .\c3060.ps1 logs --port $Port"
}

function Wait-C3Ready([string]$Port, [string]$Bind, [int]$Timeout) {
    $url = 'http://{0}:{1}/health' -f (Get-C3ProbeHost $Bind), $Port
    $t0 = Get-Date
    Write-Host '  loading the model ' -NoNewline
    while ($true) {
        $code = Get-C3HttpCode $url
        if ($code -eq 200) { Write-Host (' ready ({0:N0} s)' -f ((Get-Date) - $t0).TotalSeconds); return 0 }
        if (-not (Test-C3Alive $Port)) { Write-Host ''; return 2 }
        if (((Get-Date) - $t0).TotalSeconds -ge $Timeout) { Write-Host ''; return 1 }
        Write-Host '.' -NoNewline
        Start-Sleep -Seconds 2
    }
}

function Format-C3Args([string]$s) {
    # split on spaces (C3_EXTRA_ARGS has no quoting) and re-quote anything with spaces
    $out = @()
    foreach ($t in ($s -split '\s+' | Where-Object { $_ -ne '' })) { $out += $t }
    return ,$out
}

function Start-C3Native([string]$Port, $Store, [string[]]$ExtraArgs) {
    # cmd.exe /c "llama-server ... > log 2>&1", started with CreateNoWindow: the server
    # gets its own hidden console, so closing this PowerShell window does not stop it.
    $exe = Get-C3NativeExe
    if (-not $exe) { Stop-C3 'no llama-server.exe: run .\c3060.ps1 install' }
    $log = Join-Path (Get-C3RunDir) "p$Port.log"
    $saved = @{}
    foreach ($e in @(Get-ChildItem Env: | Where-Object { $_.Name -cmatch '^(LLAMA_ARG_|LLAMA_API_KEY$)' })) {
        $saved[$e.Name] = $e.Value; Remove-Item -LiteralPath ("Env:" + $e.Name)
    }
    try {
        foreach ($k in $Store.Values.Keys) {
            if ($k -cmatch '^(LLAMA_ARG_|LLAMA_API_KEY$)') { Set-Item -LiteralPath ("Env:" + $k) -Value ([string]$Store.Values[$k]) }
        }
        $argLine = (@($ExtraArgs | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' ')
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = Join-Path $env:SystemRoot 'System32\cmd.exe'
        $psi.Arguments = '/d /s /c ""' + $exe + '" ' + $argLine + ' > "' + $log + '" 2>&1"'
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.WorkingDirectory = Split-Path -Parent $exe
        $wrapper = [System.Diagnostics.Process]::Start($psi)
    } finally {
        foreach ($k in @($Store.Values.Keys)) { if ($k -cmatch '^(LLAMA_ARG_|LLAMA_API_KEY$)') { Remove-Item -LiteralPath ("Env:" + $k) -ErrorAction SilentlyContinue } }
        foreach ($k in $saved.Keys) { Set-Item -LiteralPath ("Env:" + $k) -Value $saved[$k] }
    }
    for ($i = 0; $i -lt 30; $i++) {
        $child = Get-CimInstance Win32_Process -Filter ("ParentProcessId={0} AND Name='llama-server.exe'" -f $wrapper.Id) -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($child) { return [string]$child.ProcessId }
        if ($wrapper.HasExited) { break }
        Start-Sleep -Milliseconds 200
    }
    return [string]$wrapper.Id
}

function Invoke-C3Compose([string[]]$ComposeArgs, [hashtable]$Vars) {
    foreach ($k in $Vars.Keys) { Set-Item -LiteralPath ("Env:" + $k) -Value ([string]$Vars[$k]) }
    try {
        & docker compose @ComposeArgs
        if ($LASTEXITCODE -ne 0) { Stop-C3 'docker compose failed' }
    } finally { foreach ($k in $Vars.Keys) { Remove-Item -LiteralPath ("Env:" + $k) -ErrorAction SilentlyContinue } }
}

function Write-C3Meta([string]$Port, [string[]]$Pairs) {
    [System.IO.File]::WriteAllText((Get-C3MetaPath $Port), (($Pairs -join "`r`n") + "`r`n"), $script:Utf8NoBom)
}

function Invoke-C3Launch([string[]]$A) {
    $slug = ''; $engReq = ''; $ctx = ''; $port = ''; $sets = @(); $dry = $false; $wait = $true; $dl = $false
    for ($i = 0; $i -lt $A.Count; $i++) {
        switch -Exact ($A[$i]) {
            '--native' { $engReq = 'native' }
            '--docker' { $engReq = 'docker' }
            '--ctx' { $ctx = $A[++$i] }
            '--port' { $port = $A[++$i] }
            '--set' { $sets += $A[++$i] }
            '--dry-run' { $dry = $true }
            '--no-wait' { $wait = $false }
            { $_ -in @('--download', '-y', '--yes') } { $dl = $true; $script:Yes = $true }
            { $_ -in @('-h', '--help') } {
                Write-Host 'usage: .\c3060.ps1 launch [slug] [--native|--docker] [--ctx N] [--port N] [--set KEY=VALUE] [--download] [--dry-run] [--no-wait]'
                return
            }
            default { if ($A[$i] -like '-*') { Stop-C3 "launch: unknown option $($A[$i])" } else { $slug = $A[$i] } }
        }
    }
    Confirm-C3Detected
    if (-not $slug) {
        $slug = Get-C3Value (Get-C3Merged) 'C3_DEFAULT_SLUG'
        Write-Host "No model given: using this machine's default, $slug"
    }
    Assert-C3Slug $slug
    $s = Get-C3Merged $slug
    if ($ctx) { Set-C3Value $s 'LLAMA_ARG_CTX_SIZE' $ctx '--ctx' }
    if ($port) { Set-C3Value $s 'C3_PORT' $port '--port' }
    foreach ($kv in $sets) {
        $j = $kv.IndexOf('='); if ($j -lt 1) { Stop-C3 "--set needs KEY=VALUE, got '$kv'" }
        $k = $kv.Substring(0, $j); if ($k -cnotmatch '^(LLAMA_ARG_|LLAMA_API_KEY$|C3_)') { Stop-C3 '--set: only LLAMA_ARG_*, LLAMA_API_KEY and C3_* keys' }
        Set-C3Value $s $k $kv.Substring($j + 1) '--set'
    }
    $port = Get-C3Value $s 'C3_PORT' '8060'
    $bind = Get-C3Value $s 'C3_BIND' '127.0.0.1'
    $alias = Get-C3Value $s 'C3_ALIAS' $slug
    if (-not $dry) {
        if (Test-C3Alive $port) { Stop-C3 "port $port already runs $(Get-C3Meta $port 'C3_SLUG'): .\c3060.ps1 stop --port $port" }
        if ((Get-C3HttpCode ('http://{0}:{1}/health' -f (Get-C3ProbeHost $bind), $port)) -ne 0) { Stop-C3 "something else already answers on port $port" }
        if (-not (Test-C3Downloaded $slug)) {
            $info = Get-C3SlugInfo $slug
            if ($dl -or (Confirm-C3 ("{0} is not downloaded yet ({1}). Download it now?" -f $slug, (Format-C3Bytes $info.Bytes)))) { Save-C3Slug $slug }
            else { Stop-C3 "download it first: .\c3060.ps1 download $slug" }
        }
    }
    $engine = $engReq
    if (-not $engine) { $engine = Get-C3Value $s 'C3_ENGINE' 'auto' }
    if ($engine -eq 'auto') { if (Get-C3NativeExe) { $engine = 'native' } elseif (Get-Command docker -ErrorAction SilentlyContinue) { $engine = 'docker' } else { $engine = 'native' } }
    $info = Get-C3SlugInfo $slug
    $md = Get-C3ModelDir
    if ($engine -eq 'docker') {
        $rel = $info.Model.Substring($md.Length + 1) -replace '\\', '/'
        Set-C3Value $s 'LLAMA_ARG_MODEL' "/models/$rel"
        if ($info.Mmproj) { Set-C3Value $s 'LLAMA_ARG_MMPROJ' ('/models/' + ($info.Mmproj.Substring($md.Length + 1) -replace '\\', '/')) }
        Set-C3Value $s 'LLAMA_ARG_HOST' ''; Set-C3Value $s 'LLAMA_ARG_PORT' ''
    } else {
        Set-C3Value $s 'LLAMA_ARG_MODEL' $info.Model
        if ($info.Mmproj) { Set-C3Value $s 'LLAMA_ARG_MMPROJ' $info.Mmproj }
        Set-C3Value $s 'LLAMA_ARG_HOST' $bind; Set-C3Value $s 'LLAMA_ARG_PORT' $port
    }
    Set-C3Value $s 'LLAMA_ARG_ALIAS' $alias
    $extra = Get-C3Value $s 'C3_EXTRA_ARGS'
    $sleep = Get-C3Value $s 'C3_SLEEP_IDLE_SECONDS' '-1'
    if ($sleep -match '^\d+$') { $extra = "$extra --sleep-idle-seconds $sleep" }
    $extraList = Format-C3Args $extra
    if ($bind -notin @('127.0.0.1', 'localhost', '::1') -and -not (Get-C3Value $s 'LLAMA_API_KEY')) {
        Write-C3Warn "C3_BIND=$bind exposes the API to your network without a key: .\c3060.ps1 settings set LLAMA_API_KEY=<secret>"
    }
    if ($dry) {
        Write-C3Step "Merged settings for $slug (engine: $engine)"
        Show-C3Store $s
        Write-C3Step 'Would run'
        Write-Host ('  {0} {1}' -f $(if (Get-C3NativeExe) { Get-C3NativeExe } else { 'llama-server.exe' }), ($extraList -join ' '))
        return
    }
    $envFile = Join-Path (Get-C3RunDir) "p$port.env"
    Write-C3EnvFile $s $envFile
    Write-C3Step "Starting $slug ($engine) on ${bind}:$port"
    $procId = ''; $ctr = ''
    if ($engine -eq 'docker') {
        $ctr = "config3060-p$port"
        $image = Get-C3Value $s 'C3_IMAGE' $script:DefaultImage
        Invoke-C3Compose @('-p', $ctr, '-f', (Join-Path $script:Root 'compose\llama-server.yml'), 'up', '-d', '--force-recreate') @{
            C3_ENV_FILE = $envFile; C3_MODEL_DIR = $md; C3_BIND = $bind; C3_PORT = $port; C3_EXTRA_ARGS = ($extraList -join ' ')
            C3_IMAGE = $image; C3_CONTAINER = $ctr; C3_SLUG = $slug; C3_GPU = $(if ($env:C3_GPU) { $env:C3_GPU } else { '0' })
        }
    } else {
        $procId = Start-C3Native $port $s $extraList
    }
    Write-C3Meta $port @("C3_SLUG=$slug", "C3_ENGINE=$engine", "C3_PID=$procId", "C3_CONTAINER=$ctr", "C3_PORT=$port", "C3_BIND=$bind",
        "C3_ALIAS=$alias", ('C3_STARTED=' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')), "C3_MODEL_DIR=$md", "C3_ENV_FILE=$envFile")
    if (-not $wait) { Write-C3Ok 'started; .\c3060.ps1 status shows when it is ready'; return }
    $rc = Wait-C3Ready $port $bind ([int](Get-C3Value $s 'C3_START_TIMEOUT' '600'))
    if ($rc -ne 0) { Show-C3FailureHints $port; Stop-C3 'launch failed' }
    Show-C3LoadSummary $port
    $url = 'http://{0}:{1}' -f (Get-C3ProbeHost $bind), $port
    Write-C3Ok "$slug is ready"
    Write-Host ('  {0,-8} {1}' -f 'Chat UI', $url)
    Write-Host ('  {0,-8} {1}/v1   model: "{2}"' -f 'API', $url, $alias)
    Write-Host ('  {0,-8} {1}' -f 'Next', '.\c3060.ps1 verify | .\c3060.ps1 bench | .\c3060.ps1 stop')
}

function Show-C3Store($Store, [string]$Filter = '^(LLAMA_ARG_|LLAMA_API_KEY$|C3_(BIND|PORT|ENGINE|IMAGE|SLEEP_IDLE_SECONDS|EXTRA_ARGS|DEFAULT_SLUG|HW_PROFILE|MODEL_DIR|ALIAS|LLAMA_SERVER|START_TIMEOUT|RESTART)$)') {
    foreach ($k in $Store.Values.Keys) {
        if ($k -cnotmatch $Filter) { continue }
        $v = [string]$Store.Values[$k]
        if ($k -eq 'LLAMA_API_KEY' -or $k -like '*TOKEN*') { $v = '(hidden)' }
        Write-Host ('  {0,-46} ' -f "$k=$v") -NoNewline
        Write-Host $Store.Sources[$k] -ForegroundColor DarkGray
    }
}

function Get-C3TargetPorts([string[]]$A) {
    $i = [array]::IndexOf($A, '--port'); if ($i -ge 0) { return ,@($A[$i + 1]) }
    $all = Get-C3Instances
    $slug = @($A | Where-Object { $_ -notlike '-*' -and $_ -match '/' })[0]
    if ($slug) { return ,@($all | Where-Object { (Get-C3Meta $_ 'C3_SLUG') -eq $slug }) }
    if ($all.Count -gt 1 -and -not ($A -contains '--all')) { Stop-C3 ('several servers are known ({0}): pick one with --port N, or --all' -f ($all -join ', ')) }
    return ,$all
}

function Invoke-C3Stop([string[]]$A) {
    $ports = Get-C3TargetPorts $A
    if ($ports.Count -eq 0) { Write-Host 'nothing is running'; return }
    foreach ($p in $ports) {
        if ((Get-C3Meta $p 'C3_ENGINE') -eq 'docker') {
            $ctr = Get-C3Meta $p 'C3_CONTAINER'
            & docker rm -f $ctr 2>$null | Out-Null
        } else {
            $procId = Get-C3Meta $p 'C3_PID'
            if ($procId -and (Test-C3Alive $p)) { Stop-Process -Id ([int]$procId) -Force -ErrorAction SilentlyContinue }
        }
        Remove-Item -LiteralPath (Get-C3MetaPath $p) -Force -ErrorAction SilentlyContinue
        Write-C3Ok "stopped port $p"
    }
}

function Invoke-C3Status {
    Write-C3Step 'Servers'
    $any = $false
    foreach ($p in (Get-C3Instances)) {
        $any = $true
        $h = Get-C3ProbeHost (Get-C3Meta $p 'C3_BIND')
        $state = 'stopped (crashed? .\c3060.ps1 logs --port ' + $p + ')'
        if (Test-C3Alive $p) {
            switch (Get-C3HttpCode "http://${h}:$p/health") { 200 { $state = 'ready' } 503 { $state = 'loading' } default { $state = 'starting' } }
            try {
                $props = Invoke-RestMethod -Uri "http://${h}:$p/props" -TimeoutSec 2 -UseBasicParsing
                if ($props.is_sleeping) { $state = 'sleeping (unloaded until the next request)' }
                if ($props.default_generation_settings.n_ctx) { $state += " | ctx $($props.default_generation_settings.n_ctx)" }
            } catch { }
        }
        Write-Host ('  :{0,-5} {1,-30} {2,-7} {3}' -f $p, (Get-C3Meta $p 'C3_SLUG'), (Get-C3Meta $p 'C3_ENGINE'), $state)
    }
    if (-not $any) { Write-Host '  none (start one: .\c3060.ps1 launch)' }
    $q = Invoke-C3NvidiaSmi @('--query-gpu=name,memory.used,memory.total,utilization.gpu,temperature.gpu,power.draw,clocks.sm,pstate', '--format=csv,noheader,nounits')
    if ($q) {
        $f = ([string]@($q)[0]).Split(',') | ForEach-Object { $_.Trim() }
        Write-C3Step 'GPU'
        Write-Host ('  {0} | {1}/{2} MiB | {3}% busy | {4} C | {5} W | {6} MHz | {7}' -f $f[0], $f[1], $f[2], $f[3], $f[4], $f[5], $f[6], $f[7])
    }
}

function Invoke-C3LogsCmd([string[]]$A) {
    $ports = Get-C3TargetPorts $A
    $p = @($ports)[0]
    if (-not $p) { Stop-C3 'no server known' }
    if ((Get-C3Meta $p 'C3_ENGINE') -eq 'docker') {
        if ($A -contains '-f') { & docker logs -f --tail 100 (Get-C3Meta $p 'C3_CONTAINER') } else { & docker logs --tail 100 (Get-C3Meta $p 'C3_CONTAINER') }
        return
    }
    $log = Join-Path (Get-C3RunDir) "p$p.log"
    if ($A -contains '-f') { Get-Content -LiteralPath $log -Tail 100 -Wait } else { Get-Content -LiteralPath $log -Tail 100 }
}

# ----------------------------------------------------------------------------- verify / bench

$script:RedPng = 'iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAIAAAAlC+aJAAAAT0lEQVR42u3PQQkAAAgEsEty/UMZxgi+hcEKLNO+FgEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQGBywLPLIEA68ZURwAAAABJRU5ErkJggg=='

function Get-C3Target([string[]]$A) {
    $ports = Get-C3TargetPorts $A
    $p = @($ports)[0]
    if (-not $p) { Stop-C3 'no server is running: .\c3060.ps1 launch' }
    $slug = Get-C3Meta $p 'C3_SLUG'
    $s = if ($slug -and $slug -ne 'router' -and (Test-Path -LiteralPath (Get-C3SlugPath $slug))) { Get-C3Merged $slug } else { Get-C3Merged }
    return @{ Port = $p; Slug = $slug; Url = ('http://{0}:{1}' -f (Get-C3ProbeHost (Get-C3Meta $p 'C3_BIND')), $p); Key = (Get-C3Value $s 'LLAMA_API_KEY'); Alias = (Get-C3Meta $p 'C3_ALIAS'); Store = $s }
}

function Invoke-C3Verify([string[]]$A) {
    $t = Get-C3Target $A
    $fail = 0; $warn = 0
    Write-C3Step "Verifying $($t.Slug) on port $($t.Port)"
    if ((Get-C3HttpCode "$($t.Url)/health") -eq 200) { Write-C3Ok 'health' } else { Write-C3Err 'health: not ready'; return }
    $model = $t.Alias
    try { $m = Invoke-C3Api "$($t.Url)/v1/models" $null $t.Key; if (-not $model) { $model = $m.data[0].id }; Write-C3Ok ('model list (' + (($m.data | ForEach-Object { $_.id }) -join ', ') + ')') }
    catch { Write-C3Err "model list: $($_.Exception.Message)"; $fail++ }
    $picks = [string](Get-C3Value $t.Store 'C3_PICK')
    if ($picks -match '(^|,)embed(,|$)') {
        try {
            $r = Invoke-C3Api "$($t.Url)/v1/embeddings" @{ model = $model; input = @('task: search result | query: laptop cooling', 'title: none | text: Clean the fans to lower temperatures.') } $t.Key
            Write-C3Ok ('embeddings (dim {0})' -f $r.data[0].embedding.Count)
        } catch { Write-C3Err "embeddings: $($_.Exception.Message)"; $fail++ }
    } elseif ($picks -match '(^|,)fim(,|$)') {
        try {
            $r = Invoke-C3Api "$($t.Url)/infill" @{ input_prefix = "def add(a, b):`n    "; input_suffix = "`n`nprint(add(2, 3))`n"; n_predict = 24 } $t.Key
            if ($r.content -match 'return') { Write-C3Ok ('fill-in-the-middle: ' + $r.content.Trim()) } else { Write-C3Warn ('fill-in-the-middle: unexpected ' + $r.content); $warn++ }
        } catch { Write-C3Err "fill-in-the-middle: $($_.Exception.Message)"; $fail++ }
    } else {
        try {
            $r = Invoke-C3Api "$($t.Url)/v1/chat/completions" @{ model = $model; max_tokens = 2048; messages = @(@{ role = 'user'; content = 'Reply with exactly one word: pong' }) } $t.Key
            $txt = [string]$r.choices[0].message.content
            $tps = $r.timings.predicted_per_second
            if ($txt -match '(?i)pong') { Write-C3Ok ('chat reply ({0:N1} tok/s)' -f $tps) } elseif ($txt.Trim()) { Write-C3Warn "chat reply: answered '$($txt.Trim())'"; $warn++ } else { Write-C3Err 'chat reply: empty'; $fail++ }
        } catch { Write-C3Err "chat reply: $($_.Exception.Message)"; $fail++ }
        try {
            $tool = @{ type = 'function'; function = @{ name = 'get_weather'; description = 'Current weather for a city'; parameters = @{ type = 'object'; properties = @{ city = @{ type = 'string' } }; required = @('city') } } }
            $r = Invoke-C3Api "$($t.Url)/v1/chat/completions" @{ model = $model; max_tokens = 2048; tools = @($tool); messages = @(@{ role = 'user'; content = 'What is the weather in Jakarta right now? Use the tool.' }) } $t.Key
            $calls = $r.choices[0].message.tool_calls
            if ($calls -and $calls[0].function.name -eq 'get_weather') { Write-C3Ok ('tool call get_weather(' + $calls[0].function.arguments + ')') } else { Write-C3Warn 'tool call: the model answered without calling the tool'; $warn++ }
        } catch { Write-C3Err "tool call: $($_.Exception.Message)"; $fail++ }
        if (Get-C3Value $t.Store 'C3_MMPROJ_FILE') {
            try {
                $content = @(@{ type = 'text'; text = 'What colour fills this image? Answer with one word.' }, @{ type = 'image_url'; image_url = @{ url = "data:image/png;base64,$script:RedPng" } })
                $r = Invoke-C3Api "$($t.Url)/v1/chat/completions" @{ model = $model; max_tokens = 1024; messages = @(@{ role = 'user'; content = $content }) } $t.Key
                $txt = [string]$r.choices[0].message.content
                if ($txt -match '(?i)red') { Write-C3Ok "vision ('$($txt.Trim())')" } else { Write-C3Warn "vision: expected red, got '$($txt.Trim())'"; $warn++ }
            } catch { Write-C3Err "vision: $($_.Exception.Message)"; $fail++ }
        }
    }
    Write-Host ''
    if ($fail) { Write-C3Err "$fail check(s) failed"; Stop-C3 'verify failed' }
    Write-C3Ok ('all checks passed' + $(if ($warn) { " ($warn warning(s): small models do not always follow instructions)" } else { '' }))
}

function Invoke-C3Bench([string[]]$A) {
    $t = Get-C3Target $A
    if ($t.Slug -eq 'router') { Stop-C3 'bench one model at a time: .\c3060.ps1 launch <slug>' }
    $pps = @(512, 4096); $tg = 256; $runs = 3; $notes = ''
    for ($i = 0; $i -lt $A.Count; $i++) {
        switch ($A[$i]) { '--pp' { $pps = @($A[++$i].Split(',') | ForEach-Object { [int]$_ }) } '--tg' { $tg = [int]$A[++$i] } '--runs' { $runs = [int]$A[++$i] } '--notes' { $notes = $A[++$i] } }
    }
    $props = Invoke-C3Api "$($t.Url)/props" $null $t.Key
    $nctx = [int]$props.default_generation_settings.n_ctx
    $pps = @($pps | Where-Object { -not $nctx -or ($_ + $tg) -le $nctx })
    Write-C3Step "Benchmarking $($t.Slug) on port $($t.Port) (ctx $nctx, $runs runs + 1 warm-up, tg $tg)"
    $smiLog = Join-Path (Get-C3RunDir) 'bench-smi.csv'
    $smi = $null
    $smiExe = Join-Path $env:SystemRoot 'System32\nvidia-smi.exe'
    if (Test-Path -LiteralPath $smiExe) {
        $smi = Start-Process -FilePath $smiExe -ArgumentList @('--query-gpu=power.draw,temperature.gpu,clocks.sm,memory.used,utilization.gpu', '--format=csv,noheader,nounits', '-lms', '500') -RedirectStandardOutput $smiLog -WindowStyle Hidden -PassThru
    }
    $text = 'In the quiet valley, the river bent around old stone bridges while farmers moved their carts toward the market, talking about rain, prices, and the coming harvest. '
    $toks = @((Invoke-C3Api "$($t.Url)/tokenize" @{ content = ($text * 4) } $t.Key).tokens)
    $res = @()
    try {
        foreach ($pp in $pps) {
            $prompt = New-Object System.Collections.Generic.List[int]
            while ($prompt.Count -lt $pp) { foreach ($x in $toks) { if ($prompt.Count -ge $pp) { break }; $prompt.Add([int]$x) } }
            [void](Invoke-C3Api "$($t.Url)/completion" @{ prompt = @($prompt.GetRange(0, [Math]::Min(64, $pp))); n_predict = 8; ignore_eos = $true; cache_prompt = $false } $t.Key)
            $ppS = @(); $tgS = @()
            for ($r = 1; $r -le $runs; $r++) {
                $o = Invoke-C3Api "$($t.Url)/completion" @{ prompt = $prompt.ToArray(); n_predict = $tg; ignore_eos = $true; cache_prompt = $false; temperature = 0.0 } $t.Key
                $ppS += [double]$o.timings.prompt_per_second; $tgS += [double]$o.timings.predicted_per_second
                Write-Host ('  pp{0} run {1}: prefill {2,8:N1} tok/s | generate {3,6:N1} tok/s' -f $pp, $r, $o.timings.prompt_per_second, $o.timings.predicted_per_second)
            }
            $res += [pscustomobject]@{ pp = $pp; pp_tps = (($ppS | Sort-Object)[[int][Math]::Floor($ppS.Count / 2)]); tg_tps = (($tgS | Sort-Object)[[int][Math]::Floor($tgS.Count / 2)]) }
        }
    } finally { if ($smi) { Stop-Process -Id $smi.Id -Force -ErrorAction SilentlyContinue } }
    $gpu = ''; $vramCell = '? MiB'; $pwrCell = '? W / ? C'
    $inv = [Globalization.CultureInfo]::InvariantCulture
    if (Test-Path -LiteralPath $smiLog) {
        $rows = @(Get-Content -LiteralPath $smiLog | ForEach-Object { $f = $_.Split(','); if ($f.Count -ge 5) { [pscustomobject]@{ w = [double]$f[0]; c = [int]$f[1]; mhz = [int]$f[2]; mib = [int]$f[3]; util = [int]$f[4] } } })
        if ($rows.Count) {
            $busy = @($rows | Where-Object { $_.util -ge 50 }); if (-not $busy.Count) { $busy = $rows }
            $wAvg = ($busy | Measure-Object w -Average).Average; $cMax = ($rows | Measure-Object c -Maximum).Maximum; $mibMax = ($rows | Measure-Object mib -Maximum).Maximum
            $gpu = [string]::Format($inv, '{0:F1} W avg, {1} C max, {2} MiB VRAM peak', $wAvg, $cMax, $mibMax)
            $vramCell = [string]::Format($inv, '{0} MiB', $mibMax); $pwrCell = [string]::Format($inv, '{0:F1} W / {1} C', $wAvg, $cMax)
        }
        Remove-Item -LiteralPath $smiLog -Force -ErrorAction SilentlyContinue
    }
    Write-Host ''
    foreach ($r in $res) { Write-Host ('  pp{0,-6} prefill {1,8:N1} tok/s   generate {2,6:N1} tok/s' -f $r.pp, $r.pp_tps, $r.tg_tps) }
    if ($gpu) { Write-Host "  GPU: $gpu" }
    $machine = Get-C3FileValue (Join-Path (Get-C3ConfigDir) 'hardware.env') 'C3_DETECTED_MACHINE' (Get-C3ProfileId)
    $gpuName = (Get-C3FileValue (Join-Path (Get-C3ConfigDir) 'hardware.env') 'C3_DETECTED_GPU' '?') -replace 'NVIDIA GeForce ', ''
    $ppCols = ($res | ForEach-Object { [string]::Format($inv, 'pp{0} {1:F0}', $_.pp, $_.pp_tps) }) -join ' / '
    Write-Host ''
    Write-Host '  Markdown row for BENCHMARKS.md:'
    Write-Host ('  ' + [string]::Format($inv, '| {0} | {1} - {2} (Windows) | `{3}` | {4} | {5}K | {6} | {7:F1} | {8} | {9} | {10} |', (Get-Date -Format 'yyyy-MM-dd'), $machine, $gpuName, $t.Slug, (Get-C3Meta $t.Port 'C3_ENGINE'), [int]($nctx / 1024), $ppCols, $res[0].tg_tps, $vramCell, $pwrCell, $notes))
}

# ----------------------------------------------------------------------------- router

function Invoke-C3Router([string[]]$A) {
    $port = '8060'; $max = '1'; $dry = $A -contains '--dry-run'; $helpers = $A -contains '--with-helpers'
    for ($i = 0; $i -lt $A.Count; $i++) { switch ($A[$i]) { '--port' { $port = $A[++$i] } '--max' { $max = $A[++$i] } } }
    Confirm-C3Detected
    $exe = Get-C3NativeExe
    if (-not $exe -and -not $dry) { Stop-C3 'the router runs the native build: .\c3060.ps1 install' }
    $ini = Join-Path (Get-C3RunDir) 'router-native.ini'
    $lines = @(('; generated by c3060 router ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')), 'version = 1')
    $n = 0
    foreach ($slug in (Get-C3Slugs)) {
        if (-not (Test-C3Downloaded $slug)) { continue }
        $kv = Read-C3EnvFile (Get-C3SlugPath $slug)
        if (-not $helpers -and ([string]$kv['C3_PICK']) -match '(^|,)(fim|embed)(,|$)') { continue }
        $s = Get-C3Merged $slug
        $info = Get-C3SlugInfo $slug
        $lines += ''; $lines += ('[{0}]' -f (Get-C3Value $s 'C3_ALIAS' $slug)); $lines += "model = $($info.Model)"
        if ($info.Mmproj) { $lines += "mmproj = $($info.Mmproj)" }
        foreach ($k in $s.Values.Keys) {
            if ($k -cmatch '^LLAMA_ARG_' -and $k -notin @('LLAMA_ARG_HOST', 'LLAMA_ARG_PORT', 'LLAMA_ARG_ALIAS', 'LLAMA_ARG_MODEL', 'LLAMA_ARG_MMPROJ')) { $lines += "$k = $($s.Values[$k])" }
        }
        $n++
    }
    if ($n -eq 0) { Stop-C3 'no chat model is downloaded yet: .\c3060.ps1 download <slug>' }
    [System.IO.File]::WriteAllText($ini, (($lines -join "`r`n") + "`r`n"), $script:Utf8NoBom)
    $base = Get-C3Merged
    $bind = Get-C3Value $base 'C3_BIND' '127.0.0.1'
    $extra = @('--models-preset', $ini, '--models-max', $max)
    $sleep = Get-C3Value $base 'C3_SLEEP_IDLE_SECONDS' '-1'
    if ($sleep -match '^\d+$') { $extra += @('--sleep-idle-seconds', $sleep) }
    if ($dry) { Write-C3Step "Router preset with $n model(s): $(Get-C3Tilde $ini)"; Get-Content -LiteralPath $ini | ForEach-Object { Write-Host "  $_" }; return }
    if (Test-C3Alive $port) { Stop-C3 "port $port is busy: .\c3060.ps1 stop --port $port" }
    $s = New-C3Store
    $key = Get-C3Value $base 'LLAMA_API_KEY'
    if ($key) { Set-C3Value $s 'LLAMA_API_KEY' $key }
    Set-C3Value $s 'LLAMA_ARG_HOST' $bind; Set-C3Value $s 'LLAMA_ARG_PORT' $port
    Write-C3Step "Starting the model router on ${bind}:$port ($n models, at most $max loaded at a time)"
    $procId = Start-C3Native $port $s $extra
    Write-C3Meta $port @('C3_SLUG=router', 'C3_ENGINE=native', "C3_PID=$procId", "C3_PORT=$port", "C3_BIND=$bind", ('C3_STARTED=' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')))
    if ((Wait-C3Ready $port $bind 120) -ne 0) { Show-C3FailureHints $port; Stop-C3 'router failed to start' }
    Write-C3Ok ('router is up: http://{0}:{1}/v1 (a model loads on its first request)' -f (Get-C3ProbeHost $bind), $port)
}

# ----------------------------------------------------------------------------- settings / config / calc

$script:SettingKeys = @('C3_MODEL_DIR', 'C3_ENGINE', 'C3_IMAGE', 'C3_BIND', 'C3_PORT', 'C3_HW_PROFILE', 'C3_DEFAULT_SLUG', 'C3_SLEEP_IDLE_SECONDS', 'C3_EXTRA_ARGS', 'C3_LLAMA_SERVER', 'C3_START_TIMEOUT', 'C3_RESTART')

function Invoke-C3Settings([string[]]$A) {
    $f = Join-Path (Get-C3ConfigDir) 'settings.env'
    $action = if ($A.Count) { $A[0] } else { 'show' }
    $rest = @(); if ($A.Count -gt 1) { $rest = $A[1..($A.Count - 1)] }
    $valid = @(Get-Content -LiteralPath (Join-Path $script:Root 'tools\llama_arg_env.txt') | Where-Object { $_ -and -not $_.StartsWith('#') })
    switch ($action) {
        'show' {
            if (Test-Path -LiteralPath $f) { Write-C3Step (Get-C3Tilde $f); Get-Content -LiteralPath $f | Where-Object { $_ -match '^\s*[A-Za-z_]' } | ForEach-Object { Write-Host ('  ' + ($_ -replace '^(LLAMA_API_KEY|[A-Z_]*TOKEN[A-Z_]*)=.+', '$1=(hidden)')) } }
            else { Write-Host 'no settings yet. Example: .\c3060.ps1 settings set C3_MODEL_DIR=D:\models' }
        }
        'set' {
            foreach ($kv in $rest) {
                $j = $kv.IndexOf('='); if ($j -lt 1) { Stop-C3 "expected KEY=VALUE, got '$kv'" }
                $k = $kv.Substring(0, $j); $v = $kv.Substring($j + 1)
                if ($v.Contains("'")) { Stop-C3 "${k}: values cannot contain a single quote" }
                if ($k -in @('LLAMA_ARG_MODEL', 'LLAMA_ARG_MMPROJ', 'LLAMA_ARG_HOST', 'LLAMA_ARG_PORT', 'LLAMA_ARG_ALIAS')) { Stop-C3 "$k is set by c3060 itself" }
                if ($k -like 'LLAMA_ARG_*' -and $valid -cnotcontains $k) { Stop-C3 "$k is not a llama-server setting in llama.cpp $script:LlamaBuild" }
                if ($k -like 'C3_*' -and $script:SettingKeys -notcontains $k) { Stop-C3 ("unknown setting $k (known: " + ($script:SettingKeys -join ' ') + ')') }
                if ($k -notlike 'LLAMA_ARG_*' -and $k -notlike 'C3_*' -and $k -ne 'LLAMA_API_KEY') { Stop-C3 'settings take LLAMA_ARG_*, LLAMA_API_KEY or C3_* keys' }
                $dir = Split-Path -Parent $f; if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
                $lines = @(); if (Test-Path -LiteralPath $f) { $lines = @(Get-Content -LiteralPath $f | Where-Object { $_.Trim() -notlike "$k=*" }) } else { $lines = @('# config-3060 user settings (c3060 settings set KEY=VALUE). Applied after the slug.') }
                $lines += "$k=$v"
                [System.IO.File]::WriteAllText($f, (($lines -join "`r`n") + "`r`n"), $script:Utf8NoBom)
                if ($k -eq 'LLAMA_API_KEY') { Write-C3Ok "$k=(hidden)" } else { Write-C3Ok "$k=$v" }
            }
        }
        'unset' {
            if (Test-Path -LiteralPath $f) {
                foreach ($k in $rest) { $lines = @(Get-Content -LiteralPath $f | Where-Object { $_.Trim() -notlike "$k=*" }); [System.IO.File]::WriteAllText($f, (($lines -join "`r`n") + "`r`n"), $script:Utf8NoBom); Write-C3Ok "removed $k" }
            }
        }
        'path' { Write-Host $f }
        'edit' {
            $dir = Split-Path -Parent $f; if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
            if (-not (Test-Path -LiteralPath $f)) { [System.IO.File]::WriteAllText($f, "# config-3060 user settings (KEY=VALUE). Applied after the slug.`r`n", $script:Utf8NoBom) }
            & notepad.exe $f
        }
        default { Write-Host 'usage: .\c3060.ps1 settings [show | set KEY=VALUE... | unset KEY... | path | edit]' }
    }
}

function Invoke-C3Config([string[]]$A) {
    $slug = @($A | Where-Object { $_ -notlike '-*' })[0]
    if ($slug) { Assert-C3Slug $slug }
    $s = Get-C3Merged $slug
    Write-C3Step ("Merged configuration{0} (profile {1})" -f $(if ($slug) { " for $slug" } else { '' }), (Get-C3ProfileId))
    if ($A -contains '--all') { Show-C3Store $s '.' } else { Show-C3Store $s }
    Write-C3Note 'later layers win: base < hardware profile < hardware.env < slug < settings.env < environment'
}

function Invoke-C3Calc([string[]]$A) {
    $py = Get-C3Python
    if (-not $py) { Stop-C3 'calc needs Python 3 (winget install Python.Python.3.12). The estimates are also in docs/MODELS.md.' }
    $argv = @($A)
    if ($argv.Count -eq 0) { $argv = @('--all') }
    elseif ($argv[0] -notlike '-*' -and $argv[0] -match '^[a-z0-9][a-z0-9._-]*/[a-z0-9][a-z0-9._-]*$') { $argv = @('--slug') + $argv }
    $pyArgs = @(); if ($py.Count -gt 1) { $pyArgs += $py[1..($py.Count - 1)] }
    & $py[0] @pyArgs (Join-Path $script:Root 'tools\vram_calc.py') --hw (Get-C3ProfileId) @argv
}

# ----------------------------------------------------------------------------- tune (Windows)

function Invoke-C3Tune([string[]]$A) {
    $apply = $A -contains '--apply'
    if ($A -contains '-y') { $script:Yes = $true }
    $d = Get-C3Hardware
    Write-C3Step "Power and performance ($($d.Product))"
    $n = 0
    function Show-Item([string]$t, [string]$now, [string]$fix) { Write-Host "  $t" -ForegroundColor White; Write-Host "    now:  $now"; if ($fix) { Write-Host "    fix:  $fix" } }
    if ($d.OnAc -eq '0') { Show-Item 'Charger' 'on battery: the GPU runs at a fraction of its power' 'plug in the charger'; $n++ }
    if ($d.LenovoMode -and $d.LenovoMode -ne 'Performance') { Show-Item 'Lenovo power mode (Fn+Q)' $d.LenovoMode 'press Fn+Q until the power button LED is red (Performance); Balanced (white) is fine for small models'; $n++ }
    if ($d.Gpu -match 'Laptop' -and $d.Display -eq 'Enabled') { Show-Item 'GPU working mode' 'the RTX GPU drives the display (dGPU mode)' 'Lenovo Vantage / Legion Space > GPU Working Mode > Hybrid, then restart'; $n++ }
    if ($d.VramUsed -gt 400) { Show-Item 'VRAM used by other programs' "$($d.VramUsed) MiB" 'close browsers/games/overlays, or turn off hardware acceleration in the browser'; $n++ }
    Show-Item 'NVIDIA Sysmem Fallback' 'cannot be read from here' 'NVIDIA Control Panel > Manage 3D settings > Program settings > llama-server.exe > CUDA - Sysmem Fallback Policy = Prefer No Sysmem Fallback'
    $md = Get-C3ModelDir
    $excluded = $false
    try { $excluded = @((Get-MpPreference -ErrorAction Stop).ExclusionPath) -contains $md } catch { }
    if (-not $excluded) {
        Show-Item 'Defender scan of model files (optional)' 'model folder is scanned on first load (slow start for big files)' "Add-MpPreference -ExclusionPath '$md'   (admin PowerShell; skip it if you prefer the scan)"
    }
    if ($n -eq 0) { Write-C3Ok 'plugged in, GPU free, nothing else to fix automatically' }
    if ($apply) {
        $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        if (-not $excluded) {
            if (-not $isAdmin) { Write-C3Warn 'the Defender exclusion needs an admin PowerShell; nothing else here can be changed by a script' }
            elseif (Confirm-C3 "Exclude $md from Defender real-time scanning?") { Add-MpPreference -ExclusionPath $md; Write-C3Ok 'excluded (undo: Remove-MpPreference -ExclusionPath ...)' }
        }
    } else {
        Write-C3Note 'the rest are Lenovo/NVIDIA switches only you can flip; --apply offers the Defender exclusion (admin)'
    }
}

# ----------------------------------------------------------------------------- report / webui / setup

function Invoke-C3Report {
    $out = Join-Path (Get-C3RunDir) ('report-{0}.md' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('# config-3060 report'); [void]$sb.AppendLine('')
    [void]$sb.AppendLine("- config-3060 $script:C3Version, catalog for llama.cpp $script:LlamaBuild")
    [void]$sb.AppendLine('- ' + (Get-CimInstance Win32_OperatingSystem).Caption + ' ' + [Environment]::OSVersion.Version)
    [void]$sb.AppendLine("- PowerShell $($PSVersionTable.PSVersion)")
    [void]$sb.AppendLine(''); [void]$sb.AppendLine('## hardware.env'); [void]$sb.AppendLine('```')
    $hw = Join-Path (Get-C3ConfigDir) 'hardware.env'
    if (Test-Path -LiteralPath $hw) { Get-Content -LiteralPath $hw | Where-Object { $_ -notmatch '^#' } | ForEach-Object { [void]$sb.AppendLine($_) } }
    [void]$sb.AppendLine('```'); [void]$sb.AppendLine('## settings.env'); [void]$sb.AppendLine('```')
    $st = Join-Path (Get-C3ConfigDir) 'settings.env'
    if (Test-Path -LiteralPath $st) { Get-Content -LiteralPath $st | Where-Object { $_ -notmatch '^#' } | ForEach-Object { [void]$sb.AppendLine(($_ -replace '^(LLAMA_API_KEY|[A-Z_]*TOKEN[A-Z_]*)=.*', '$1=(hidden)')) } }
    [void]$sb.AppendLine('```'); [void]$sb.AppendLine('## Engine'); [void]$sb.AppendLine('```')
    $exe = Get-C3NativeExe
    if ($exe) { [void]$sb.AppendLine($exe); & $exe --version 2>&1 | Select-Object -First 8 | ForEach-Object { [void]$sb.AppendLine("$_") } } else { [void]$sb.AppendLine('native: not installed') }
    [void]$sb.AppendLine('```')
    foreach ($p in (Get-C3Instances)) {
        [void]$sb.AppendLine("## port $p : $(Get-C3Meta $p 'C3_SLUG')"); [void]$sb.AppendLine('```')
        $ef = Join-Path (Get-C3RunDir) "p$p.env"
        if (Test-Path -LiteralPath $ef) { Get-Content -LiteralPath $ef | Where-Object { $_ -notmatch '^#' } | ForEach-Object { [void]$sb.AppendLine(($_ -replace '^LLAMA_API_KEY=.*', 'LLAMA_API_KEY=(hidden)')) } }
        [void]$sb.AppendLine('--- last 60 log lines')
        Get-C3Logs $p | Select-Object -Last 60 | ForEach-Object { [void]$sb.AppendLine("$_") }
        [void]$sb.AppendLine('```')
    }
    $smi = Invoke-C3NvidiaSmi @()
    if ($smi) { [void]$sb.AppendLine('## nvidia-smi'); [void]$sb.AppendLine('```'); $smi | ForEach-Object { [void]$sb.AppendLine("$_") }; [void]$sb.AppendLine('```') }
    $text = $sb.ToString()
    if ($env:USERPROFILE) { $text = $text.Replace($env:USERPROFILE, '%USERPROFILE%') }
    [System.IO.File]::WriteAllText($out, $text, $script:Utf8NoBom)
    Write-C3Ok ('wrote ' + $out)
    Write-C3Note 'read it before posting it anywhere; attach it to a GitHub issue to get help'
}

function Invoke-C3WebUI([string[]]$A) {
    $action = if ($A.Count) { $A[0] } else { 'up' }
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { Stop-C3 'Open WebUI runs in Docker Desktop here (or: pip install open-webui; docs/INTEGRATIONS.md)' }
    $s = Get-C3Merged
    $vars = @{ LLAMA_API_KEY = (Get-C3Value $s 'LLAMA_API_KEY' 'none'); C3_PORT = (Get-C3Value $s 'C3_PORT' '8060') }
    $file = Join-Path $script:Root 'compose\openwebui.yml'
    switch ($action) {
        'up' { Write-C3Step 'Starting Open WebUI (Docker Desktop; the first start downloads a ~4 GB image)'; Invoke-C3Compose @('-p', 'config3060-webui', '-f', $file, '--profile', 'desktop', 'up', '-d') $vars; Write-C3Ok 'Open WebUI: http://127.0.0.1:3000' }
        'down' { Invoke-C3Compose @('-p', 'config3060-webui', '-f', $file, '--profile', 'desktop', 'down') $vars; Write-C3Ok 'stopped' }
        'logs' { & docker logs -f --tail 100 config3060-openwebui }
        default { Write-Host 'usage: .\c3060.ps1 webui [up|down|logs]' }
    }
}

function Invoke-C3Setup {
    Write-C3Step 'config-3060 setup'
    if (Invoke-C3NvidiaSmi @('--query-gpu=driver_version', '--format=csv,noheader')) { Write-C3Ok 'NVIDIA driver found' } else { Write-C3Warn 'nvidia-smi not found: install the NVIDIA driver first (docs/WINDOWS.md)' }
    Invoke-C3Detect @()
    Write-Host ''
    Write-C3Step 'Engine'
    if (Get-C3NativeExe) { Write-C3Ok ('llama-server: ' + (Get-C3NativeExe)) }
    elseif (Confirm-C3 "Install llama.cpp $script:LlamaBuild (CUDA, about 770 MB) now?") { Invoke-C3Install @() }
    else { Write-C3Note 'later: .\c3060.ps1 install' }
    Write-Host ''
    $def = Get-C3Value (Get-C3Merged) 'C3_DEFAULT_SLUG'
    Write-C3Step 'Model'
    if ($def -and -not (Test-C3Downloaded $def)) {
        $info = Get-C3SlugInfo $def
        Write-Host "  The default model for this machine is $def ($($info.Env['C3_TITLE']))."
        if (Confirm-C3 ("Download it now ({0})?" -f (Format-C3Bytes $info.Bytes))) { Save-C3Slug $def }
    } elseif ($def) { Write-C3Ok "$def is downloaded" }
    Write-Host ''
    Write-C3Step 'Next'
    Write-Host '  .\c3060.ps1 launch      start the default model'
    Write-Host '  .\c3060.ps1 list        everything that fits this machine'
    Write-Host '  .\c3060.ps1 tune        laptop settings that matter'
}

# ----------------------------------------------------------------------------- dispatcher

function Show-C3Help {
    @"
config-3060 $script:C3Version - local LLMs on RTX 3060 GPUs (Legion 5 first) - llama.cpp $script:LlamaBuild

Get going
  setup                     check the driver, detect the machine, install llama.cpp, fetch a model
  launch [slug]             start a model (default: the best fit for this machine)
  verify                    does it answer? chat, tool calls (+ vision / FIM / embeddings)
  stop [--port N|--all]     stop it

Models
  list [--all] [--pick P]   the catalog, filtered to what fits this GPU and RAM
  show <slug>               what a slug is, its settings, an estimate (needs Python)
  download <slug>...        fetch from Hugging Face (resumable, sha256-checked)
  models | rm <slug>        what is on disk | delete one

Running
  status | logs [-f]        servers, readiness, GPU memory / temperature / power
  bench                     measure prefill and generation speed (a row for BENCHMARKS.md)
  router                    one endpoint for every downloaded model, swapped on demand
  webui [up|down]           Open WebUI on http://127.0.0.1:3000 (Docker Desktop)

This machine
  detect                    GPU, Legion generation, RAM, power mode -> hardware profile
  tune [--apply]            Lenovo power mode, Hybrid mode, NVIDIA and Defender checks
  calc [slug|--all]         VRAM/RAM and speed estimate before downloading (needs Python)
  install [--cuda 12|13]    the official llama.cpp CUDA build for Windows
  settings | config [slug]  saved overrides | the merged view with sources
  report                    a diagnostics file for bug reports

Docs: README.md, docs/WINDOWS.md, docs/LEGION5.md
"@ | Write-Host
}

$script:Usage = @{
    'setup'    = 'usage: c3060 setup   (driver check, detect, then offers llama.cpp and the default model; asks before each download)'
    'detect'   = 'usage: c3060 detect [--print]   (--print: show, do not write hardware.env)'
    'list'     = 'usage: c3060 list [--all] [--pick NAME]   picks: default daily quality vision fast bigbrain battery coding fim embed reasoning longctx'
    'show'     = 'usage: c3060 show <slug>   (the slug''s notes, files, settings and an estimate)'
    'download' = 'usage: c3060 download <slug>... | --default'
    'models'   = 'usage: c3060 models   (the GGUF files on disk)'
    'rm'       = 'usage: c3060 rm <slug>   (deletes the slug''s files after asking)'
    'install'  = 'usage: c3060 install [--cuda 12|13] [--force]'
    'stop'     = 'usage: c3060 stop [--port N | --all | <slug>]'
    'status'   = 'usage: c3060 status'
    'logs'     = 'usage: c3060 logs [--port N] [-f]'
    'router'   = 'usage: c3060 router [--port 8060] [--max 1] [--with-helpers] [--dry-run]'
    'verify'   = 'usage: c3060 verify [--port N] [--long]'
    'bench'    = 'usage: c3060 bench [--port N] [--pp 512,4096] [--tg 256] [--runs 3] [--notes TEXT]'
    'calc'     = 'usage: c3060 calc [slug | --all] [--ctx N] [--ctk TYPE] [--ctv TYPE] [--ub N]   (needs Python)'
    'settings' = 'usage: c3060 settings [show | set KEY=VALUE... | unset KEY... | path | edit]'
    'config'   = 'usage: c3060 config [slug] [--all]'
    'tune'     = 'usage: c3060 tune [--apply] [-y]'
    'report'   = 'usage: c3060 report   (writes .run\report-*.md; secrets removed)'
    'webui'    = 'usage: c3060 webui [up|down|logs]'
}

function Invoke-C3 {
    param([string]$Command = 'help', [string[]]$Arguments = @())
    if ($null -eq $Arguments) { $Arguments = @() }
    $alias = @{ 'ls' = 'list'; 'info' = 'show'; 'pull' = 'download'; 'remove' = 'rm'; 'ps' = 'status'; 'log' = 'logs'; 'test' = 'verify' }
    $name = if ($alias.ContainsKey($Command)) { $alias[$Command] } else { $Command }
    if ($Arguments.Count -gt 0 -and ($Arguments[0] -eq '-h' -or $Arguments[0] -eq '--help') -and $script:Usage.ContainsKey($name)) {
        Write-Host $script:Usage[$name]
        return
    }
    if ($Arguments -contains '-y' -or $Arguments -contains '--yes') { $script:Yes = $true }
    switch ($Command) {
        'setup'    { Invoke-C3Setup }
        'detect'   { Invoke-C3Detect $Arguments }
        { $_ -in @('list', 'ls') } { Invoke-C3List $Arguments }
        { $_ -in @('show', 'info') } { Invoke-C3Show $Arguments }
        { $_ -in @('download', 'pull') } { Invoke-C3Download $Arguments }
        'models'   { Invoke-C3Models }
        { $_ -in @('rm', 'remove') } { Invoke-C3Remove $Arguments }
        'install'  { Invoke-C3Install $Arguments }
        { $_ -in @('launch', 'start', 'run') } { Invoke-C3Launch $Arguments }
        'stop'     { Invoke-C3Stop $Arguments }
        { $_ -in @('status', 'ps') } { Invoke-C3Status }
        { $_ -in @('logs', 'log') } { Invoke-C3LogsCmd $Arguments }
        'router'   { Invoke-C3Router $Arguments }
        { $_ -in @('verify', 'test') } { Invoke-C3Verify $Arguments }
        'bench'    { Invoke-C3Bench $Arguments }
        'calc'     { Invoke-C3Calc $Arguments }
        'settings' { Invoke-C3Settings $Arguments }
        'config'   { Invoke-C3Config $Arguments }
        'tune'     { Invoke-C3Tune $Arguments }
        'report'   { Invoke-C3Report }
        'webui'    { Invoke-C3WebUI $Arguments }
        { $_ -in @('version', '--version', '-V') } { Write-Host "config-3060 $script:C3Version (llama.cpp $script:LlamaBuild / $script:LlamaVersion)" }
        { $_ -in @('help', '-h', '--help') } { Show-C3Help }
        default { Write-C3Err "unknown command '$Command'"; Show-C3Help; exit 2 }
    }
}

Export-ModuleMember -Function Invoke-C3, Write-C3Err, Read-C3EnvFile, Get-C3Merged, Get-C3LegionGen, Write-C3EnvFile, Get-C3Value, New-C3Store, Set-C3Value
