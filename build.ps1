param(
    [switch]$SkipWeb
)
$ErrorActionPreference = 'Stop'

# Configure D-drive Rust & Flutter toolchains (zero C-drive bloat)
if (-not $env:RUSTUP_HOME -and (Test-Path 'D:\rustup')) { $env:RUSTUP_HOME = 'D:\rustup' }
if (-not $env:CARGO_HOME  -and (Test-Path 'D:\cargo'))  { $env:CARGO_HOME  = 'D:\cargo' }
if (-not $env:PUB_CACHE   -and (Test-Path 'D:\pub-cache')) { $env:PUB_CACHE = 'D:\pub-cache' }

$cargoBin = Join-Path $env:CARGO_HOME 'bin'
$lldTools = Join-Path $env:CARGO_HOME 'rust-lld-tools'
$tbin     = Join-Path $env:RUSTUP_HOME 'toolchains\stable-x86_64-pc-windows-gnu\bin'
$llbin    = Join-Path $env:RUSTUP_HOME 'toolchains\stable-x86_64-pc-windows-gnu\lib\rustlib\x86_64-pc-windows-gnu\bin'
$flutterBin = if (Test-Path 'D:\flutter\bin') { 'D:\flutter\bin' } else { '' }

$wv2 = Get-ChildItem (Join-Path $env:CARGO_HOME 'registry\src') -Recurse -Filter 'WebView2Loader.dll' -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match 'x64' } |
    Select-Object -First 1

$wv2Dir = if ($wv2) { $wv2.DirectoryName } else { '' }
$env:PATH = (@($flutterBin, $cargoBin, $lldTools, $wv2Dir, $tbin, $llbin, $env:PATH) | Where-Object { $_ }) -join ';'

Write-Host '[1/4] Checking & building Flutter frontend (flutter_app)...' -ForegroundColor Cyan
if ($flutterBin -and (Test-Path 'flutter_app\pubspec.yaml')) {
    Push-Location 'flutter_app'
    try {
        flutter analyze
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        flutter test
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        if (-not $SkipWeb -or -not (Test-Path 'build\web\flutter_bootstrap.js')) {
            flutter build web --release --no-web-resources-cdn --no-wasm-dry-run
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
    } finally {
        Pop-Location
    }
}

# Sync trimmed offline Flutter release assets into embedded_web/ so rust-embed compiles them INSIDE Quorum.exe
if (Test-Path 'flutter_app\build\web\flutter_bootstrap.js') {
    if (Test-Path 'embedded_web') { Remove-Item 'embedded_web' -Recurse -Force }
    Copy-Item 'flutter_app\build\web' 'embedded_web' -Recurse -Force
    Get-ChildItem 'embedded_web' -Recurse -Include '*.symbols','*.map','skwasm*','wimp*' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    if (Test-Path 'embedded_web\canvaskit\webparagraph') { Remove-Item 'embedded_web\canvaskit\webparagraph' -Recurse -Force }
    if (Test-Path 'embedded_web\assets\NOTICES') { Remove-Item 'embedded_web\assets\NOTICES' -Force -ErrorAction SilentlyContinue }
}

Write-Host '[2/4] Running cargo clippy --all-targets -- -D warnings...' -ForegroundColor Cyan
cargo clippy --all-targets -- -D warnings
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host '[3/4] Running cargo test...' -ForegroundColor Cyan
cargo test
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host '[4/4] Building single all-in-one release binary (Quorum.exe)...' -ForegroundColor Cyan
cargo build --release --bin quorum
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

New-Item -ItemType Directory -Force -Path 'dist' | Out-Null
foreach ($procName in @('Quorum', 'quorum_engine', 'AgentWeave')) {
    Get-Process -Name $procName -ErrorAction SilentlyContinue | ForEach-Object {
        try {
            if ($_.Path -and $_.Path.ToLowerInvariant().StartsWith((Join-Path (Get-Location).Path 'dist\').ToLowerInvariant())) {
                Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
                Start-Sleep -Milliseconds 300
            }
        } catch {}
    }
}

# Clean legacy split artifacts (quorum_engine.exe & loose dist\web\) so dist\ only contains the unified package
if (Test-Path 'dist\quorum_engine.exe') { Remove-Item 'dist\quorum_engine.exe' -Force }
if (Test-Path 'dist\web') { Remove-Item 'dist\web' -Recurse -Force }

Copy-Item 'target\release\quorum.exe' 'dist\Quorum.exe' -Force
if ($wv2) {
    Copy-Item $wv2.FullName 'dist\WebView2Loader.dll' -Force
}

$exe = Get-Item 'dist\Quorum.exe'
$dllNote = if (Test-Path 'dist\WebView2Loader.dll') { ' (+ WebView2Loader.dll 166 KB)' } else { '' }
Write-Host ("Build succeeded: unified single binary dist\Quorum.exe ({0} MB, Flutter UI + Rust engine embedded){1}" -f ([math]::Round($exe.Length/1MB,2)), $dllNote) -ForegroundColor Green
