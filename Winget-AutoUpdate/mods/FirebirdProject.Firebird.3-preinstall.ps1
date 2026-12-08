# FirebirdProject.Firebird.3-preinstall.ps1
# Firebird wird nur aktualisiert, wenn keine Anwendung mit dem Server verbunden ist.
# Vorher laufende Firebird-Dienste startet -installed (bzw. die Sicherungen) wieder.

# --- Einstellungen -----------------------------------------------------------------
$ServerProcess = @('firebird', 'fbserver', 'fb_inet_server')
$DefaultPort   = 3050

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

$ports = @(Get-ModListenPort -ProcessName $ServerProcess)
if ($ports.Count -eq 0) { $ports = @($DefaultPort) }
$clients = @(Get-ModTcpClient -Port $ports)
if ($clients.Count -gt 0) {
    Skip-ModUpdate ('{0} aktive Datenbankverbindung(en) auf Port {1}' -f $clients.Count, ($ports -join ','))
}

Save-ModState -Service 'Firebird*'
Complete-ModPreCheck
