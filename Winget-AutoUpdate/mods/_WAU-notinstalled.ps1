# _WAU-notinstalled.ps1
# Globaler Mod von WAU: laeuft nach JEDEM fehlgeschlagenen Update (ausser die App hat
# einen eigenen -notinstalled-Mod). Hat der -preinstall-Mod Dienste/Programme gestoppt,
# werden sie hier wieder gestartet. Ohne gesicherten Zustand passiert nichts.

#region Helfer laden
$ModHelper = @((Join-Path $PSScriptRoot '_WAU-ModHelper.ps1'), (Join-Path $env:ProgramData 'Winget-AutoUpdate\mods\_WAU-ModHelper.ps1')) |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $ModHelper) { Write-Host 'MOD: _WAU-ModHelper.ps1 fehlt'; return }
. $ModHelper
#endregion

if (-not $Script:ModAppId) { return }
if (Test-Path -LiteralPath (Get-ModStateFile)) {
    Write-ModLog 'Update fehlgeschlagen - vorheriger Zustand wird wiederhergestellt' 'WARN'
    Restore-ModState
}
