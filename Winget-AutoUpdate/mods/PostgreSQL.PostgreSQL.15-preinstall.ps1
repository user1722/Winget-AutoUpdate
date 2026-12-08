# PostgreSQL.PostgreSQL.15-preinstall.ps1
# PostgreSQL wird nur aktualisiert, wenn die Datenbank gerade nicht gebraucht wird:
#   - REMIRA POS / FUTURA (inkl. Java-Prozesse) laeuft nicht
#   - keine aufgebaute Verbindung auf den PostgreSQL-Port (Clients arbeiten gerade)
#   - kein ausstehender Neustart, keine andere MSI-Installation, Lauf als SYSTEM/Admin
# Vorher laufende PostgreSQL-Dienste werden nach dem Update wieder gestartet
# (-installed, bei Fehlschlag _WAU-notinstalled.ps1, zuletzt _WAU-mods-postsys.ps1).
#
# Hinweis: Die alte Fassung beendete sich mit 'exit 101'. WAU 2.5 wertet das nicht aus,
# das Update lief trotzdem. Jetzt bricht Skip-ModUpdate das Update wirklich ab.

# --- Einstellungen -----------------------------------------------------------------
$PosProcessNames = @('REMIRA*', 'FUTURA*')      # Prozessnamen ohne .exe
$PosIgnoreNames  = @('REMIRAUpdater*')          # stoeren das Update nicht
$PosPathPattern  = '(?i)remira|futura'          # Regex auf Programmpfad/Kommandozeile
$JavaNames       = @('java', 'javaw')
$BlockAnyJava    = $true                        # wie bisher: jede laufende Java-Instanz blockiert
$DefaultPort     = 5432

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

$pos = @(Get-ModProcess -Name $PosProcessNames -Match $PosPathPattern -Exclude (@($PosIgnoreNames) + @($JavaNames)))
$java = @(Get-ModProcess -Name $JavaNames)
if (-not $BlockAnyJava) {
    $java = @($java | Where-Object { ($_.Path -match $PosPathPattern) -or ($_.CommandLine -match $PosPathPattern) })
}
$blocking = @($pos) + @($java)
if ($blocking.Count -gt 0) {
    Skip-ModUpdate ('Kasse/Warenwirtschaft laeuft: {0}' -f (Format-ModProcess $blocking))
}

$ports = @(Get-ModListenPort -ProcessName 'postgres')
if ($ports.Count -eq 0) { $ports = @($DefaultPort) }
$clients = @(Get-ModTcpClient -Port $ports)
if ($clients.Count -gt 0) {
    Skip-ModUpdate ('{0} aktive Datenbankverbindung(en) auf Port {1}' -f $clients.Count, ($ports -join ','))
}

Save-ModState -Service 'postgresql*'
Complete-ModPreCheck
