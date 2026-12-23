param(
  [switch]$DebugBuild,
  [switch]$CopyToBuild
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $env:RUSTUP_HOME -or -not (Test-Path $env:RUSTUP_HOME)) {
  $env:RUSTUP_HOME = 'G:\android-setup\rust\rustup'
}
if (-not $env:CARGO_HOME -or -not (Test-Path $env:CARGO_HOME)) {
  $env:CARGO_HOME = 'G:\android-setup\rust\cargo'
}
$cargo = Join-Path $env:CARGO_HOME 'bin\cargo.exe'
if (-not (Test-Path $cargo)) { $cargo = 'cargo' }
$argsList = @('build', '--manifest-path', (Join-Path $root 'backend\Cargo.toml'))
if (-not $DebugBuild) { $argsList += '--release' }
& $cargo @argsList
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
$profile = if ($DebugBuild) { 'debug' } else { 'release' }
$ext = if ($IsWindows -or $env:OS -eq 'Windows_NT') { '.exe' } else { '' }
$built = Join-Path $root "backend\target\$profile\antigravity_backend$ext"
Write-Host "Built $built"
if ($CopyToBuild) {
  $targets = @(
    (Join-Path $root 'build\windows\x64\runner\Release'),
    (Join-Path $root 'build\windows\x64\runner\Debug')
  )
  foreach ($target in $targets) {
    if (Test-Path $target) {
      Copy-Item -Force $built (Join-Path $target "antigravity_backend$ext")
      Write-Host "Copied to $target"
    }
  }
}
