# PostgreSQL.PostgreSQL.15-installed.ps1
# Nach erfolgreichem Update: vorher laufende Dienste wieder starten und pruefen.

#region Helfer laden
$ModHelper = @((Join-Path $PSScriptRoot '_WAU-ModHelper.ps1'), (Join-Path $env:ProgramData 'Winget-AutoUpdate\mods\_WAU-ModHelper.ps1')) |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $ModHelper) { Write-Host 'MOD: _WAU-ModHelper.ps1 fehlt'; return }
. $ModHelper
#endregion

Restore-ModState
foreach ($s in @(Get-Service -Name 'postgresql*' -ErrorAction SilentlyContinue)) {
    if ($s.StartType -eq 'Automatic' -and $s.Status -ne 'Running') {
        try {
            Start-Service -Name $s.Name -ErrorAction Stop
            Write-ModLog ('Dienst gestartet: {0}' -f $s.Name) 'OK' -Wau
        }
        catch { Write-ModLog ('Dienst {0} startet nicht: {1}' -f $s.Name, $_.Exception.Message) 'WARN' }
    }
}
$entry = @(Get-ModInstalledEntry -DisplayName 'PostgreSQL 15*')
Write-ModLog ('PostgreSQL jetzt: {0}' -f ((@($entry) | ForEach-Object { $_.DisplayVersion }) -join ', ')) 'OK' -Wau
Clear-ModDefer
