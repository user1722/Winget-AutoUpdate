# WAU-Mods

Alle Mods laden den gemeinsamen Helfer `_WAU-ModHelper.ps1` (gleicher Ordner).
Die Datei muss mit im Repo liegen. Fehlt sie, lassen die `-preinstall`-Mods das
Update sicherheitshalber aus.

## Wie ein Mod ein Update verhindert

Der Helfer bricht mit `Skip-ModUpdate "Grund"` ab:

- in WAU per `continue`: WAU macht mit der naechsten App weiter. Das wirkt im
  Original (2.5.x, 2.6+) und in diesem Fork: `continue` geht auch durch das
  try/catch, das hier in `functions/Update-App.ps1` um den `-preinstall`-Aufruf liegt.
- in `winget-install.ps1` (Intune) per `exit 1`: die Installation wird abgebrochen

Bestandene Pruefung: `Complete-ModPreCheck` am Ende jedes `-preinstall`. Es setzt
`$LASTEXITCODE` auf 0. Wichtig fuer diesen Fork: `Update-App.ps1` wertet nach dem
Mod `$LASTEXITCODE` aus (101 = Programm laeuft, 450 = Neustart noetig, sonst Fehler).
Ohne das Zuruecksetzen bliebe z. B. der Fehlercode eines vorher gescheiterten
winget-Aufrufs stehen, und das Update wuerde faelschlich abgebrochen.

`Skip-ModUpdate` nie innerhalb einer eigenen Schleife im Mod aufrufen.
Ausgaben nur ueber `Write-ModLog`, nichts in die Pipeline schreiben.

## Grundprinzipien

- Programm offen -> Update auslassen, beim naechsten WAU-Lauf erneut versuchen
- nie erst deinstallieren und dann hoffen: erst neue Version, dann alte entfernen
- jede Wartezeit mit Zeitlimit, nie einen Uninstaller ohne Stillschalter starten
- gestoppte Dienste/Tray-Programme werden wieder gestartet
  (`-installed`, bei Fehlschlag `_WAU-notinstalled.ps1`, zuletzt `_WAU-mods-postsys.ps1`)
- Sicherheitsupdates (TeamViewer) hoechstens 1 Tag aufschieben (`-MaxDeferDays`)

## Neuen Mod anlegen (haeufigster Fall: "nur wenn nicht geoeffnet")

Eine vorhandene Datei kopieren, z. B. `DominikReichl.KeePass-preinstall.ps1`, als
`<WingetId>-preinstall.ps1` speichern und die Einstellungen oben anpassen:

```powershell
$What           = 'Programmname fuers Log'
$DisplayName    = @('Name im Uninstall-Eintrag*')   # -> Installationsordner
$ProcessName    = @('prozess')                      # optional, ohne .exe
$ExcludeProcess = @()                               # Hintergrunddienste, die nicht stoeren
```

Der GitHub-Download in `Winget-Upgrade.ps1` laedt nur diese Endungen:
`-install`, `-preinstall`, `-installed`, `-override`, `-preuninstall`,
`-uninstall`, `-uninstalled`, `-upgrade` (.ps1/.txt) sowie `_WAU-*.ps1`.
`-notinstalled.ps1` und `-custom.txt` werden NICHT verteilt.

## Installer-Parameter pro App (`-override.txt`, `-custom.txt`, `-arguments.txt`)

Gelten fuer WAU-Updates und (ab WAU 2.20.0) auch fuer Installationen ueber `winget-install.ps1`
(dort zuerst `.\mods` im Intune-Paket, dann der WAU-Mods-Ordner). Vorrang: override > custom > arguments.

| Datei | Wirkung |
|---|---|
| `<AppId>-override.txt` | ersetzt die Installer-Parameter komplett (winget `--override`, ohne `-h`) |
| `<AppId>-custom.txt` | haengt Parameter an die Standard-Parameter an (winget `--custom`) |
| `<AppId>-arguments.txt` | zusaetzliche **winget**-Parameter, z. B. `--architecture x64`, `--scope machine`, `--locale de-DE` |

`-arguments.txt`: eine oder mehrere Zeilen, Zeilen mit `#` werden ignoriert, Werte mit Leerzeichen in "..." setzen.

### Version festhalten (Pin)

`<AppId>-arguments.txt` mit `--version 1.2.3` (oder `-v 1.2.3`):
- installiert aelter -> Update genau auf 1.2.3, nicht auf die neueste Version
- installiert = 1.2.3 -> App wird uebersprungen
- installiert neuer als 1.2.3 -> App wird uebersprungen (es wird **nicht** heruntergestuft)
- ein `-override.txt` oder `-custom.txt` derselben App hat Vorrang, dann gilt der Pin nicht

Beispiel `Java.Beispiel-arguments.txt`:

    # FUTURA braucht diese Version - Pin bis Freigabe der neuen Version
    --version 17.0.12

## Logs und Status auf dem Client

- `C:\ProgramData\Winget-AutoUpdate\logs\mods.log` - ausfuehrlich
- `updates.log` - je Entscheidung eine Zeile: `-> MODSKIP <Id>: ...`, `-> MODWARN ...`, `-> MOD ...`
- `C:\ProgramData\Winget-AutoUpdate\ModState\` - gemerkte Dienste/Programme, Aufschub-Beginn,
  Sicherung der `ultravnc.ini` (nur waehrend eines UltraVNC-Updates)

## Sicherheit (Helfer ab 1.1.0)

Die Mods laufen als SYSTEM. Unter `C:\ProgramData` duerfen normale Benutzer
standardmaessig Dateien und Ordner anlegen, deshalb:

- `ModState` ist nur fuer SYSTEM und Administratoren zugreifbar. Ein Ordner mit fremdem
  Besitzer (z. B. von einem Benutzer vorab angelegt) wird beiseite gelegt
  (`ModState.untrusted-*`, Meldung `MODWARN`), Dateien mit fremdem Besitzer werden ignoriert.
- Tray-Programme (Greenshot, PDF24) werden nach dem Update **als der angemeldete Benutzer**
  mit dessen normalen Rechten neu gestartet (einmalige geplante Aufgabe unter `\WAU\`,
  danach geloescht), nur aus `Program Files`. Bis 1.0.x lief das ueber ServiceUI.exe:
  damit liefen die Programme als SYSTEM auf dem Benutzer-Desktop.
- Ein Aufschub mit Datum in der Zukunft wird ignoriert (kein Endlos-Aufschub).
- Der Mods-Ordner wird bei jedem Lauf mit GitHub abgeglichen: lokal veraenderte Mods werden
  durch die GitHub-Fassung ersetzt (Meldung im Log), Mods, die es auf GitHub nicht gibt, geloescht.
  Eigene Mods also immer ueber GitHub verteilen, nicht lokal ablegen.
  Laesst sich der Aufschub nicht speichern, laeuft das Update.

## UltraVNC

`uvncbvba.UltraVNC-preinstall.ps1` sichert vor dem Update `ultravnc.ini` und merkt sich
den Dienst `uvnc_service`. `-installed` spielt die ini zurueck, falls das Setup sie
ersetzt hat, registriert den Dienst neu (`winvnc.exe -install`), falls er fehlt, und
startet ihn wieder. Eine laufende VNC-Verbindung wird beim Update getrennt; soll das
Update dann warten: `$SkipWhileConnected = $true` (hoechstens 1 Tag).

Download-Fehler `0x80072EFF` (Verbindung zurueckgesetzt) liegt nicht am Mod, sondern
am Weg zu uvnc.eu - mit `Test-UltraVNCDownload.ps1` (Live Response) eingrenzen.

## PowerShell 7

Ab PowerShell 7.7 liefert Microsoft nur noch MSIX; 7.6 (LTS) gibt es weiter als MSI.
winget kann eine MSI-Installation nicht auf MSIX umstellen ("install technology is
different"), und als SYSTEM scheitert MSIX mit `0x80070057`.

`Microsoft.PowerShell-preinstall.ps1` (nur bei einer MSI-Installation):
- Angebot einer anderen Linie (7.7 und neuer, nur MSIX) -> ausgelassen (`MODSKIP`)
- gibt es einen neueren Patch der installierten Linie (z. B. 7.6.12), wird er als MSI
  eingespielt: `winget upgrade --id Microsoft.PowerShell --version <7.6.x> --installer-type wix`
- laeuft `pwsh.exe`, wartet das Update hoechstens 3 Tage (`$MaxDeferDays`)
- aeltere MSI-Installationen (7.4/7.5, Support-Ende 10.11.2026) werden auf 7.6 gehoben
- `$MsiLine` im Mod legt die MSI-Linie fest (Standard `7.6`)
- MSIX-Installationen und Erstinstallationen (`winget-install.ps1`) bleiben unberuehrt

7.6 (LTS) hat Support bis 14.11.2028. Fuer einen Wechsel auf MSIX muss
das MSI deinstalliert und MSIX pro Rechner bereitgestellt werden (Intune).

## Versionen des Helfers

- 1.1.0 ModState abgesichert, Tray-Neustart als Benutzer statt ServiceUI/SYSTEM, Aufschub gehaertet
- 1.0.1 `Complete-ModPreCheck` setzt `$LASTEXITCODE = 0` (Fork wertet den Exit-Code aus)
- 1.0.0 erste Fassung
