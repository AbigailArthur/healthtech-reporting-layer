<#
.SYNOPSIS
    Runs the reporting refresh and writes a log. Used by the nightly scheduled task.

.DESCRIPTION
    Runs sql/reporting/refresh_reporting.sql in the database container and saves
    everything it prints to logs/refresh_<date>_<time>.log (git-ignored). Exits
    with the refresh's exit code: 0 on success, non-zero if the refresh failed or
    its data-quality gate rolled it back.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_refresh.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\run_refresh.ps1 -Strict
#>
[CmdletBinding()]
param(
    [switch] $Strict
)

Set-StrictMode -Version Latest

$repoRoot = Split-Path -Parent $PSScriptRoot
$exitCode = 1
Push-Location $repoRoot
try {
    $logDir = Join-Path $repoRoot 'logs'
    New-Item -ItemType Directory -Force -Path $logDir | Out-Null
    $logPath = Join-Path $logDir ('refresh_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))

    $dockerArgs = @('compose', 'exec', '-T', 'db', 'psql', '-U', 'healthtech_admin', '-d', 'healthtech', '-X')
    if ($Strict) { $dockerArgs += @('-v', 'strict=1') }
    $dockerArgs += @('-f', 'sql/reporting/refresh_reporting.sql')

    $output = @(& docker @dockerArgs 2>&1 | ForEach-Object { "$_".TrimEnd() })
    $exitCode = $LASTEXITCODE

    $lines = @("Refresh started from $repoRoot") + $output + @("exit code: $exitCode")
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($logPath, ($lines -join "`n") + "`n", $utf8NoBom)
    Write-Output "Refresh finished with exit code $exitCode. Log: $logPath"
}
finally {
    Pop-Location
}
exit $exitCode
