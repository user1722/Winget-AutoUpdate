# Greenshot.Greenshot-preuninstall.ps1 (winget-install.ps1 -Uninstall)
# Greenshot beenden und die von -installed angelegte Verknuepfung entfernen.

#region Helfer laden
$ModHelper = @((Join-Path $PSScriptRoot '_WAU-ModHelper.ps1'), (Join-Path $env:ProgramData 'Winget-AutoUpdate\mods\_WAU-ModHelper.ps1')) |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $ModHelper) { Write-Host 'MOD: _WAU-ModHelper.ps1 fehlt'; return }
. $ModHelper
#endregion

$procs = @(Get-ModProcess -Name 'Greenshot')
if ($procs.Count -gt 0) { $null = Stop-ModProcess -Process $procs -TimeoutSec 20 }
$lnk = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Greenshot.lnk'
if (Test-Path -LiteralPath $lnk) { Remove-Item -LiteralPath $lnk -Force -ErrorAction SilentlyContinue }
