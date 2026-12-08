# Logitech.GHUB-preinstall.ps1
# G HUB-Updater und Tray vor dem Update beenden (mit Zeitlimit).
# Die alte Fassung startete zusaetzlich den Uninstaller ohne Stillschalter: der wartete
# in Sitzung 0 unsichtbar auf eine Eingabe und konnte WAU dauerhaft blockieren.
# Empfehlung: G HUB aktualisiert sich selbst - Logitech.GHUB aus der Whitelist nehmen.

#region Helfer laden (fehlt er, wird das Update sicherheitshalber ausgelassen)
$ModHelper = @((Join-Path $PSScriptRoot '_WAU-ModHelper.ps1'), (Join-Path $env:ProgramData 'Winget-AutoUpdate\mods\_WAU-ModHelper.ps1')) |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $ModHelper) {
    Write-Host 'MOD: _WAU-ModHelper.ps1 fehlt - Update ausgelassen'
    if (@(Get-PSCallStack | Where-Object { $_.Command -eq 'Update-App' }).Count -gt 0) { continue }
    exit 1
}
. $ModHelper
#endregion

$procs = @(Get-ModProcess -Name 'lghub_updater', 'lghub_system_tray')
if ($procs.Count -gt 0) { $null = Stop-ModProcess -Process $procs -TimeoutSec 20 }
Complete-ModPreCheck
