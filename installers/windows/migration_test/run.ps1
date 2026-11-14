# Copyright (C) 2026 Front Porch AI
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Runs the Front Porch AI -> Side Patio AI move from setup.iss for real, in a
# scratch folder under a scratch AppId (MIGRATION_TEST), and checks the result:
#   1. an update handed the old default folder (/DIR, as "Install now" passes
#      it) installs to the new folder, copies the settings, keeps the old
#      settings as a backup, and removes the old program folder and Start Menu
#      group;
#   2. a second update never overwrites the copied settings;
#   3. a custom install folder is kept.
# Nothing outside the scratch folder is touched except the scratch AppId's own
# uninstall entry and Start Menu group, which the test uninstalls at the end.
#
#   powershell -ExecutionPolicy Bypass -File installers\windows\migration_test\run.ps1

$ErrorActionPreference = 'Stop'
$repo = Resolve-Path (Join-Path $PSScriptRoot '..\..\..')
$iscc = @(
  "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
  'C:\Program Files (x86)\Inno Setup 6\ISCC.exe',
  'C:\Program Files\Inno Setup 6\ISCC.exe'
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw 'Inno Setup 6 (ISCC.exe) is not installed' }

$root = Join-Path ([IO.Path]::GetTempPath()) ("spai-move-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
$local = Join-Path $root 'local'
$roaming = Join-Path $root 'roaming'
$oldApp = Join-Path $local 'Front Porch AI'
$newApp = Join-Path $local 'Side Patio AI'
$oldSettings = Join-Path $roaming 'com.antigravity\Front Porch AI'
$newSettings = Join-Path $roaming 'GoFig Studios\Side Patio AI'
$build = Join-Path $root 'build\Release'
$programs = [Environment]::GetFolderPath('Programs')
$legacyGroup = Join-Path $programs 'Front Porch AI Migration Test Legacy'
$failures = New-Object System.Collections.Generic.List[string]

function Check($ok, $what) {
  if ($ok) { Write-Host "  ok   $what" } else { Write-Host "  FAIL $what"; $failures.Add($what) }
}

function Install($dir, $log) {
  # Start-Process joins these with spaces and quotes nothing, so a folder with a
  # space must carry its own quotes. /TASKS= keeps the desktop shortcut off.
  $p = Start-Process -FilePath (Join-Path $root 'out\Side_Patio_AI_Setup.exe') -PassThru -Wait -ArgumentList @(
    '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/TASKS=""', "/DIR=`"$dir`"",
    "/LOG=`"$(Join-Path $root $log)`"")
  if ($p.ExitCode -ne 0) { throw "installer exited with $($p.ExitCode); see $(Join-Path $root $log)" }
}

try {
  # A Front Porch AI install and its settings, as they are on disk today.
  New-Item -ItemType Directory -Force $oldApp, (Join-Path $oldSettings 'logs'), $build, $legacyGroup | Out-Null
  Set-Content (Join-Path $oldApp 'front_porch_ai.exe') 'old program'
  Set-Content (Join-Path $oldApp 'unins000.exe') 'old uninstaller'
  Set-Content (Join-Path $oldSettings 'shared_preferences.json') '{"flutter.max_length":4096}'
  [IO.File]::WriteAllBytes((Join-Path $oldSettings 'flutter_secure_storage.dat'), [byte[]](1..64))
  Set-Content (Join-Path $oldSettings 'logs\front_porch.log') 'a log line'
  Set-Content (Join-Path $legacyGroup 'Front Porch AI.lnk') 'old shortcut'
  # The new build: two stand-in files are enough, nothing is run.
  Set-Content (Join-Path $build 'side_patio_ai.exe') 'new program'
  Set-Content (Join-Path $root 'build\vc_redist.x64.exe') 'stand-in'

  & $iscc /Q /DMIGRATION_TEST=1 "/DInstallRoot=$local" "/DSettingsRoot=$roaming" /DMyAppVersion=1.2.0 `
    "/DMyAppBuildDir=$build" "/DMyAppLicenseFile=$(Join-Path $repo 'LICENSE')" `
    "/DMyAppIconFile=$(Join-Path $repo 'windows\runner\resources\app_icon.ico')" `
    "/O$(Join-Path $root 'out')" (Join-Path $repo 'installers\windows\setup.iss')
  if ($LASTEXITCODE -ne 0) { throw "ISCC failed ($LASTEXITCODE)" }

  Write-Host '1. update from Front Porch AI, handed the old folder'
  Install $oldApp 'install1.log'
  Check (Test-Path (Join-Path $newApp 'side_patio_ai.exe')) 'the new program is in the new folder'
  Check (-not (Test-Path $oldApp)) 'the old program folder is gone'
  Check ((Get-Content (Join-Path $newSettings 'shared_preferences.json') -Raw).Trim() -eq '{"flutter.max_length":4096}') 'settings were copied'
  Check ([Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $newSettings 'flutter_secure_storage.dat'))) -eq `
         [Convert]::ToBase64String([byte[]](1..64))) 'the secure store was copied byte for byte'
  Check (Test-Path (Join-Path $newSettings 'logs\front_porch.log')) 'subfolders were copied'
  Check (Test-Path (Join-Path $oldSettings 'shared_preferences.json')) 'the old settings stay as a backup'
  Check (-not (Test-Path $legacyGroup)) 'the old Start Menu group is gone'

  Write-Host '2. a second update keeps the settings the app has written since'
  Set-Content (Join-Path $newSettings 'shared_preferences.json') '{"flutter.max_length":2048}'
  Install $newApp 'install2.log'
  Check ((Get-Content (Join-Path $newSettings 'shared_preferences.json') -Raw).Trim() -eq '{"flutter.max_length":2048}') 'settings were not overwritten'
  Check (Test-Path (Join-Path $newApp 'side_patio_ai.exe')) 'still in the new folder'

  Write-Host '3. a custom folder is kept'
  $custom = Join-Path $root 'custom place'
  Install $custom 'install3.log'
  Check (Test-Path (Join-Path $custom 'side_patio_ai.exe')) 'installed to the custom folder'
}
finally {
  foreach ($dir in @((Join-Path $root 'custom place'), $newApp)) {
    $un = Join-Path $dir 'unins000.exe'
    if (Test-Path $un) { Start-Process $un -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES' -Wait }
  }
  if (Test-Path $legacyGroup) { Remove-Item -Recurse -Force $legacyGroup }
  Start-Sleep -Seconds 2
  if (-not $env:SPAI_KEEP) { Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue } else { Write-Host "kept $root" }
}

if ($failures.Count) { Write-Host "$($failures.Count) check(s) failed"; exit 1 }
Write-Host 'all checks passed'
