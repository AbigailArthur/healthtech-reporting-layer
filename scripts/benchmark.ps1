<#
.SYNOPSIS
    Times the four business questions: one cold run and several warm runs per query.

.DESCRIPTION
    For each sql/<Layer>/q*.sql file:
      1. Cold run: stop PostgreSQL, drop the operating system file cache,
         start PostgreSQL, run the query once.
      2. Warm runs: run the same query WarmRuns more times.
    Every run is appended to benchmarks/results.csv; a summary with the cold
    time and the warm median is printed at the end.

    The database must already be scaled (sql/clinical/scale_clinical.sql) to
    the factor given here; the script checks this and refuses to mislabel
    results.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\benchmark.ps1 -Layer baseline -Factor 4
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('baseline', 'reporting')]
    [string] $Layer,

    [Parameter(Mandatory = $true)]
    [ValidateRange(1, 100)]
    [int] $Factor,

    [ValidateRange(3, 25)]
    [int] $WarmRuns = 5
)

Set-StrictMode -Version Latest

function Invoke-Psql {
    param([string[]] $PsqlArgs)
    $output = & docker compose exec -T db psql -U healthtech_admin -d healthtech -X -v ON_ERROR_STOP=1 @PsqlArgs
    if ($LASTEXITCODE -ne 0) { throw "psql failed (exit code $LASTEXITCODE): $($PsqlArgs -join ' ')" }
    return $output
}

function Measure-Query {
    param([string] $ContainerPath)
    $lines = Invoke-Psql -PsqlArgs @('-c', '\timing on', '-c', '\o /dev/null', '-f', $ContainerPath)
    $totalMs = 0.0
    $found = $false
    foreach ($line in $lines) {
        if ($line -match '^Time: ([0-9.]+) ms') {
            $totalMs += [double]::Parse($Matches[1], [System.Globalization.CultureInfo]::InvariantCulture)
            $found = $true
        }
    }
    if (-not $found) { throw "No timing reported for $ContainerPath" }
    return $totalMs
}

function Reset-ToCold {
    & docker compose stop db | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'docker compose stop failed' }
    & docker run --rm --privileged alpine:3.20 sh -c 'sync; echo 3 > /proc/sys/vm/drop_caches'
    if ($LASTEXITCODE -ne 0) { throw 'Dropping the OS file cache failed' }
    & docker compose up -d --wait db | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'docker compose up failed' }
}

function Get-Median {
    param([double[]] $Values)
    $sorted = @($Values | Sort-Object)
    $middle = [int][Math]::Floor($sorted.Count / 2)
    if ($sorted.Count % 2 -eq 1) { return $sorted[$middle] }
    return ($sorted[$middle - 1] + $sorted[$middle]) / 2
}

$repoRoot = git rev-parse --show-toplevel
if ($LASTEXITCODE -ne 0) { throw 'Run this script from inside the Git repository.' }
Push-Location $repoRoot
try {
    $queryFiles = @(Get-ChildItem -Path "sql/$Layer" -Filter 'q*.sql' | Sort-Object Name)
    if ($queryFiles.Count -eq 0) { throw "No query files found in sql/$Layer" }

    $factorCheck = Invoke-Psql -PsqlArgs @('-At', '-c',
        'SELECT count(*) / count(*) FILTER (WHERE encounter_id < 10000000) FROM clinical.encounters')
    $actualFactor = [int]($factorCheck | Select-Object -Last 1)
    if ($actualFactor -ne $Factor) {
        throw "Database is at factor $actualFactor, not $Factor. Run scale_clinical.sql first."
    }

    $resultsDir = Join-Path $repoRoot 'benchmarks'
    New-Item -ItemType Directory -Force -Path $resultsDir | Out-Null
    $resultsPath = Join-Path $resultsDir 'results.csv'
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    if (-not (Test-Path $resultsPath)) {
        [System.IO.File]::WriteAllText($resultsPath, "run_at,layer,factor,query,run_type,run_number,elapsed_ms`n", $utf8NoBom)
    }

    $runAt = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    $summary = @()

    foreach ($file in $queryFiles) {
        $containerPath = "sql/$Layer/$($file.Name)"
        Write-Output "$($file.Name): cold run..."
        Reset-ToCold
        $coldMs = Measure-Query -ContainerPath $containerPath
        $rows = "$runAt,$Layer,$Factor,$($file.BaseName),cold,1," + $coldMs.ToString('0.000', [System.Globalization.CultureInfo]::InvariantCulture) + "`n"

        $warmTimes = @()
        for ($run = 1; $run -le $WarmRuns; $run++) {
            $warmMs = Measure-Query -ContainerPath $containerPath
            $warmTimes += $warmMs
            $rows += "$runAt,$Layer,$Factor,$($file.BaseName),warm,$run," + $warmMs.ToString('0.000', [System.Globalization.CultureInfo]::InvariantCulture) + "`n"
        }
        [System.IO.File]::AppendAllText($resultsPath, $rows, $utf8NoBom)

        $summary += [pscustomobject]@{
            Query          = $file.BaseName
            ColdMs         = [Math]::Round($coldMs, 1)
            WarmMedianMs   = [Math]::Round((Get-Median -Values $warmTimes), 1)
            WarmMinMs      = [Math]::Round(($warmTimes | Measure-Object -Minimum).Minimum, 1)
            WarmMaxMs      = [Math]::Round(($warmTimes | Measure-Object -Maximum).Maximum, 1)
        }
    }

    Write-Output ''
    Write-Output "Layer: $Layer   Factor: $Factor   Warm runs: $WarmRuns   Started: $runAt"
    $summary | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
    Write-Output "Appended to benchmarks/results.csv"
}
finally {
    Pop-Location
}
