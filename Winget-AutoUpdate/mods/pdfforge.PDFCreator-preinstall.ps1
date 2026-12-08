# pdfforge.PDFCreator-preinstall.ps1
# PDFCreator: Update nur, wenn das Programm gerade nicht laeuft.
# Waehrend eines Druck-/Konvertierungsauftrags nicht aktualisieren.
# Laeuft es, wird das Update ausgelassen und beim naechsten WAU-Lauf erneut versucht.

# --- Einstellungen -----------------------------------------------------------------
$What           = 'PDFCreator'
$DisplayName    = @('PDFCreator*')          # Uninstall-Eintraege -> Installationsordner
$ProcessName    = @('PDFCreator', 'PDFCreator-cli')            # zusaetzliche Prozessnamen
$ExcludeProcess = @('PDFCreatorSetup*')            # stoeren das Update nicht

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

# Haengengebliebene Setups von frueheren Versuchen beenden (wie bisher)
$stuck = @(Get-ModProcess -Name 'PDFCreatorSetup*')
if ($stuck.Count -gt 0) { $null = Stop-ModProcess -Process $stuck -TimeoutSec 20 }

Skip-ModIfRunning -What $What -DisplayName $DisplayName -ProcessName $ProcessName -ExcludeProcess $ExcludeProcess
Complete-ModPreCheck
