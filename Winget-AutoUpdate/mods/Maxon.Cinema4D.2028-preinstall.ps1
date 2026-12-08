# Maxon.Cinema4D.2028-preinstall.ps1
# Cinema 4D 2028: Update nur, wenn das Programm gerade nicht laeuft.
# Schuetzt offene Szenen und laufende Renderjobs (auch Team Render/Commandline).
# Laeuft es, wird das Update ausgelassen und beim naechsten WAU-Lauf erneut versucht.

# --- Einstellungen -----------------------------------------------------------------
$What           = 'Cinema 4D 2028'
$DisplayName    = @('*Cinema 4D 2028*')          # Uninstall-Eintraege -> Installationsordner
$ProcessName    = @()            # zusaetzliche Prozessnamen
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
