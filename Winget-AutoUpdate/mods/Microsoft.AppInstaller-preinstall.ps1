# Microsoft.AppInstaller-preinstall.ps1
# winget/App Installer: Update auslassen, wenn winget bereits auf der Zielversion ist.
# Hintergrund: Auf einigen PCs (u. a. P265, P283, PR7IGBVIGVMDSO6) "aktualisierte" WAU
# AppInstaller bei jedem Lauf von 1.29.380 auf 1.29.380 - Exit 0, Version unveraendert,
# von WAU als Fehlschlag gezaehlt. Echte Updates laufen weiter durch.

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

$target = $null
if ($app -and $app.AvailableVersion) { $target = ConvertTo-ModVersion ([string]$app.AvailableVersion) }
$wg = Get-ModWinget
if ($target -and $wg) {
    $raw = @(& $wg --version 2>$null)
    $current = ConvertTo-ModVersion ([string]($raw | Select-Object -First 1))
    if ($current -ge $target) {
        Skip-ModUpdate ('winget ist bereits auf {0} (Ziel {1}) - Update waere ein Leerlauf' -f $current, $target)
    }
}
Complete-ModPreCheck
