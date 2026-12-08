# PuTTY.PuTTY-preuninstall.ps1 (winget-install.ps1 -Uninstall)
# Kopierten Startmenue-Ordner entfernen. Die Deinstallation selbst erledigt winget.
# (Die alte Fassung rief Uninstall-ModsApp auf - diese Funktion war im Mod nicht
# definiert, der Aufruf lief ins Leere.)

#region Helfer laden
$ModHelper = @((Join-Path $PSScriptRoot '_WAU-ModHelper.ps1'), (Join-Path $env:ProgramData 'Winget-AutoUpdate\mods\_WAU-ModHelper.ps1')) |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $ModHelper) { Write-Host 'MOD: _WAU-ModHelper.ps1 fehlt'; return }
. $ModHelper
#endregion

$folder = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\PuTTY (64-bit)'
if (Test-Path -LiteralPath $folder) {
    Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue
    Write-ModLog ('Startmenue-Ordner entfernt: {0}' -f $folder)
}
