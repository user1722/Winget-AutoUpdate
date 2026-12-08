# FirebirdProject.Firebird.4-installed.ps1
# Nach erfolgreichem Update: vorher laufende Firebird-Dienste wieder starten.

#region Helfer laden
$ModHelper = @((Join-Path $PSScriptRoot '_WAU-ModHelper.ps1'), (Join-Path $env:ProgramData 'Winget-AutoUpdate\mods\_WAU-ModHelper.ps1')) |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $ModHelper) { Write-Host 'MOD: _WAU-ModHelper.ps1 fehlt'; return }
. $ModHelper
#endregion

Restore-ModState
foreach ($s in @(Get-Service -Name 'Firebird*' -ErrorAction SilentlyContinue)) {
    if ($s.StartType -eq 'Automatic' -and $s.Status -ne 'Running') {
        try {
            Start-Service -Name $s.Name -ErrorAction Stop
            Write-ModLog ('Dienst gestartet: {0}' -f $s.Name) 'OK' -Wau
        }
        catch { Write-ModLog ('Dienst {0} startet nicht: {1}' -f $s.Name, $_.Exception.Message) 'WARN' }
    }
}
Clear-ModDefer
