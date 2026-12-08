# geeksoftwareGmbH.PDF24Creator-preinstall.ps1
# - PDF24-Prozesse beenden (Tray), vorher merken - -installed startet den Tray wieder
# - Alt-Installationen (32-Bit bzw. unter ProgramData) einmalig entfernen und PDF24 neu
#   installieren. Die alte Fassung deinstallierte PDF24 bei JEDEM Update komplett
#   (auch die normale 64-Bit-Installation) - schlug die Neuinstallation fehl, fehlte der
#   PDF24-Drucker.

# --- Einstellungen -----------------------------------------------------------------
$PdfProcess = @('pdf24', 'pdf24-*')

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
if (Test-ModPendingReboot) { Skip-ModUpdate 'Neustart ausstehend - Update wuerde nur halb installiert' }
if (Test-ModMsiBusy) { Skip-ModUpdate 'eine andere Installation laeuft gerade (sonst Exit 1618)' }

Save-ModState -ProcessName 'pdf24'
$procs = @(Get-ModProcess -Name $PdfProcess)
if ($procs.Count -gt 0) { $null = Stop-ModProcess -Process $procs -TimeoutSec 30 }

$legacy = @(Get-ModInstalledEntry -DisplayName 'PDF24*' | Where-Object {
        (-not $_.Is64) -or ($_.InstallLocation -and $_.InstallLocation -like ($env:ProgramData + '*'))
    })
if ($legacy.Count -gt 0) {
    Write-ModLog ('Alt-Installation gefunden ({0}) - Neuinstallation' -f (($legacy | ForEach-Object { $_.InstallLocation }) -join ', ')) -Wau
    foreach ($e in $legacy) { $null = Uninstall-ModEntry -Entry $e }
    $null = Invoke-ModWinget -Arguments @('install', '--id', 'geeksoftwareGmbH.PDF24Creator', '--exact', '--source', 'winget',
        '--silent', '--accept-source-agreements', '--accept-package-agreements', '--disable-interactivity')
    if (@(Get-ModInstalledEntry -DisplayName 'PDF24*').Count -eq 0) {
        Write-ModLog 'PDF24 nach der Neuinstallation nicht gefunden - WAU versucht die Installation gleich erneut' 'WARN'
    }
}
Complete-ModPreCheck
