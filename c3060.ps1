# =============================================================================
# config-3060 for Windows - local LLMs on RTX 3060 GPUs (Lenovo Legion 5 first)
#
#   .\c3060.ps1 setup          first run: detect, install llama.cpp, get a model
#   .\c3060.ps1 launch         start the default model for this machine
#   .\c3060.ps1 help           every command
#
# If PowerShell refuses to run scripts, use c3060.cmd (same arguments) or:
#   powershell -ExecutionPolicy Bypass -File .\c3060.ps1 <command>
# Requires Windows PowerShell 5.1 (built into Windows 10/11) or PowerShell 7.
# =============================================================================
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'windows\lib\Config3060.psm1') -Force -DisableNameChecking
$cmd = 'help'
$rest = @()
if ($args.Count -gt 0) {
    $cmd = [string]$args[0]
    if ($args.Count -gt 1) { $rest = @($args[1..($args.Count - 1)] | ForEach-Object { [string]$_ }) }
}
try {
    Invoke-C3 -Command $cmd -Arguments $rest
} catch {
    Write-C3Err $_.Exception.Message
    exit 1
}
