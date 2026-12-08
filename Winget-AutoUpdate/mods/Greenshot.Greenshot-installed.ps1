# Greenshot.Greenshot-installed.ps1
# - Startmenue-Verknuepfung fuer alle Benutzer anlegen (das Setup als SYSTEM legt sie
#   sonst nur im Systemprofil an). Bisher: pro Benutzer unter C:\Users\<Name> - das passte
#   nicht bei Entra-ID-Profilen mit anderem Ordnernamen.
# - Greenshot wieder starten, wenn es vor dem Update lief.

#region Helfer laden
$ModHelper = @((Join-Path $PSScriptRoot '_WAU-ModHelper.ps1'), (Join-Path $env:ProgramData 'Winget-AutoUpdate\mods\_WAU-ModHelper.ps1')) |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $ModHelper) { Write-Host 'MOD: _WAU-ModHelper.ps1 fehlt'; return }
. $ModHelper
#endregion

$exe = @((Join-Path $env:ProgramFiles 'Greenshot\Greenshot.exe'), (Join-Path ${env:ProgramFiles(x86)} 'Greenshot\Greenshot.exe')) |
    Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
if ($exe) {
    $lnk = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Greenshot.lnk'
    $existing = @(Get-ChildItem -Path (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs') -Filter 'Greenshot*.lnk' -Recurse -ErrorAction SilentlyContinue)
    if ($existing.Count -eq 0) {
        try {
            $shell = New-Object -ComObject WScript.Shell
            $s = $shell.CreateShortcut($lnk)
            $s.TargetPath = $exe
            $s.WorkingDirectory = Split-Path -Path $exe -Parent
            $s.IconLocation = $exe
            $s.Save()
            Write-ModLog ('Startmenue-Verknuepfung angelegt: {0}' -f $lnk)
        }
        catch { Write-ModLog ('Verknuepfung nicht angelegt: {0}' -f $_.Exception.Message) 'WARN' }
    }
}
else {
    Write-ModLog 'Greenshot.exe nicht gefunden' 'WARN'
}
Restore-ModState
Clear-ModDefer
