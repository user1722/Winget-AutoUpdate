# TigerVNC.TigerVNC-preinstall.ps1
# TigerVNC: Update nur, wenn keine Fernsitzung laeuft
#   - kein Viewer geoeffnet (laufende Fernwartung von diesem PC aus)
#   - niemand mit dem TigerVNC-Server auf diesem PC verbunden

# --- Einstellungen -----------------------------------------------------------------
$ViewerProcess = @('vncviewer*')
$ServerProcess = @('winvnc4', 'winvnc')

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

$viewer = @(Get-ModProcess -Name $ViewerProcess)
if ($viewer.Count -gt 0) {
    Skip-ModUpdate ('VNC-Viewer ist geoeffnet: {0}' -f (Format-ModProcess $viewer))
}
$ports = @(Get-ModListenPort -ProcessName $ServerProcess)
if ($ports.Count -gt 0) {
    $clients = @(Get-ModTcpClient -Port $ports)
    if ($clients.Count -gt 0) {
        Skip-ModUpdate ('{0} VNC-Verbindung(en) zu diesem PC aktiv' -f $clients.Count)
    }
}
Complete-ModPreCheck
