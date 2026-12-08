# TeamViewer.TeamViewer.Host-preinstall.ps1
# Keine laufende Fernwartungssitzung abreissen (max. 1 Tag Aufschub, Sicherheitsupdate!).

# --- Einstellungen -----------------------------------------------------------------
$SessionProcess = @('TeamViewer_Desktop', 'tv_w32', 'tv_x64')
$MaxDeferDays   = 1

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

if (-not (Test-ModAdmin)) { Skip-ModUpdate 'kein Administratorkontext (Benutzerlauf von WAU)' }

# Laufende Fernwartung? (Prozesse, die TeamViewer bei einer Sitzung startet)
# Kritische Sicherheitsupdates: hoechstens 1 Tag Aufschub, danach wird aktualisiert.
$session = @(Get-ModProcess -Name $SessionProcess)
if ($session.Count -gt 0) {
    Skip-ModUpdate ('TeamViewer-Sitzung vermutlich aktiv: {0}' -f (Format-ModProcess $session)) -MaxDeferDays $MaxDeferDays
}

Complete-ModPreCheck
