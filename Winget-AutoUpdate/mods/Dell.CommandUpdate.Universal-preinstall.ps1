# Dell.CommandUpdate.Universal-preinstall.ps1
# Dell Command | Update
# - Nie aktualisieren, waehrend DCU selbst arbeitet (z. B. BIOS-/Firmware-Update!)
# - Klassisches 32-Bit-DCU -> Umstellung auf "Universal"; Klassik wird erst entfernt,
#   wenn danach Universal installiert werden kann (sonst Klassik wiederherstellen).
# Die alte Fassung deinstallierte bei JEDEM Update alle "Dell Command*"-Programme -
# auch Dell Command | Configure - und installierte nur DCU Universal neu.

# --- Einstellungen -----------------------------------------------------------------
$BusyProcess    = @('DellCommandUpdate', 'dcu-cli')
$UniversalRegex = '^Dell Command \| Update.*Universal'
$DcuRegex       = '^Dell Command \| Update'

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
$busy = @(Get-ModProcess -Name $BusyProcess)
if ($busy.Count -gt 0) { Skip-ModUpdate ('Dell Command | Update arbeitet gerade: {0}' -f (Format-ModProcess $busy)) }
if (Test-ModPendingReboot) { Skip-ModUpdate 'Neustart ausstehend (evtl. BIOS-Update vorgemerkt)' }
if (Test-ModMsiBusy) { Skip-ModUpdate 'eine andere Installation laeuft gerade (sonst Exit 1618)' }

# Klassisch = DCU-Eintrag ohne "Universal" in der 32-Bit-Registry (Program Files (x86))
$classic = @(Get-ModInstalledEntry -Regex $DcuRegex | Where-Object { $_.DisplayName -notmatch 'Universal' -and -not $_.Is64 })
$universal = @(Get-ModInstalledEntry -Regex $UniversalRegex)
$wgArgs = @('--exact', '--source', 'winget', '--silent', '--accept-source-agreements', '--accept-package-agreements', '--disable-interactivity')

if ($classic.Count -gt 0) {
    Write-ModLog ('Klassisches DCU gefunden ({0}) - Umstellung auf Universal' -f $classic[0].DisplayVersion) -Wau
    foreach ($e in $classic) { $null = Uninstall-ModEntry -Entry $e }
    if ($universal.Count -eq 0) {
        $null = Invoke-ModWinget -Arguments (@('install', '--id', 'Dell.CommandUpdate.Universal') + $wgArgs)
        $universal = @(Get-ModInstalledEntry -Regex $UniversalRegex)
        if ($universal.Count -eq 0) {
            Write-ModLog 'DCU Universal liess sich nicht installieren - klassisches DCU wird wiederhergestellt' 'WARN'
            $null = Invoke-ModWinget -Arguments (@('install', '--id', 'Dell.CommandUpdate') + $wgArgs)
        }
    }
    if ($Script:ModAppId -eq 'Dell.CommandUpdate') {
        # Sonst installiert WAU direkt danach wieder das klassische Paket
        Skip-ModUpdate 'Umstellung auf DCU Universal erledigt - klassisches Paket wird nicht mehr aktualisiert'
    }
}
Complete-ModPreCheck
