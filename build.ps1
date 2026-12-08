param(
    [switch]$EngineOnly
)
$ErrorActionPreference = 'Stop'

# Configure D-drive Rust & Flutter toolchains (zero C-drive bloat)
if (-not $env:RUSTUP_HOME -and (Test-Path 'D:\rustup')) { $env:RUSTUP_HOME = 'D:\rustup' }
if (-not $env:CARGO_HOME  -and (Test-Path 'D:\cargo'))  { $env:CARGO_HOME  = 'D:\cargo' }
if (-not $env:PUB_CACHE   -and (Test-Path 'D:\pub-cache')) { $env:PUB_CACHE = 'D:\pub-cache' }

$cargoBin   = Join-Path $env:CARGO_HOME 'bin'
$lldTools   = Join-Path $env:CARGO_HOME 'rust-lld-tools'
$tbin       = Join-Path $env:RUSTUP_HOME 'toolchains\stable-x86_64-pc-windows-gnu\bin'
$llbin      = Join-Path $env:RUSTUP_HOME 'toolchains\stable-x86_64-pc-windows-gnu\lib\rustlib\x86_64-pc-windows-gnu\bin'
$flutterBin = if (Test-Path 'D:\flutter\bin') { 'D:\flutter\bin' } else { '' }

$env:PATH = (@($flutterBin, $cargoBin, $lldTools, $tbin, $llbin, $env:PATH) | Where-Object { $_ }) -join ';'

Write-Host '[1/4] Running cargo clippy & Rust unit tests (WebView2-free engine)...' -ForegroundColor Cyan
cargo clippy --all-targets -- -D warnings
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
cargo test
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host '[2/4] Building pure Rust headless engine sidecar (quorum_engine.exe, GUI subsystem = zero black box)...' -ForegroundColor Cyan
cargo build --release --bin quorum_engine
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

New-Item -ItemType Directory -Force -Path 'dist' | Out-Null
foreach ($procName in @('Quorum', 'quorum_engine', 'quorum_app')) {
    Get-Process -Name $procName -ErrorAction SilentlyContinue | ForEach-Object {
        try {
            if ($_.Path -and $_.Path.ToLowerInvariant().StartsWith((Join-Path (Get-Location).Path 'dist\').ToLowerInvariant())) {
                Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
                Start-Sleep -Milliseconds 300
            }
        } catch {}
    }
}

# Remove any legacy WebView2 artifacts
if (Test-Path 'dist\WebView2Loader.dll') { Remove-Item 'dist\WebView2Loader.dll' -Force }
if (Test-Path 'dist\web') { Remove-Item 'dist\web' -Recurse -Force }
Copy-Item 'target\release\quorum_engine.exe' 'dist\quorum_engine.exe' -Force

$eng = Get-Item 'dist\quorum_engine.exe'
$engBytes = [System.IO.File]::ReadAllBytes($eng.FullName)
$peOff = [BitConverter]::ToInt32($engBytes, 0x3C)
$subsys = [BitConverter]::ToUInt16($engBytes, $peOff + 24 + 68)
Write-Host ("  -> dist\quorum_engine.exe ({0} MB, PE Subsystem={1}, WebView2-Free)" -f ([math]::Round($eng.Length/1MB, 2)), $subsys) -ForegroundColor Green

Write-Host '[3/4] Running Flutter analyze & widget tests...' -ForegroundColor Cyan
Push-Location 'flutter_app'
try {
    flutter analyze
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    flutter test
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} finally {
    Pop-Location
}

if ($EngineOnly) {
    Write-Host 'EngineOnly mode finished.' -ForegroundColor Green
    exit 0
}

Write-Host '[4/4] Building pure native Flutter Windows desktop app (Zero WebView2, Zero Black Console)...' -ForegroundColor Cyan
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$hasVcTools = $false
if (Test-Path $vswhere) {
    $vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null
    if ($vsPath) { $hasVcTools = $true }
}

if (-not $hasVcTools) {
    Write-Host ''
    Write-Host 'Visual Studio C++ Build Tools (Desktop development with C++) is not installed yet on this PC.' -ForegroundColor Yellow
    Write-Host 'Flutter native Windows desktop compilation (`flutter build windows --release`) requires MSVC C++ + CMake + Windows SDK.' -ForegroundColor Yellow
    if (Test-Path 'D:\tmp-setup\vs_BuildTools.exe') {
        Write-Host 'Detected installer at D:\tmp-setup\vs_BuildTools.exe — run once in an Administrator PowerShell:' -ForegroundColor Cyan
        Write-Host '  D:\tmp-setup\vs_BuildTools.exe --installPath D:\VSBuildTools --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended --passive --wait' -ForegroundColor White
    }
    Write-Host 'Then re-run: powershell -ExecutionPolicy Bypass -File .\build.ps1' -ForegroundColor Cyan
    exit 2
}

Push-Location 'flutter_app'
try {
    flutter build windows --release
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} finally {
    Pop-Location
}

$winRel = 'flutter_app\build\windows\x64\runner\Release'
if (-not (Test-Path (Join-Path $winRel 'Quorum.exe'))) {
    throw "Expected native Flutter executable not found at $winRel\Quorum.exe"
}

Copy-Item (Join-Path $winRel '*') 'dist\' -Recurse -Force
Copy-Item 'target\release\quorum_engine.exe' 'dist\quorum_engine.exe' -Force

$app = Get-Item 'dist\Quorum.exe'
Write-Host ("Build succeeded: Pure Native Flutter Windows Desktop dist\Quorum.exe ({0} MB) + dist\quorum_engine.exe ({1} MB) [Zero WebView2, Zero Black Console]" -f ([math]::Round($app.Length/1MB, 2)), ([math]::Round($eng.Length/1MB, 2))) -ForegroundColor Green
