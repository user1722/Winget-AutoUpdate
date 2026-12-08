# Microsoft.Teams.Classic-preinstall.ps1
# Teams (klassisch) ist von Microsoft abgekuendigt. Die alte Fassung deinstallierte den
# "Teams Machine-Wide Installer" und installierte Teams Classic danach neu - damit wurde
# die abgekuendigte Version immer wieder hergestellt.
# Jetzt: Update/Neuinstallation wird ausgelassen. Microsoft.Teams.Classic aus der
# Whitelist nehmen und Teams Classic geplant entfernen (neues Teams = Microsoft.Teams).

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

Skip-ModUpdate 'Teams (klassisch) ist abgekuendigt - kein Update mehr; bitte aus der Whitelist nehmen'
