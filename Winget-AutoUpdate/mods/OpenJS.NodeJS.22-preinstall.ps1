# OpenJS.NodeJS.22-preinstall.ps1
# Node.js 22: Update nur, wenn das Programm gerade nicht laeuft.
# Laufende Node-Prozesse (Entwicklungsserver, Build, Dienste) halten node.exe fest.
# Laeuft es, wird das Update ausgelassen und beim naechsten WAU-Lauf erneut versucht.

# --- Einstellungen -----------------------------------------------------------------
$What           = 'Node.js 22'
$DisplayName    = @('Node.js*')          # Uninstall-Eintraege -> Installationsordner
$ProcessName    = @('node')            # zusaetzliche Prozessnamen
$ExcludeProcess = @()            # stoeren das Update nicht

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
if (Test-ModPendingReboot) { Skip-ModUpdate 'Neustart ausstehend - Update wuerde nur halb installiert' }
if (Test-ModMsiBusy) { Skip-ModUpdate 'eine andere Installation laeuft gerade (sonst Exit 1618)' }

Skip-ModIfRunning -What $What -DisplayName $DisplayName -ProcessName $ProcessName -ExcludeProcess $ExcludeProcess
Complete-ModPreCheck
