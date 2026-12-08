# Microsoft.SQLServer.OLEDBDriver.19-preinstall.ps1
# Microsoft OLE DB Driver 19 for SQL Server: Update nur, wenn kein Programm den Treiber gerade geladen hat.
# Sonst bricht die Installation ab (Datei in Benutzung) oder eine laufende
# Anwendung (Kasse, ERP, Excel-/Power-BI-Abfragen ...) verliert ihre DB-Verbindung.

# --- Einstellungen -----------------------------------------------------------------
$What      = 'Microsoft OLE DB Driver 19 for SQL Server'
$DriverDll = @('msoledbsql19.dll')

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

$users = @(Get-ModDllUser -Dll $DriverDll)
if ($users.Count -gt 0) {
    Skip-ModUpdate ('{0} wird gerade verwendet von: {1}' -f $What, (Format-ModProcess $users))
}
Complete-ModPreCheck
