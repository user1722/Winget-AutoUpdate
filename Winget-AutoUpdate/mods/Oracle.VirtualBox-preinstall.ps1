# Oracle.VirtualBox-preinstall.ps1
# VirtualBox: Update nur, wenn keine VM und keine VirtualBox-Oberflaeche laeuft.
# Das Setup stoppt laufende VMs hart und installiert die Netzwerktreiber neu
# (kurzer Netzwerkausfall). Hintergrunddienste (VBoxSDS/VBoxSVC) blockieren nicht.

# --- Einstellungen -----------------------------------------------------------------
$VmProcess = @('VirtualBoxVM', 'VBoxHeadless', 'VirtualBox', 'VBoxManage')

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

$vms = @(Get-ModProcess -Name $VmProcess)
if ($vms.Count -gt 0) {
    Skip-ModUpdate ('VirtualBox/VM laeuft: {0}' -f (Format-ModProcess $vms))
}
Complete-ModPreCheck
