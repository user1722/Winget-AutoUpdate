# TeamViewer.TeamViewer-preinstall.ps1
# - Keine laufende Fernwartungssitzung abreissen (max. 1 Tag Aufschub, Sicherheitsupdate!)
# - 32-Bit-TeamViewer auf 64-Bit-Windows: ZUERST 64-Bit installieren, DANACH 32-Bit entfernen.
#   Die alte Fassung deinstallierte zuerst, beendete alle TeamViewer-Prozesse und wartete
#   ohne Zeitlimit auf deren Ende - nach dem Neustart des TeamViewer-Dienstes konnte WAU
#   dabei haengen bleiben.

# --- Einstellungen -----------------------------------------------------------------
$SessionProcess = @('TeamViewer_Desktop', 'tv_w32', 'tv_x64')
$MaxDeferDays   = 1
$EntryRegex     = '^TeamViewer( \d+)?$'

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

if (-not (Test-ModAdmin)) { Skip-ModUpdate 'kein Administratorkontext (Benutzerlauf von WAU)' }

# Laufende Fernwartung? (Prozesse, die TeamViewer bei einer Sitzung startet)
# Kritische Sicherheitsupdates: hoechstens 1 Tag Aufschub, danach wird aktualisiert.
$session = @(Get-ModProcess -Name $SessionProcess)
if ($session.Count -gt 0) {
    Skip-ModUpdate ('TeamViewer-Sitzung vermutlich aktiv: {0}' -f (Format-ModProcess $session)) -MaxDeferDays $MaxDeferDays
}

if ([Environment]::Is64BitOperatingSystem) {
    $x86 = @(Get-ModInstalledEntry -Regex $EntryRegex | Where-Object { -not $_.Is64 })
    if ($x86.Count -gt 0) {
        Write-ModLog '32-Bit-TeamViewer gefunden - erst 64-Bit installieren, dann 32-Bit entfernen' -Wau
        $null = Invoke-ModWinget -Arguments @('install', '--id', 'TeamViewer.TeamViewer', '--exact', '--source', 'winget',
            '--architecture', 'x64', '--silent', '--accept-source-agreements', '--accept-package-agreements', '--disable-interactivity')
        $x64 = @(Get-ModInstalledEntry -Regex $EntryRegex | Where-Object { $_.Is64 })
        if ($x64.Count -gt 0) {
            foreach ($e in @(Get-ModInstalledEntry -Regex $EntryRegex | Where-Object { -not $_.Is64 })) {
                $null = Uninstall-ModEntry -Entry $e
            }
        }
        else {
            Write-ModLog '64-Bit-TeamViewer nicht bestaetigt - 32-Bit-Version bleibt installiert' 'WARN'
        }
    }
}
Complete-ModPreCheck
