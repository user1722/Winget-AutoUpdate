# uvncbvba.UltraVNC-preinstall.ps1
# UltraVNC: Einstellungen und Dienst vor dem Update sichern
#   - ultravnc.ini (Einstellungen inkl. Passwort-Hash) nach <WAU>\ModState (nur SYSTEM/Admins)
#   - laufenden Dienst uvnc_service merken; -installed bzw. _WAU-notinstalled startet ihn wieder
#   - eine bestehende VNC-Verbindung wird beim Update getrennt. Wer das vermeiden will:
#     $SkipWhileConnected = $true (Aufschub hoechstens $MaxDeferDays Tage)

# --- Einstellungen -----------------------------------------------------------------
$SkipWhileConnected = $false
$MaxDeferDays = 1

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

if (-not (Test-ModAdmin)) { Skip-ModUpdate 'kein Administratorkontext (Benutzerlauf von WAU)' }
if (Test-ModPendingReboot) { Skip-ModUpdate 'Neustart ausstehend - Update wuerde nur halb installiert' }
if (Test-ModMsiBusy) { Skip-ModUpdate 'eine andere Installation laeuft gerade (sonst Exit 1618)' }

if ($SkipWhileConnected) {
    $ports = @(Get-ModListenPort -ProcessName 'winvnc')
    if ($ports.Count -gt 0) {
        $clients = @(Get-ModTcpClient -Port $ports)
        if ($clients.Count -gt 0) { Skip-ModUpdate ('{0} VNC-Verbindung(en) zu diesem PC aktiv' -f $clients.Count) -MaxDeferDays $MaxDeferDays }
    }
}

$dir = Get-UvncDir
if ($dir) {
    $ini = Join-Path $dir 'ultravnc.ini'
    if ((Test-Path -LiteralPath $ini) -and (Initialize-ModStateDir)) {
        try {
            Copy-Item -LiteralPath $ini -Destination $IniBackup -Force -ErrorAction Stop
            Write-ModLog ('ultravnc.ini gesichert ({0})' -f $dir)
        }
        catch { Skip-ModUpdate ('ultravnc.ini konnte nicht gesichert werden: {0}' -f $_.Exception.Message) }
    }
}
else { Write-ModLog 'Installationsordner mit winvnc.exe nicht gefunden - nichts zu sichern' 'WARN' }

Save-ModState -Service 'uvnc_service'
Complete-ModPreCheck
