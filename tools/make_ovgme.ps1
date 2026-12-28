# Generates the mod folder for OvGME in dist\RadialComms vX.Y.Z (Scripts and Config only).
# Copy that folder to the OvGME mod library (destination: Saved Games\DCS).
$root = Split-Path -Parent $PSScriptRoot
$ver = "0.0.0"
$m = Select-String -Path "$root\Scripts\RadialComms\RadialComms.lua" -Pattern 'RadialComms v([0-9.]+) started' | Select-Object -First 1
if ($m) { $ver = $m.Matches[0].Groups[1].Value }
$out = Join-Path $root "dist\RadialComms v$ver"
if (Test-Path $out) { Remove-Item $out -Recurse -Force }
New-Item -ItemType Directory -Force $out | Out-Null
Copy-Item "$root\Scripts" $out -Recurse
Copy-Item "$root\Config" $out -Recurse
Write-Host "OvGME mod created in: $out"
