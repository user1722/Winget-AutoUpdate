# Greenshot.Greenshot-preinstall.ps1
# Greenshot (Tray) vor dem Update beenden und merken, ob es lief - -installed startet es
# danach wieder in der Sitzung des Benutzers. Hinweis: Ein offenes, ungespeichertes
# Bild im Greenshot-Editor geht dabei verloren (wie bisher).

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

Save-ModState -ProcessName 'Greenshot'
$procs = @(Get-ModProcess -Name 'Greenshot')
if ($procs.Count -gt 0) { $null = Stop-ModProcess -Process $procs -TimeoutSec 20 }
Complete-ModPreCheck
