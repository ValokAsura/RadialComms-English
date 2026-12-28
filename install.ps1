# Copies the mod to Saved Games\DCS (change $dst if you use DCS.openbeta)
$dst = Join-Path $env:USERPROFILE "Saved Games\DCS"
$src = $PSScriptRoot
Copy-Item "$src\Scripts" $dst -Recurse -Force
# do not overwrite your config/menu if they already exist
foreach ($f in "RadialCommsConfig.lua","RadialCommsMenu.lua") {
  if (-not (Test-Path "$dst\Config\$f")) { Copy-Item "$src\Config\$f" "$dst\Config\$f" }
  else { Write-Host "Keeping $f (copy it by hand if you want the new version)" }
}
Write-Host "Installed in $dst. Restart DCS."
