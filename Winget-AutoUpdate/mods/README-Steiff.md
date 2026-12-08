# WAU-Mods (Steiff)

Alle Mods laden den gemeinsamen Helfer `_WAU-ModHelper.ps1` (gleicher Ordner).
Die Datei muss mit im Repo liegen. Fehlt sie, lassen die `-preinstall`-Mods das
Update sicherheitshalber aus.

## Wie ein Mod ein Update verhindert

WAU 2.5 wertet Rueckgabewert und Exit-Code von `-preinstall` **nicht** aus
(`exit 101` o. ae. hielt das Update nie auf). Der Helfer bricht deshalb mit
`Skip-ModUpdate "Grund"` ab:

- in WAU 2.5.x und 2.6.x per `continue`: WAU macht mit der naechsten App weiter
- in `winget-install.ps1` (Intune) per `exit 1`: die Installation wird abgebrochen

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

## Logs und Status auf dem Client

- `C:\ProgramData\Winget-AutoUpdate\logs\mods.log` - ausfuehrlich
- `updates.log` - je Entscheidung eine Zeile: `-> MODSKIP <Id>: ...`, `-> MODWARN ...`, `-> MOD ...`
- `C:\ProgramData\Winget-AutoUpdate\ModState\` - gemerkte Dienste/Programme und Aufschub-Beginn
