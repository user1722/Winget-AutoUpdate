# _WAU-mods-postsys.ps1
# Laeuft am Ende jedes SYSTEM-Laufs von WAU. Letzte Sicherung: Ist ein Update ohne
# -installed/-notinstalled zu Ende gegangen (z. B. WAU 2.5 bei ausstehendem Neustart),
# werden hier die gestoppten Dienste/Programme wieder gestartet.
# Raeumt ausserdem alte Aufschub-Dateien (> 60 Tage) auf.

#region Helfer laden
$ModHelper = @((Join-Path $PSScriptRoot '_WAU-ModHelper.ps1'), (Join-Path $env:ProgramData 'Winget-AutoUpdate\mods\_WAU-ModHelper.ps1')) |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $ModHelper) { Write-Host 'MOD: _WAU-ModHelper.ps1 fehlt'; return }
. $ModHelper
#endregion

$Script:ModType = 'postsys'
if (Test-Path -LiteralPath $Script:ModStateDir) {
    foreach ($f in @(Get-ChildItem -LiteralPath $Script:ModStateDir -Filter '*.state.json' -ErrorAction SilentlyContinue)) {
        $Script:ModAppId = $f.Name -replace '\.state\.json$', ''
        Write-ModLog 'Zustand war nach dem Update noch offen - wird wiederhergestellt' 'WARN'
        Restore-ModState -AppId $Script:ModAppId
    }
    Get-ChildItem -LiteralPath $Script:ModStateDir -Filter '*.defer.txt' -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-60) } | Remove-Item -Force -ErrorAction SilentlyContinue
}
