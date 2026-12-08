# Microsoft.VCRedist.2008.x64-preinstall.ps1
# Visual C++ 2008 x64: Neue Versionen landen NEBEN den alten, winget meldet dann
# bei jedem Lauf wieder ein Update. Die alte Fassung deinstallierte deshalb zuerst ALLE
# 2008er Laufzeiten (x64 und x86) und installierte danach neu - schlug die Neuinstallation
# fehl, starteten abhaengige Programme nicht mehr.
# Jetzt: neueste Version sicherstellen, DANACH nur aeltere Eintraege derselben Architektur
# entfernen. Mindestens eine Laufzeit bleibt immer installiert. "Minimum/Additional
# Runtime"-Eintraege werden nicht angefasst.

# --- Einstellungen -----------------------------------------------------------------
$EntryRegex = '^Microsoft Visual C\+\+ 2008 Redistributable - (KB\d+ - )?x64'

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

$target = $null
if ($app -and $app.AvailableVersion) { $target = [string]$app.AvailableVersion }
Invoke-ModSideBySideCleanup -Regex $EntryRegex -WingetId $Script:ModAppId -TargetVersion $target
Complete-ModPreCheck
