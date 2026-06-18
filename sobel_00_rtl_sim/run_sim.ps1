param(
    [int]$Width = 128,
    [int]$Height = 72,
    [int]$ClkFreq = 12000000,
    [int]$BaudRate = 1000000,
    [string]$Python = "python",
    [string]$Iverilog = "iverilog",
    [string]$Vvp = "vvp",
    [switch]$BinaryEdge,
    [int]$EdgeThreshold = 80,
    [string]$OutputTag = "",
    [switch]$UseWsl
)

$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $ScriptDir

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
        & $Command -c "import encodings, argparse, pathlib, struct, zlib" *> $null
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

function Convert-To-WslPath {
    param([string]$Path)

    $fullPath = (Resolve-Path -LiteralPath $Path).Path
    $drive = $fullPath.Substring(0, 1).ToLowerInvariant()
    $rest = $fullPath.Substring(2).Replace("\", "/")
    return "/mnt/$drive$rest"
}

function Invoke-Checked {
    param(
        [string]$Step,
        [string]$Command,
        [string[]]$Arguments
    )

    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Step failed with exit code $LASTEXITCODE."
    }
}

function Convert-ToVerilogPath {
    param([string]$Path)

    return $Path.Replace("\", "/")
}

if (-not $UseWsl -and -not (Test-Tool $Iverilog)) {
    $localIverilog = "C:\iverilog\bin\iverilog.exe"
    $localVvp = "C:\iverilog\bin\vvp.exe"

    if ((Test-Tool $localIverilog) -and (Test-Tool $localVvp)) {
        $Iverilog = $localIverilog
        $Vvp = $localVvp
    }
}

if (-not $UseWsl -and -not (Test-Tool $Iverilog)) {
    if (Test-Tool "wsl") {
        Write-Host "Native '$Iverilog' was not found; running the simulation through WSL."
        $UseWsl = $true
    }
}

if ($UseWsl) {
    if (-not (Test-Tool "wsl")) {
        throw "WSL was requested but 'wsl.exe' was not found."
    }

    $wslDir = Convert-To-WslPath $ScriptDir
    $cmd = "cd '$wslDir' && make sim WIDTH=$Width HEIGHT=$Height CLK_FREQ=$ClkFreq BAUD_RATE=$BaudRate"
    wsl -- bash -lc $cmd
    exit $LASTEXITCODE
}

foreach ($tool in @($Python, $Iverilog, $Vvp)) {
    if ($tool -eq $Python) {
        $Python = Resolve-Python $Python
        continue
    }

    if (-not (Test-Tool $tool)) {
        throw "Required command '$tool' was not found. Install Icarus Verilog, use -UseWsl, or pass the command path."
    }
}

$BuildDir = "build"
$Top = "sobel_system_tb"
$OutputSuffix = if ([string]::IsNullOrWhiteSpace($OutputTag)) { "" } else { "_$OutputTag" }
$VvpOut = Join-Path $BuildDir "$Top$OutputSuffix.vvp"
$VcdOut = Join-Path $BuildDir "$Top$OutputSuffix.vcd"

if (($Width -eq 128) -and ($Height -eq 72)) {
    $InputHex = "data/input_rgb.hex"
} else {
    $InputHex = Join-Path $BuildDir "input_rgb.hex"
}

$PgmOut = Join-Path $BuildDir "sobel_out$OutputSuffix.pgm"
$InputPng = Join-Path $BuildDir "input_rgb.png"
$SobelPng = Join-Path $BuildDir "sobel_out$OutputSuffix.png"

New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null

Invoke-Checked "Generate input image" $Python @("tools/gen_input_rgb.py", "--width", "$Width", "--height", "$Height", "--output", $InputHex)

$rtl = @(
    "rtl/uart_rx.v",
    "rtl/image_frame_rx.v",
    "rtl/rgb_to_gray.v",
    "rtl/sobel_core.v",
    "rtl/video_stream_model.v",
    "rtl/sobel_system.v"
)

$defines = @(
    "-DIMG_WIDTH=$Width",
    "-DIMG_HEIGHT=$Height",
    "-DCLK_FREQ=$ClkFreq",
    "-DBAUD_RATE=$BaudRate",
    "-DENABLE_EDGE_THRESHOLD=$(if ($BinaryEdge) { 1 } else { 0 })",
    "-DEDGE_THRESHOLD=$EdgeThreshold",
    "-DINPUT_RGB_HEX=\`"$(Convert-ToVerilogPath $InputHex)\`"",
    "-DOUTPUT_PGM=\`"$(Convert-ToVerilogPath $PgmOut)\`"",
    "-DVCD_FILE=\`"$(Convert-ToVerilogPath $VcdOut)\`""
)

Invoke-Checked "Compile RTL testbench" $Iverilog (@("-g2005-sv") + $defines + @("-o", $VvpOut, "tb/sobel_system_tb.v") + $rtl)
Invoke-Checked "Run RTL simulation" $Vvp @($VvpOut)
Invoke-Checked "Convert simulation images" $Python @("tools/convert_images.py", "--width", "$Width", "--height", "$Height", "--input-rgb", $InputHex, "--sobel-pgm", $PgmOut, "--input-png", $InputPng, "--sobel-png", $SobelPng)

Write-Host "Simulation finished."
Write-Host "Output image: $SobelPng"
Write-Host "Waveform: $VcdOut"
