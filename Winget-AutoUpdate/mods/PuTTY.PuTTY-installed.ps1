# PuTTY.PuTTY-installed.ps1
# Startmenue-Ordner aus dem Systemprofil (Setup als SYSTEM) fuer alle Benutzer kopieren.

# --- Einstellungen -----------------------------------------------------------------
$CopyFile = Join-Path $env:windir 'System32\config\systemprofile\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\PuTTY (64-bit)'
$CopyTo   = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs'

#region Helfer laden
$ModHelper = @((Join-Path $PSScriptRoot '_WAU-ModHelper.ps1'), (Join-Path $env:ProgramData 'Winget-AutoUpdate\mods\_WAU-ModHelper.ps1')) |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $ModHelper) { Write-Host 'MOD: _WAU-ModHelper.ps1 fehlt'; return }
. $ModHelper
#endregion

if (Test-Path -LiteralPath $CopyFile) {
    Copy-Item -LiteralPath $CopyFile -Destination $CopyTo -Recurse -Force -ErrorAction SilentlyContinue
    Write-ModLog ('Startmenue-Ordner kopiert nach {0}' -f $CopyTo)
}
Clear-ModDefer
