# Greenshot.Greenshot-install.ps1
# Laeuft direkt nach winget upgrade/install: Das Setup startet Greenshot als SYSTEM in
# Sitzung 0 (unsichtbar, ohne Benutzerprofil). Nur diese Instanz wird beendet;
# -installed startet Greenshot danach richtig beim Benutzer.

#region Helfer laden
$ModHelper = @((Join-Path $PSScriptRoot '_WAU-ModHelper.ps1'), (Join-Path $env:ProgramData 'Winget-AutoUpdate\mods\_WAU-ModHelper.ps1')) |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $ModHelper) { Write-Host 'MOD: _WAU-ModHelper.ps1 fehlt'; return }
. $ModHelper
#endregion

$procs = @(Get-ModProcess -Name 'Greenshot' | Where-Object { $_.SessionId -eq 0 })
if ($procs.Count -gt 0) { $null = Stop-ModProcess -Process $procs -TimeoutSec 20 }
