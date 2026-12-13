# Launch the Zappy GUI on Windows with the portable Godot in godot_engine/.
# Usage: .\run_scripts\gui_windows.ps1            -> run the game (Title screen)
#        .\run_scripts\gui_windows.ps1 -Editor    -> open the Godot editor on the project
param([switch]$Editor)

$root  = Split-Path -Parent $PSScriptRoot
$godotItem = Get-ChildItem -Path (Join-Path $root 'godot_engine') -Filter 'Godot_v*-stable_win64.exe' | Sort-Object Name | Select-Object -Last 1
$godot = if ($godotItem) { $godotItem.FullName } else { Join-Path $root 'godot_engine\Godot_v4.7.2-stable_win64.exe' }
$proj  = Join-Path $root 'gui\zappy'

if (-not (Test-Path $godot)) { Write-Error "Godot exe not found: $godot"; exit 1 }

if ($Editor) { & $godot --editor --path $proj } else { & $godot --path $proj }
