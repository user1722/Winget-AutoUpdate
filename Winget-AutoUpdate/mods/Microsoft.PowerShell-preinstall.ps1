# Microsoft.PowerShell-preinstall.ps1
# PowerShell 7 als MSI auf der LTS-Linie halten und dort aktuell halten.
#
# Hintergrund: Ab PowerShell 7.7 gibt es in winget nur noch MSIX-Pakete. winget kann eine
# MSI-Installation nicht in MSIX umwandeln ("install technology is different"), und MSIX laesst sich
# als SYSTEM so nicht installieren (Exit 0x80070057). WAU wuerde es bei jedem Lauf erneut versuchen.
#
# Was der Mod tut (nur bei einer MSI-Installation von PowerShell 7):
#   - Angebot in der MSI-Linie ($MsiLine, z. B. 7.6.11 -> 7.6.12): normales Update durch WAU
#   - Angebot einer anderen Linie (7.7 und neuer, nur MSIX): ausgelassen. Stattdessen spielt der Mod
#     den neuesten Patch der MSI-Linie als MSI ein:
#       winget upgrade --id Microsoft.PowerShell --version <7.6.x> --installer-type wix --scope machine
#     Aeltere MSI-Installationen (7.4/7.5, Support-Ende 10.11.2026) werden so auf 7.6 gehoben.
#   - laeuft gerade pwsh.exe, wird bis zu $MaxDeferDays Tage gewartet
# MSIX-Installationen (pro Benutzer) und Erstinstallationen werden nicht angefasst.

# --- Einstellungen -----------------------------------------------------------------
$MsiLine      = '7.6'   # letzte Linie mit MSI (LTS, Support bis 14.11.2028)
$MaxDeferDays = 3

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

function Get-PwshMsiEntry {
    @(Get-ModInstalledEntry -Regex '^PowerShell 7-(x64|x86|arm64)$' | Where-Object { $_.ProductCode }) | Select-Object -First 1
}

function Get-PwshLine ([string]$Version) {
    $v = ConvertTo-ModVersion $Version
    if ($v) { return '{0}.{1}' -f $v.Major, $v.Minor }
    return ''
}

# Nur im WAU-Update-Lauf eingreifen; Erstinstallationen (winget-install.ps1) unveraendert lassen
if (-not (Test-ModInWAU)) { Complete-ModPreCheck; return }

$entry = Get-PwshMsiEntry
if (-not $entry) {
    Write-ModLog 'keine MSI-Installation von PowerShell 7 gefunden - Update wie von winget vorgesehen'
    Complete-ModPreCheck
    return
}

$installed = [string]$entry.DisplayVersion
$line = $MsiLine
$offered = ''
if ($app -and $app.AvailableVersion) { $offered = [string]$app.AvailableVersion }

# Angebot innerhalb der MSI-Linie (MSI -> MSI): WAU macht das normale Update
if ($offered -and (Get-PwshLine $offered) -eq $line) {
    Write-ModLog ('Update {0} -> {1} bleibt in der Linie {2} - normales Update' -f $installed, $offered, $line)
    if (-not (Test-ModAdmin)) { Skip-ModUpdate 'kein Administratorkontext (Benutzerlauf von WAU)' }
    if (Test-ModPendingReboot) { Skip-ModUpdate 'Neustart ausstehend - Update wuerde nur halb installiert' }
    if (Test-ModMsiBusy) { Skip-ModUpdate 'eine andere Installation laeuft gerade (sonst Exit 1618)' }
    Skip-ModIfRunning -What 'PowerShell 7' -DisplayName @('PowerShell 7-*') -ProcessName @('pwsh') -MaxDeferDays $MaxDeferDays
    Complete-ModPreCheck
    return
}

# Neuesten Patch der Linie in winget suchen
$latest = $null
$wg = Get-ModWinget
if ($wg) {
    $out = @(& $wg show --id Microsoft.PowerShell -e --versions -s winget --accept-source-agreements --disable-interactivity 2>&1)
    foreach ($s in $out) {
        $t = ([string]$s).Trim()
        if ($t -notmatch '^\d+(\.\d+){1,3}$' -or (Get-PwshLine $t) -ne $line) { continue }
        if (-not $latest -or (ConvertTo-ModVersion $t) -gt (ConvertTo-ModVersion $latest)) { $latest = $t }
    }
}

if ($latest -and (ConvertTo-ModVersion $latest) -gt (ConvertTo-ModVersion $installed)) {
    if (-not (Test-ModAdmin)) { Skip-ModUpdate 'kein Administratorkontext (Benutzerlauf von WAU)' }
    if (Test-ModPendingReboot) { Skip-ModUpdate 'Neustart ausstehend - Update wuerde nur halb installiert' }
    if (Test-ModMsiBusy) { Skip-ModUpdate 'eine andere Installation laeuft gerade (sonst Exit 1618)' }
    Skip-ModIfRunning -What 'PowerShell 7' -DisplayName @('PowerShell 7-*') -ProcessName @('pwsh') -MaxDeferDays $MaxDeferDays

    Write-ModLog ('PowerShell {0} (MSI): {1} aus der MSI-Linie {2} wird eingespielt' -f $installed, $latest, $line) 'INFO' -Wau
    $rc = Invoke-ModWinget -Arguments @('upgrade', '--id', 'Microsoft.PowerShell', '-e', '--version', $latest, '--installer-type', 'wix',
        '--scope', 'machine', '-s', 'winget', '-h', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
    $now = [string](Get-PwshMsiEntry).DisplayVersion
    if ((ConvertTo-ModVersion $now) -ge (ConvertTo-ModVersion $latest)) {
        Write-ModLog ('PowerShell auf {0} aktualisiert (MSI, Linie {1})' -f $now, $line) 'OK' -Wau
        $installed = $now
    }
    else {
        Write-ModLog ('PowerShell-Patch {0} nicht installiert (winget Exit {1}) - naechster Lauf versucht es erneut' -f $latest, $rc) 'WARN' -Wau
    }
}

if ($offered) { $offerText = 'PowerShell {0} gibt es nur als MSIX' -f $offered } else { $offerText = 'Andere Linie nur als MSIX' }
Skip-ModUpdate ('{0} - MSI-Installation bleibt auf {1} (installiert {2})' -f $offerText, $line, $installed)
