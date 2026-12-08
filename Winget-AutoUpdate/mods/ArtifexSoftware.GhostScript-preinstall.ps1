# ArtifexSoftware.GhostScript-preinstall.ps1
# Ghostscript installiert jede Version in einen eigenen Ordner (gs9.x, gs10.x ...);
# alte Versionen bleiben angreifbar und loesen bei winget immer wieder ein Update aus.
# - Update nur, wenn gerade nichts mit Ghostscript gedruckt/konvertiert wird
# - neueste 64-Bit-Version sicherstellen, DANACH aeltere 64-Bit-Versionen entfernen
# - bei 32-Bit nur aufraeumen (aelteste raus, neueste 32-Bit bleibt)
# Die alte Fassung hatte einen Tippfehler ("APPuninstall = ..." ohne $): Ghostscript
# wurde deinstalliert, aber nicht mehr neu installiert.

# --- Einstellungen -----------------------------------------------------------------
$GsProcess = @('gswin64c', 'gswin64', 'gswin32c', 'gswin32')
$Regex64   = '^(GPL |Artifex )?Ghostscript.*64[ -]?bit'
$Regex32   = '^(GPL |Artifex )?Ghostscript(?!.*64[ -]?bit)'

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

$gs = @(Get-ModProcess -Name $GsProcess)
if ($gs.Count -gt 0) { Skip-ModUpdate ('Ghostscript arbeitet gerade: {0}' -f (Format-ModProcess $gs)) }

$target = $null
if ($app -and $app.AvailableVersion) { $target = [string]$app.AvailableVersion }
Invoke-ModSideBySideCleanup -Regex $Regex64 -WingetId 'ArtifexSoftware.GhostScript' -TargetVersion $target
Invoke-ModSideBySideCleanup -Regex $Regex32
Complete-ModPreCheck
