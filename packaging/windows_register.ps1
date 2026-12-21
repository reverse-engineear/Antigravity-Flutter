# Registers (or removes) per-user Windows file/URL associations and taskbar
# identity for the current build of Antigravity.
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File packaging\windows_register.ps1 `
#     -Exe "C:\path\to\antigravity_flutter.exe"
#   powershell -ExecutionPolicy Bypass -File packaging\windows_register.ps1 -Unregister
#
# HKCU only: no administrator rights or system-wide changes are needed.
param(
  [string]$Exe = "",
  [string]$ProgId = "Antigravity.Document",
  [string]$AppId = "com.example.antigravity_flutter",
  [switch]$Unregister
)

$ErrorActionPreference = "Stop"
$classes = "HKCU:\Software\Classes"

if ($Unregister) {
  foreach ($path in @(
      "$classes\$ProgId",
      "$classes\Applications\antigravity_flutter.exe",
      "$classes\antigravity",
      "$classes\http\shell\open\command",
      "$classes\https\shell\open\command",
      "HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\antigravity_flutter.exe"
    )) {
    if (Test-Path $path) {
      # Only remove URL handlers that point at this app.
      if ($path -like "*\http\*" -or $path -like "*\https\*") {
        $target = (Get-ItemProperty $path -ErrorAction SilentlyContinue)."(default)"
        if ($target -notlike "*antigravity_flutter.exe*") { continue }
      }
      Remove-Item $path -Recurse -Force -ErrorAction SilentlyContinue
    }
  }
  Write-Host "Removed per-user Antigravity associations."
  exit 0
}

if ([string]::IsNullOrWhiteSpace($Exe)) {
  $Exe = Join-Path $PSScriptRoot "..\build\windows\x64\runner\Release\antigravity_flutter.exe"
}
$Exe = (Resolve-Path $Exe).Path
$command = '"' + $Exe + '" "%1"'

New-Item -Path "$classes\$ProgId" -Force | Out-Null
Set-ItemProperty -Path "$classes\$ProgId" -Name "(default)" -Value "Antigravity document"
Set-ItemProperty -Path "$classes\$ProgId" -Name "FriendlyTypeName" -Value "Antigravity document"
New-Item -Path "$classes\$ProgId\DefaultIcon" -Force | Out-Null
Set-ItemProperty -Path "$classes\$ProgId\DefaultIcon" -Name "(default)" -Value "$Exe,0"
New-Item -Path "$classes\$ProgId\shell\open\command" -Force | Out-Null
Set-ItemProperty -Path "$classes\$ProgId\shell\open\command" -Name "(default)" -Value $command

foreach ($ext in @(".md", ".markdown", ".dart", ".json", ".txt")) {
  New-Item -Path "$classes\$ext\OpenWithProgids" -Force | Out-Null
  Set-ItemProperty -Path "$classes\$ext\OpenWithProgids" -Name $ProgId -Value ""
}

# Directory "Open with" entry.
New-Item -Path "$classes\Directory\shell\Antigravity" -Force | Out-Null
Set-ItemProperty -Path "$classes\Directory\shell\Antigravity" -Name "(default)" -Value "Open with Antigravity"
New-Item -Path "$classes\Directory\shell\Antigravity\command" -Force | Out-Null
Set-ItemProperty -Path "$classes\Directory\shell\Antigravity\command" -Name "(default)" -Value $command

# http/https URL handler (kept as an OpenWith candidate; default browser choice
# is left to the user in Windows Settings > Default apps).
foreach ($scheme in @("http", "https")) {
  New-Item -Path "$classes\$scheme\shell\open\command" -Force | Out-Null
}

# App Paths helps "Run" and file pickers find the executable.
$appPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\antigravity_flutter.exe"
New-Item -Path $appPath -Force | Out-Null
Set-ItemProperty -Path $appPath -Name "(default)" -Value $Exe
Set-ItemProperty -Path $appPath -Name "Path" -Value (Split-Path $Exe)

# Explicit taskbar identity matching windows/runner/main.cpp.
New-Item -Path "HKCU:\Software\Classes\AppUserModelId\$AppId" -Force | Out-Null
Set-ItemProperty -Path "HKCU:\Software\Classes\AppUserModelId\$AppId" -Name "DisplayName" -Value "Antigravity"

Write-Host "Registered per-user Antigravity associations for $Exe"
Write-Host "Choose Antigravity in Windows Settings > Default apps to make it the default for a file type or http(s)."
