# MySolutionsNORDIC.NSClient++-preinstall.ps1
# - nsclient.ini sichern (logs\nsclient-backup\, die letzten 5 bleiben)
# - Dienst nscp sauber stoppen (bisher: alle Prozesse/Dienste mit "nscp" im Namen hart beendet)
# - -installed bzw. die Sicherungen starten den Dienst danach wieder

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

$backupDir = Join-Path $Script:WAURoot 'logs\nsclient-backup'
foreach ($ini in @((Join-Path $env:ProgramFiles 'NSClient++\nsclient.ini'), (Join-Path ${env:ProgramFiles(x86)} 'NSClient++\nsclient.ini'))) {
    if (-not $ini -or -not (Test-Path -LiteralPath $ini)) { continue }
    try {
        if (-not (Test-Path -LiteralPath $backupDir)) { $null = New-Item -Path $backupDir -ItemType Directory -Force }
        $dest = Join-Path $backupDir ('nsclient_{0}.ini' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
        Copy-Item -LiteralPath $ini -Destination $dest -Force
        Write-ModLog ('nsclient.ini gesichert: {0}' -f $dest)
    }
    catch { Write-ModLog ('Sicherung von {0} fehlgeschlagen: {1}' -f $ini, $_.Exception.Message) 'WARN' }
}
Get-ChildItem -LiteralPath $backupDir -Filter 'nsclient_*.ini' -ErrorAction SilentlyContinue |
    Sort-Object -Property LastWriteTime -Descending | Select-Object -Skip 5 | Remove-Item -Force -ErrorAction SilentlyContinue

Save-ModState -Service 'nscp'
$null = Stop-ModService -Name 'nscp' -TimeoutSec 60
$procs = @(Get-ModProcess -Name 'nscp')
if ($procs.Count -gt 0) { $null = Stop-ModProcess -Process $procs -TimeoutSec 20 }
Complete-ModPreCheck
