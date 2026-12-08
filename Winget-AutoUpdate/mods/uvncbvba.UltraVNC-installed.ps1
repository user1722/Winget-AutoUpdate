# uvncbvba.UltraVNC-installed.ps1
# UltraVNC nach erfolgreichem Update:
#   - ultravnc.ini zurueckspielen, falls das Setup sie entfernt oder ersetzt hat
#   - Dienst uvnc_service neu registrieren, falls er vorher lief und jetzt fehlt
#   - Dienst wieder starten (bzw. neu starten, wenn die ini zurueckgespielt wurde)

#region Helfer laden
$ModHelper = @((Join-Path $PSScriptRoot '_WAU-ModHelper.ps1'), (Join-Path $env:ProgramData 'Winget-AutoUpdate\mods\_WAU-ModHelper.ps1')) |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $ModHelper) { Write-Host 'MOD: _WAU-ModHelper.ps1 fehlt'; return }
. $ModHelper
#endregion

function Get-UvncDir {
    # Installationsordner mit winvnc.exe (Registry, sonst Standardpfade alter/neuer Setups)
    $cand = @(Get-ModInstallDir -Regex '^UltraVNC\b')
    $cand += @(
        (Join-Path $env:ProgramFiles 'uvnc bvba\UltraVNC'), (Join-Path $env:ProgramFiles 'uvnc\UltraVNC'),
        (Join-Path ${env:ProgramFiles(x86)} 'uvnc bvba\UltraVNC'), (Join-Path ${env:ProgramFiles(x86)} 'uvnc\UltraVNC')
    )
    foreach ($d in $cand) { if ($d -and (Test-Path -LiteralPath (Join-Path $d 'winvnc.exe'))) { return $d } }
    return $null
}
$IniBackup = Join-Path $Script:ModStateDir ('{0}.ultravnc.ini' -f $Script:ModAppId)

$dir = Get-UvncDir
$iniRestored = $false
if ($dir -and (Read-ModStateFile -Path $IniBackup)) {
    $ini = Join-Path $dir 'ultravnc.ini'
    $same = $false
    if (Test-Path -LiteralPath $ini) {
        $same = (Get-FileHash -LiteralPath $ini -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $IniBackup -Algorithm SHA256).Hash
    }
    if (-not $same) {
        try {
            Copy-Item -LiteralPath $IniBackup -Destination $ini -Force -ErrorAction Stop
            $iniRestored = $true
            Write-ModLog 'ultravnc.ini vom Setup veraendert/entfernt - gesicherte Fassung zurueckgespielt' 'WARN' -Wau
        }
        catch { Write-ModLog ('ultravnc.ini nicht zurueckgespielt: {0}' -f $_.Exception.Message) 'WARN' }
    }
}

# Lief der Dienst vor dem Update?
$wasRunning = $false
$raw = Read-ModStateFile -Path (Get-ModStateFile)
if ($raw) { try { $wasRunning = @(($raw | ConvertFrom-Json).Services) -contains 'uvnc_service' } catch { } }

if ($wasRunning -and $dir -and -not (Get-Service -Name 'uvnc_service' -ErrorAction SilentlyContinue)) {
    $rc = Invoke-ModProcess -FilePath (Join-Path $dir 'winvnc.exe') -Arguments '-install' -TimeoutSec 60
    Write-ModLog ('Dienst uvnc_service fehlte nach dem Update - neu registriert (winvnc -install, Exit {0})' -f $rc) 'WARN' -Wau
}

$svc = Get-Service -Name 'uvnc_service' -ErrorAction SilentlyContinue
if ($iniRestored -and $svc -and $svc.Status -eq 'Running') {
    try { Restart-Service -Name 'uvnc_service' -Force -ErrorAction Stop; Write-ModLog 'uvnc_service neu gestartet (ini zurueckgespielt)' }
    catch { Write-ModLog ('uvnc_service Neustart fehlgeschlagen: {0}' -f $_.Exception.Message) 'WARN' }
}
Restore-ModState
if (Test-Path -LiteralPath $IniBackup) { Remove-Item -LiteralPath $IniBackup -Force -ErrorAction SilentlyContinue }
Clear-ModDefer
