param(
    [int[]]$Thresholds = @(40, 80, 120),
    [string]$Python = "python",
    [string]$Iverilog = "iverilog",
    [string]$Vvp = "vvp"
)

$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $ScriptDir

$BuildDir = "build"
$Summary = Join-Path $BuildDir "threshold_compare_summary.txt"
New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null

function Test-Tool {
    param([string]$Name)

    if (Test-Path -LiteralPath $Name -PathType Leaf) {
        return $true
    }

    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Test-Python {
    param([string]$Command)

    if (-not (Test-Tool $Command)) {
        return $false
    }

    try {
        & $Command -c "import encodings, argparse, pathlib" *> $null
        return ($LASTEXITCODE -eq 0)
    } catch {
        return $false
    }
}

function Resolve-Python {
    param([string]$Preferred)

    $candidates = @(
        $Preferred,
        (Join-Path $env:LOCALAPPDATA "Programs\Python\Python312\python.exe"),
        (Join-Path $env:LOCALAPPDATA "Programs\Python\Python313\python.exe"),
        "py",
        "python"
    )

    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Python $candidate)) {
            return $candidate
        }
    }

    throw "No usable Python was found. Install Python from python.org, or pass -Python with a full python.exe path."
}

$Python = Resolve-Python $Python

"Sobel threshold comparison" | Set-Content -Encoding UTF8 $Summary
"Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" | Add-Content -Encoding UTF8 $Summary
"" | Add-Content -Encoding UTF8 $Summary

function Invoke-Sim {
    param(
        [string]$Label,
        [string]$OutputTag,
        [switch]$BinaryEdge,
        [int]$EdgeThreshold = 80
    )

    Write-Host $Label
    if ($BinaryEdge) {
        & ".\run_sim.ps1" -Python $Python -Iverilog $Iverilog -Vvp $Vvp -BinaryEdge -EdgeThreshold $EdgeThreshold -OutputTag $OutputTag
    } else {
        & ".\run_sim.ps1" -Python $Python -Iverilog $Iverilog -Vvp $Vvp -OutputTag $OutputTag
    }

    if ($LASTEXITCODE -ne 0) {
        throw "$Label failed with exit code $LASTEXITCODE."
    }
}

Invoke-Sim -Label "Running original grayscale Sobel baseline" -OutputTag "gray"

$stats = & $Python "tools/pgm_stats.py" "build/sobel_out_gray.pgm" "--label" "gray"
$stats | Add-Content -Encoding UTF8 $Summary
Write-Host $stats

foreach ($threshold in $Thresholds) {
    $tag = "thr$threshold"
    Invoke-Sim -Label "Running binary Sobel threshold $threshold" -OutputTag $tag -BinaryEdge -EdgeThreshold $threshold

    $stats = & $Python "tools/pgm_stats.py" "build/sobel_out_$tag.pgm" "--label" $tag
    $stats | Add-Content -Encoding UTF8 $Summary
    Write-Host $stats
}

Write-Host "Threshold comparison finished."
Write-Host "Summary: $Summary"
