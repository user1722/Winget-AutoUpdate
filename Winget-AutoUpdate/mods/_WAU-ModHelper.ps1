# =====================================================================================
# _WAU-ModHelper.ps1 - gemeinsame Funktionen fuer die WAU-Mods
# =====================================================================================
# Jeder Mod laedt diese Datei per Dot-Sourcing (Block "Helfer laden" am Anfang des Mods).
# Windows PowerShell 5.1. Laeuft in drei Umgebungen:
#   - WAU (Winget-Upgrade.ps1, SYSTEM- oder Benutzerkontext)
#   - winget-install.ps1 (Intune-Installation, nutzt dieselben Mods)
#   - manuell zum Testen
#
# Update auslassen: Skip-ModUpdate "Grund"
#   - in WAU per 'continue': WAU springt zur naechsten App. Funktioniert im Original
#     (2.5.x, 2.6+) und im Fork mit try/catch um den -preinstall-Aufruf.
#   - Bestandene Pruefung: Complete-ModPreCheck setzt $LASTEXITCODE auf 0 (der Fork
#     bricht bei Exit-Code <> 0 ab).
#   - ausserhalb von WAU per 'exit 1': winget-install.ps1 bricht die Installation ab.
#   - Skip-ModUpdate NIE innerhalb einer eigenen Schleife im Mod aufrufen,
#     'continue' wuerde sonst diese Schleife treffen.
#
# Ausgaben nur ueber Write-ModLog. Nichts in die Pipeline schreiben: WAU 2.6 wertet
# die Pipeline-Ausgabe von -preinstall aus. Rueckgabewerte von Funktionen immer
# zuweisen ($null = ... bzw. $x = ...).
#
# Logs:   <WAU>\logs\mods.log (ausfuehrlich), Entscheidungen zusaetzlich in updates.log
#         als "-> MODSKIP <AppId>: ..." bzw. "-> MODWARN ..." / "-> MOD ..."
# Status: <WAU>\ModState\<AppId>.state.json  (vorher laufende Dienste/Tray-Programme)
#         Ordner nur fuer SYSTEM/Administratoren, siehe Region 'Statusordner'
#         <WAU>\ModState\<AppId>.defer.txt   (Beginn eines Aufschubs, fuer -MaxDeferDays)
# =====================================================================================

$Script:ModHelperVersion = '1.1.0'

#region Kontext
$Script:ModFile = [string]$MyInvocation.PSCommandPath
$Script:WAURoot = Split-Path -Path $PSScriptRoot -Parent
$Script:ModLogFile = Join-Path $Script:WAURoot 'logs\mods.log'
$Script:ModStateDir = Join-Path $Script:WAURoot 'ModState'
$Script:ModAppId = ''
$Script:ModType = ''

$modName = ''
if ($Script:ModFile) { $modName = [IO.Path]::GetFileName($Script:ModFile) }
$modMatch = [regex]::Match($modName, '^(?<id>.+)-(?<type>preinstall|upgrade|installed|install|notinstalled|preuninstall|uninstalled|uninstall)\.ps1$')
if ($modMatch.Success -and -not $modName.StartsWith('_')) {
    $Script:ModAppId = $modMatch.Groups['id'].Value
    $Script:ModType = $modMatch.Groups['type'].Value
}
elseif ($modName) {
    $Script:ModType = [IO.Path]::GetFileNameWithoutExtension($modName)
    # Globale Mods (_WAU-notinstalled.ps1) kennen die App nur ueber $app aus Update-App
    if ($app -and $app.Id) { $Script:ModAppId = [string]$app.Id }
}
#endregion

#region Logging
function Write-ModLog {
    param(
        [string]$Message,
        [ValidateSet('INFO', 'OK', 'SKIP', 'WARN')]
        [string]$Level = 'INFO',
        # Zeile zusaetzlich ins WAU-Log (updates.log); SKIP und WARN immer
        [switch]$Wau
    )
    $id = $Script:ModAppId
    if (-not $id) { $id = '-' }
    $line = '{0} [{1}] {2} {3}: {4}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $id, $Script:ModType, $Message

    try {
        $dir = Split-Path -Path $Script:ModLogFile -Parent
        if (-not (Test-Path -LiteralPath $dir)) { $null = New-Item -Path $dir -ItemType Directory -Force }
        if ((Test-Path -LiteralPath $Script:ModLogFile) -and (Get-Item -LiteralPath $Script:ModLogFile).Length -gt 2MB) {
            Move-Item -LiteralPath $Script:ModLogFile -Destination ($Script:ModLogFile + '.1') -Force
        }
        Add-Content -LiteralPath $Script:ModLogFile -Value $line -Encoding UTF8
    }
    catch { }

    $wauLog = Get-Command -Name 'Write-ToLog' -CommandType Function -ErrorAction SilentlyContinue
    if ($wauLog -and ($Wau -or $Level -in @('SKIP', 'WARN'))) {
        $tag = 'MOD'
        $color = 'Gray'
        if ($Level -eq 'SKIP') { $tag = 'MODSKIP'; $color = 'Yellow' }
        elseif ($Level -eq 'WARN') { $tag = 'MODWARN'; $color = 'Yellow' }
        elseif ($Level -eq 'OK') { $color = 'Green' }
        try { Write-ToLog ('-> {0} {1}: {2}' -f $tag, $id, $Message) $color } catch { Write-Host $line }
    }
    else {
        Write-Host $line
    }
}

function Format-ModProcess {
    param([object[]]$Process)
    return ((@($Process) | ForEach-Object { '{0}({1})' -f $_.Name, $_.Id }) -join ', ')
}
#endregion

#region Kontextpruefungen
function Test-ModAdmin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-ModInWAU {
    return (@(Get-PSCallStack | Where-Object { $_.Command -eq 'Update-App' }).Count -gt 0)
}

function Test-ModPendingReboot {
    # Dieselben Schluessel wie WAU (Test-PendingReboot)
    $keys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
    )
    foreach ($k in $keys) { if (Test-Path -LiteralPath $k) { return $true } }
    return $false
}

function Test-ModMsiBusy {
    # Laeuft gerade eine andere MSI-Installation? (sonst Exit 1618 im Update)
    $mutex = $null
    try {
        if ([System.Threading.Mutex]::TryOpenExisting('Global\_MSIExecute', [ref]$mutex)) {
            $mutex.Dispose()
            return $true
        }
    }
    catch [System.UnauthorizedAccessException] { return $true }
    catch { }
    return $false
}
#endregion

#region Aufschub / Abbruch
function Get-ModDeferFile { return (Join-Path $Script:ModStateDir ('{0}.defer.txt' -f $Script:ModAppId)) }

function Clear-ModDefer {
    $f = Get-ModDeferFile
    if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
}

function Skip-ModUpdate {
    param(
        [Parameter(Mandatory = $true)][string]$Reason,
        # >0: nach so vielen Tagen Aufschub wird das Update trotzdem ausgefuehrt
        [int]$MaxDeferDays = 0
    )
    if ($MaxDeferDays -gt 0 -and $Script:ModAppId) {
        $f = Get-ModDeferFile
        $first = $null
        $raw = Read-ModStateFile -Path $f
        if ($raw) {
            try { $first = [datetime]::Parse($raw.Trim(), [Globalization.CultureInfo]::InvariantCulture) } catch { $first = $null }
            # Datum in der Zukunft = unbrauchbar (sonst liesse sich ein Update endlos aufschieben)
            if ($first -and $first -gt (Get-Date).AddMinutes(5)) { $first = $null }
        }
        if (-not $first) {
            $first = Get-Date
            if (-not (Write-ModStateFile -Path $f -Value $first.ToString('o')) -and (Test-ModAdmin)) {
                # Ohne gespeicherten Beginn wuerde jeder Lauf neu aufschieben - lieber aktualisieren
                Write-ModLog ('Aufschub kann nicht gespeichert werden - Update laeuft trotz: {0}' -f $Reason) 'WARN'
                return
            }
        }
        if (((Get-Date) - $first).TotalDays -ge $MaxDeferDays) {
            Write-ModLog ("Aufschub seit {0:dd.MM.yyyy HH:mm} abgelaufen (max. {1} Tage) - Update laeuft trotz: {2}" -f $first, $MaxDeferDays, $Reason) 'WARN'
            return
        }
        $Reason = '{0} (aufgeschoben seit {1:dd.MM.yyyy}, nach {2} Tagen wird erzwungen)' -f $Reason, $first, $MaxDeferDays
    }
    Write-ModLog ('Update ausgelassen: {0}' -f $Reason) 'SKIP'
    if (Test-ModInWAU) { continue }
    exit 1
}

function Complete-ModPreCheck {
    # Am Ende eines -preinstall: alle Pruefungen bestanden
    Clear-ModDefer
    Write-ModLog 'Vorpruefung bestanden - Update darf laufen' 'OK' -Wau
    # Exit-Code ausdruecklich auf 0: Das angepasste Update-App (Fork) wertet $LASTEXITCODE
    # nach dem Mod aus. Ohne Ruecksetzen bliebe z. B. der Fehlercode eines vorher
    # gescheiterten winget-Aufrufs stehen und das Update wuerde faelschlich abgebrochen.
    $global:LASTEXITCODE = 0
}
#endregion

#region Installierte Software
function ConvertTo-ModVersion {
    param([AllowNull()][string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return [version]'0.0.0.0' }
    $m = [regex]::Match($Value, '\d+(?:\.\d+){1,3}')
    if (-not $m.Success) { return [version]'0.0.0.0' }
    $parts = @($m.Value.Split('.'))
    while ($parts.Count -lt 4) { $parts += '0' }
    try { return [version]($parts -join '.') } catch { return [version]'0.0.0.0' }
}

function Get-ModInstalledEntry {
    param(
        [string[]]$DisplayName,   # Platzhalter (-like)
        [string]$Regex            # alternativ/zusaetzlich: Regex auf DisplayName
    )
    $roots = @(
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'; Is64 = [Environment]::Is64BitOperatingSystem },
        @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'; Is64 = $false }
    )
    foreach ($root in $roots) {
        if (-not (Test-Path -LiteralPath $root.Path)) { continue }
        foreach ($key in @(Get-ChildItem -LiteralPath $root.Path -ErrorAction SilentlyContinue)) {
            $p = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction SilentlyContinue
            if (-not $p) { continue }
            $name = [string]$p.DisplayName
            if (-not $name) { continue }
            $hit = $false
            foreach ($pattern in @($DisplayName)) { if ($pattern -and $name -like $pattern) { $hit = $true; break } }
            if (-not $hit -and $Regex -and $name -match $Regex) { $hit = $true }
            if (-not $hit) { continue }

            $uninst = [string]$p.UninstallString
            $code = $null
            if ($key.PSChildName -match '^\{[0-9A-Fa-f-]{36}\}$' -and (([int]$p.WindowsInstaller -eq 1) -or $uninst -match '(?i)msiexec')) {
                $code = $key.PSChildName
            }
            elseif ($uninst -match '(?i)msiexec.*?(?<c>\{[0-9A-Fa-f-]{36}\})') {
                $code = $Matches['c']
            }
            $dir = ([string]$p.InstallLocation).Trim('" ')
            if (-not $dir) {
                foreach ($candidate in @([string]$p.DisplayIcon, $uninst)) {
                    $m = [regex]::Match($candidate, '(?i)"?(?<p>[A-Z]:\\[^"]+?\.exe)')
                    if ($m.Success -and $m.Groups['p'].Value -notmatch '(?i)\\(msiexec|rundll32)\.exe$') { $dir = Split-Path -Path $m.Groups['p'].Value -Parent; break }
                }
            }
            [pscustomobject]@{
                DisplayName          = $name
                DisplayVersion       = [string]$p.DisplayVersion
                Version              = ConvertTo-ModVersion ([string]$p.DisplayVersion)
                Publisher            = [string]$p.Publisher
                InstallLocation      = $dir
                UninstallString      = $uninst
                QuietUninstallString = [string]$p.QuietUninstallString
                ProductCode          = $code
                Is64                 = [bool]$root.Is64
                KeyPath              = $key.PSPath
            }
        }
    }
}

function Get-ModInstallDir {
    param([string[]]$DisplayName, [string]$Regex)
    # Zu allgemeine Ordner nie verwenden (sonst "laeuft" jedes Programm)
    $tooBroad = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, $env:windir, ($env:SystemDrive + '\')) |
        Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') }
    $dirs = @(Get-ModInstalledEntry -DisplayName $DisplayName -Regex $Regex | ForEach-Object { $_.InstallLocation } | Where-Object { $_ })
    foreach ($d in ($dirs | Select-Object -Unique)) {
        $t = $d.TrimEnd('\')
        if ($tooBroad -contains $t) { continue }
        if (Test-Path -LiteralPath $t -PathType Container) { $t }
    }
}
#endregion

#region Prozesse, Dienste, Verbindungen
function Test-ModPathUnder {
    param([string]$Path, [string]$Root)
    if (-not $Path -or -not $Root) { return $false }
    return $Path.StartsWith($Root.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)
}

function Get-ModProcess {
    param(
        [string[]]$Name,       # Prozessname ohne .exe, Platzhalter erlaubt
        [string[]]$Dir,        # Prozesse, deren Programmdatei unterhalb dieser Ordner liegt
        [string]$Match,        # Regex auf Programmpfad oder Kommandozeile
        [string[]]$Exclude     # diese Prozessnamen nie melden
    )
    foreach ($p in @(Get-CimInstance -ClassName Win32_Process -ErrorAction SilentlyContinue)) {
        $pname = [IO.Path]::GetFileNameWithoutExtension([string]$p.Name)
        $skip = $false
        foreach ($x in @($Exclude)) { if ($x -and $pname -like $x) { $skip = $true; break } }
        if ($skip) { continue }
        $path = [string]$p.ExecutablePath
        $cmd = [string]$p.CommandLine
        $hit = $false
        foreach ($n in @($Name)) { if ($n -and $pname -like $n) { $hit = $true; break } }
        if (-not $hit) { foreach ($d in @($Dir)) { if ($d -and (Test-ModPathUnder -Path $path -Root $d)) { $hit = $true; break } } }
        if (-not $hit -and $Match -and (($path -match $Match) -or ($cmd -match $Match))) { $hit = $true }
        if ($hit) {
            [pscustomobject]@{ Id = [int]$p.ProcessId; Name = [string]$p.Name; Path = $path; CommandLine = $cmd; SessionId = [int]$p.SessionId }
        }
    }
}

function Skip-ModIfRunning {
    # Haeufigster Fall: Update nur, wenn das Programm nicht geoeffnet ist
    param(
        [string]$What,                # Anzeigename fuer das Log
        [string[]]$DisplayName,       # Uninstall-Eintraege -> Installationsordner
        [string[]]$ProcessName,       # zusaetzlich bestimmte Prozessnamen
        [string[]]$ExcludeProcess,    # z. B. Hintergrunddienste, die das Update nicht stoeren
        [int]$MaxDeferDays = 0
    )
    $dirs = @()
    if ($DisplayName) { $dirs = @(Get-ModInstallDir -DisplayName $DisplayName) }
    $procs = @(Get-ModProcess -Name $ProcessName -Dir $dirs -Exclude $ExcludeProcess)
    if ($procs.Count -gt 0) {
        Skip-ModUpdate -Reason ('{0} laeuft noch: {1}' -f $What, (Format-ModProcess $procs)) -MaxDeferDays $MaxDeferDays
    }
}

function Get-ModListenPort {
    # TCP-Ports, auf denen die angegebenen Prozesse lauschen
    param([string[]]$ProcessName)
    $ids = @(Get-Process -Name $ProcessName -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    if ($ids.Count -eq 0) { return }
    @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue |
        Where-Object { $ids -contains $_.OwningProcess } |
        ForEach-Object { [int]$_.LocalPort }) | Select-Object -Unique
}

function Get-ModTcpClient {
    # Aufgebaute Verbindungen zu einem lokalen Server-Port (= Clients, die gerade arbeiten)
    param([int[]]$Port)
    foreach ($p in @($Port)) {
        foreach ($c in @(Get-NetTCPConnection -State Established -LocalPort $p -ErrorAction SilentlyContinue)) {
            [pscustomobject]@{ Port = $p; Remote = ('{0}:{1}' -f $c.RemoteAddress, $c.RemotePort) }
        }
    }
}

function Get-ModDllUser {
    # Prozesse, die eine DLL geladen haben (z. B. ODBC-/OLE-DB-Treiber)
    param([string[]]$Dll)
    $tasklist = Join-Path $env:windir 'System32\tasklist.exe'
    foreach ($d in @($Dll)) {
        $out = @(& $tasklist /m $d /fo csv /nh 2>$null)
        foreach ($l in $out) {
            if ([string]$l -match '^"(?<name>[^"]+)","(?<pid>\d+)"') {
                [pscustomobject]@{ Id = [int]$Matches['pid']; Name = $Matches['name']; Dll = $d }
            }
        }
    }
}

function Stop-ModProcess {
    param([object[]]$Process, [int]$TimeoutSec = 30)
    foreach ($p in @($Process)) { try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { } }
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while ((Get-Date) -lt $deadline) {
        $left = @(@($Process) | Where-Object { Get-Process -Id $_.Id -ErrorAction SilentlyContinue })
        if ($left.Count -eq 0) { return $true }
        Start-Sleep -Seconds 1
    }
    Write-ModLog ('Prozesse nach {0}s noch aktiv: {1}' -f $TimeoutSec, (Format-ModProcess $Process)) 'WARN'
    return $false
}

function Stop-ModService {
    param([string[]]$Name, [int]$TimeoutSec = 60)
    $ok = $true
    foreach ($s in @(Get-Service -Name $Name -ErrorAction SilentlyContinue)) {
        if ($s.Status -eq 'Stopped') { continue }
        try {
            Stop-Service -Name $s.Name -Force -ErrorAction Stop
            $s.WaitForStatus('Stopped', [TimeSpan]::FromSeconds($TimeoutSec))
            Write-ModLog ('Dienst gestoppt: {0}' -f $s.Name)
        }
        catch {
            Write-ModLog ('Dienst {0} liess sich nicht stoppen: {1}' -f $s.Name, $_.Exception.Message) 'WARN'
            $ok = $false
        }
    }
    return $ok
}

function Get-ModProcessOwnerSid {
    param([int]$Id)
    try {
        $cim = Get-CimInstance -ClassName Win32_Process -Filter ('ProcessId={0}' -f $Id) -ErrorAction Stop
        if (-not $cim) { return '' }
        $r = Invoke-CimMethod -InputObject $cim -MethodName GetOwnerSid -ErrorAction Stop
        return [string]$r.Sid
    }
    catch { return '' }
}

function Test-ModUserLoggedOn {
    # $true, wenn der Benutzer (SID) eine Sitzung mit explorer.exe hat
    param([string]$UserSid)
    if (-not $UserSid) { return $false }
    foreach ($p in @(Get-CimInstance -ClassName Win32_Process -Filter "Name='explorer.exe'" -ErrorAction SilentlyContinue)) {
        if ((Get-ModProcessOwnerSid -Id ([int]$p.ProcessId)) -eq $UserSid) { return $true }
    }
    return $false
}

function Test-ModTrustedProgramPath {
    # Nur Programme unter Program Files (Benutzer koennen dort nichts ablegen)
    param([string]$Path)
    if (-not $Path) { return $false }
    try { $full = [IO.Path]::GetFullPath($Path) } catch { return $false }
    if ($full -ne $Path) { return $false }
    foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramW6432)) {
        if ($root -and (Test-ModPathUnder -Path $full -Root $root)) { return $true }
    }
    return $false
}

function Start-ModAsUser {
    # Startet ein Programm (z. B. Tray-App nach dem Update) als der angemeldete Benutzer in
    # dessen Sitzung - mit dessen normalen Rechten, NICHT als SYSTEM.
    # Weg: einmalige geplante Aufgabe mit dem Benutzer als Prinzipal (nur wenn angemeldet,
    # ohne Erhoehung). Das Loeschen der Aufgabe beendet das gestartete Programm nicht.
    param([string]$Path, [string]$UserSid)
    if (-not (Test-ModTrustedProgramPath -Path $Path)) {
        Write-ModLog ('Nicht gestartet (nur Programme unter Program Files): {0}' -f $Path) 'WARN'
        return
    }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        Write-ModLog ('Nicht gestartet, Datei fehlt nach dem Update: {0}' -f $Path) 'WARN'
        return
    }
    $me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    if ($UserSid -and $me -eq $UserSid) {
        Start-Process -FilePath $Path -ErrorAction SilentlyContinue
        return
    }
    if (-not (Test-ModUserLoggedOn -UserSid $UserSid)) {
        Write-ModLog ('Benutzer nicht mehr angemeldet - {0} startet bei der naechsten Anmeldung' -f $Path)
        return
    }
    $taskPath = '\WAU\'
    $taskName = 'WAU-ModStart-{0}' -f ([guid]::NewGuid().ToString('N').Substring(0, 12))
    try {
        $action = New-ScheduledTaskAction -Execute $Path -WorkingDirectory (Split-Path -Path $Path -Parent)
        $principal = New-ScheduledTaskPrincipal -UserId $UserSid -LogonType Interactive -RunLevel Limited
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
        $null = Register-ScheduledTask -TaskName $taskName -TaskPath $taskPath -Action $action -Principal $principal -Settings $settings -Force -ErrorAction Stop
        Start-ScheduledTask -TaskName $taskName -TaskPath $taskPath -ErrorAction Stop
        $deadline = (Get-Date).AddSeconds(20)
        $started = $false
        do {
            Start-Sleep -Seconds 1
            $started = @(Get-CimInstance -ClassName Win32_Process -Filter ("Name='{0}'" -f ([IO.Path]::GetFileName($Path))) -ErrorAction SilentlyContinue |
                Where-Object { $_.ExecutablePath -eq $Path }).Count -gt 0
        } until ($started -or (Get-Date) -gt $deadline)
        if ($started) { Write-ModLog ('Als Benutzer wieder gestartet: {0}' -f $Path) }
        else { Write-ModLog ('Start als Benutzer nicht bestaetigt: {0}' -f $Path) 'WARN' }
    }
    catch { Write-ModLog ('Start als Benutzer fehlgeschlagen: {0}' -f $_.Exception.Message) 'WARN' }
    finally { Unregister-ScheduledTask -TaskName $taskName -TaskPath $taskPath -Confirm:$false -ErrorAction SilentlyContinue }
}
#endregion

#region Statusordner (abgesichert)
# <WAU>\ModState wird als SYSTEM gelesen. Unter ProgramData duerfen normale Benutzer
# standardmaessig Dateien und Unterordner anlegen. Deshalb:
#   - Ordner nur fuer SYSTEM und Administratoren (keine Vererbung, Besitzer Administratoren)
#   - ein fremder Ordner (anderer Besitzer oder Verknuepfung) wird beiseite gelegt, nicht benutzt
#   - Dateien werden nur gelesen, wenn ihr Besitzer SYSTEM oder Administratoren ist
#   - im Benutzerkontext (ohne Adminrechte) wird nichts geschrieben
$Script:ModTrustedSids = @('S-1-5-18', 'S-1-5-32-544')

function Get-ModOwnerSid {
    param([string]$Path)
    try { return [string](Get-Acl -LiteralPath $Path -ErrorAction Stop).GetOwner([Security.Principal.SecurityIdentifier]).Value }
    catch { return '' }
}

function Test-ModTrustedItem {
    param([string]$Path)
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if (-not $item) { return $false }
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { return $false }
    return ($Script:ModTrustedSids -contains (Get-ModOwnerSid -Path $Path))
}

function Protect-ModStateDir {
    # Besitzer Administratoren, keine Vererbung, Vollzugriff nur SYSTEM und Administratoren
    param([string]$Path)
    $acl = New-Object System.Security.AccessControl.DirectorySecurity
    $acl.SetOwner([Security.Principal.SecurityIdentifier]'S-1-5-32-544')
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($sid in $Script:ModTrustedSids) {
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule(([Security.Principal.SecurityIdentifier]$sid), 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl -ErrorAction Stop
}

function Initialize-ModStateDir {
    if (-not (Test-ModAdmin)) { return $false }
    $dir = $Script:ModStateDir
    try {
        if ((Test-Path -LiteralPath $dir) -and -not (Test-ModTrustedItem -Path $dir)) {
            $aside = '{0}.untrusted-{1:yyyyMMddHHmmss}-{2}' -f $dir, (Get-Date), ([guid]::NewGuid().ToString('N').Substring(0, 6))
            [IO.Directory]::Move($dir, $aside)
            Write-ModLog ('ModState-Ordner hatte fremden Besitzer und wurde beiseite gelegt: {0}' -f $aside) 'WARN' -Wau
        }
        if (-not (Test-Path -LiteralPath $dir)) { $null = New-Item -Path $dir -ItemType Directory -Force -ErrorAction Stop }
        Protect-ModStateDir -Path $dir
        return $true
    }
    catch {
        Write-ModLog ('ModState-Ordner nicht nutzbar: {0}' -f $_.Exception.Message) 'WARN'
        return $false
    }
}

function Read-ModStateFile {
    # Inhalt oder $null. Dateien mit fremdem Besitzer werden geloescht und ignoriert.
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    if (-not (Test-ModTrustedItem -Path (Split-Path -Path $Path -Parent)) -or -not (Test-ModTrustedItem -Path $Path)) {
        Write-ModLog ('Statusdatei ignoriert (fremder Besitzer): {0}' -f $Path) 'WARN' -Wau
        if (Test-ModAdmin) { Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue }
        return $null
    }
    try { return [string](Get-Content -LiteralPath $Path -Raw -ErrorAction Stop) } catch { return $null }
}

function Write-ModStateFile {
    param([string]$Path, [string]$Value)
    if (-not (Initialize-ModStateDir)) { return $false }
    try {
        if ((Test-Path -LiteralPath $Path) -and -not (Test-ModTrustedItem -Path $Path)) { Remove-Item -LiteralPath $Path -Force -ErrorAction Stop }
        Set-Content -LiteralPath $Path -Value $Value -Encoding UTF8 -ErrorAction Stop
        return $true
    }
    catch {
        Write-ModLog ('Statusdatei nicht geschrieben: {0}' -f $_.Exception.Message) 'WARN'
        return $false
    }
}
#endregion

#region Zustand sichern / wiederherstellen
function Get-ModStateFile {
    param([string]$AppId = $Script:ModAppId)
    return (Join-Path $Script:ModStateDir ('{0}.state.json' -f $AppId))
}

function Save-ModState {
    # Merkt sich laufende Dienste und offene Programme (Tray) samt Benutzer
    param([string[]]$Service, [string[]]$ProcessName)
    $svc = @()
    if ($Service) { $svc = @(Get-Service -Name $Service -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Running' } | ForEach-Object { $_.Name }) }
    $exe = @()
    if ($ProcessName) {
        $seen = @{}
        foreach ($p in @(Get-ModProcess -Name $ProcessName | Where-Object { $_.Path })) {
            $sid = Get-ModProcessOwnerSid -Id $p.Id
            # nur echte Benutzer (lokal/Domaene oder Entra ID), keine Dienstkonten
            if ($sid -notmatch '^S-1-(5-21|12-1)-') { continue }
            $key = '{0}|{1}' -f $p.Path, $sid
            if ($seen.ContainsKey($key)) { continue }
            $seen[$key] = $true
            $exe += [pscustomobject]@{ Path = $p.Path; UserSid = $sid }
        }
    }
    if ($svc.Count -eq 0 -and $exe.Count -eq 0) { return }
    $state = [pscustomobject]@{ AppId = $Script:ModAppId; Saved = (Get-Date).ToString('o'); Services = $svc; Processes = $exe }
    if (Write-ModStateFile -Path (Get-ModStateFile) -Value ($state | ConvertTo-Json -Depth 4)) {
        Write-ModLog ('Zustand gesichert - Dienste: {0}; Programme: {1}' -f ($svc -join ', '), (($exe | ForEach-Object { $_.Path }) -join ', '))
    }
}

function Restore-ModState {
    # Startet vorher laufende Dienste/Programme wieder. Ohne (vertrauenswuerdige) Statusdatei passiert nichts.
    param([string]$AppId = $Script:ModAppId)
    $file = Get-ModStateFile -AppId $AppId
    $raw = Read-ModStateFile -Path $file
    $state = $null
    if ($raw) { try { $state = $raw | ConvertFrom-Json } catch { $state = $null } }
    if ($state) {
        foreach ($name in @($state.Services)) {
            if (-not $name) { continue }
            $s = Get-Service -Name $name -ErrorAction SilentlyContinue
            if (-not $s) { Write-ModLog ('Dienst {0} existiert nicht mehr' -f $name) 'WARN'; continue }
            if ($s.Status -eq 'Running') { continue }
            try {
                Start-Service -Name $name -ErrorAction Stop
                $s.WaitForStatus('Running', [TimeSpan]::FromSeconds(90))
                Write-ModLog ('Dienst wieder gestartet: {0}' -f $name) 'OK' -Wau
            }
            catch { Write-ModLog ('Dienst {0} startet nicht: {1}' -f $name, $_.Exception.Message) 'WARN' }
        }
        foreach ($entry in @($state.Processes)) {
            if (-not $entry) { continue }
            # Statusdateien der Version 1.0.x enthielten nur den Pfad, ohne Benutzer
            if ($entry -is [string]) { $path = $entry; $sid = '' } else { $path = [string]$entry.Path; $sid = [string]$entry.UserSid }
            if (-not $path) { continue }
            $running = @(Get-CimInstance -ClassName Win32_Process -Filter ("Name='{0}'" -f ([IO.Path]::GetFileName($path))) -ErrorAction SilentlyContinue |
                Where-Object { $_.ExecutablePath -eq $path })
            if ($running.Count -gt 0) { continue }
            if (-not $sid) { Write-ModLog ('{0} startet bei der naechsten Anmeldung' -f $path); continue }
            Start-ModAsUser -Path $path -UserSid $sid
        }
    }
    if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }
}
#endregion

#region winget / Deinstallation
function Get-ModWinget {
    # In WAU und winget-install.ps1 gibt es bereits $Winget
    if ($Winget -and (Test-Path -LiteralPath $Winget)) { return [string]$Winget }
    $root = [Environment]::GetEnvironmentVariable('ProgramW6432')
    if (-not $root) { $root = $env:ProgramFiles }
    $items = @(Get-Item -Path (Join-Path $root 'WindowsApps\Microsoft.DesktopAppInstaller_*_8wekyb3d8bbwe\winget.exe') -ErrorAction SilentlyContinue |
        Sort-Object -Property @{ Expression = { $_.VersionInfo.FileVersionRaw } } -Descending)
    if ($items.Count -gt 0) { return $items[0].FullName }
    $cmd = Get-Command -Name 'winget.exe' -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function Invoke-ModProcess {
    # Startet ein Programm unsichtbar und wartet hoechstens TimeoutSec
    param([string]$FilePath, [string]$Arguments, [int]$TimeoutSec = 900)
    try {
        $sp = @{ FilePath = $FilePath; PassThru = $true; WindowStyle = 'Hidden'; ErrorAction = 'Stop' }
        if ($Arguments) { $sp.ArgumentList = $Arguments }
        $p = Start-Process @sp
        $null = $p.Handle
        if (-not $p.WaitForExit($TimeoutSec * 1000)) {
            try { $p.Kill() } catch { }
            Write-ModLog ('Abbruch nach {0}s: {1} {2}' -f $TimeoutSec, $FilePath, $Arguments) 'WARN'
            return -1
        }
        return [int]$p.ExitCode
    }
    catch {
        Write-ModLog ('Start fehlgeschlagen: {0} {1} - {2}' -f $FilePath, $Arguments, $_.Exception.Message) 'WARN'
        return -2
    }
}

function Invoke-ModWinget {
    param([string[]]$Arguments, [int]$TimeoutSec = 1200)
    $wg = Get-ModWinget
    if (-not $wg) { Write-ModLog 'winget nicht gefunden' 'WARN'; return -2 }
    $argLine = ($Arguments | ForEach-Object { if ($_ -match '\s') { '"{0}"' -f $_ } else { $_ } }) -join ' '
    Write-ModLog ('winget {0}' -f $argLine)
    $stamp = [guid]::NewGuid().ToString('N')
    $out = Join-Path $env:TEMP ('modwg_{0}.out' -f $stamp)
    $err = Join-Path $env:TEMP ('modwg_{0}.err' -f $stamp)
    $code = -2
    try {
        $p = Start-Process -FilePath $wg -ArgumentList $argLine -NoNewWindow -PassThru -RedirectStandardOutput $out -RedirectStandardError $err -ErrorAction Stop
        $null = $p.Handle
        if ($p.WaitForExit($TimeoutSec * 1000)) { $p.WaitForExit(); $code = [int]$p.ExitCode }
        else { try { $p.Kill() } catch { }; $code = -1 }
    }
    catch { Write-ModLog ('winget-Start fehlgeschlagen: {0}' -f $_.Exception.Message) 'WARN' }
    $lines = @()
    foreach ($f in @($out, $err)) {
        if (Test-Path -LiteralPath $f) {
            $lines += @(Get-Content -LiteralPath $f -Encoding UTF8 -ErrorAction SilentlyContinue)
            Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
        }
    }
    $lines = @($lines | ForEach-Object { ([string]$_ -replace '[\u2580-\u259F]', '').Trim() } |
        Where-Object { $_ -and $_ -notmatch '^[-\\|/]+$' -and $_ -notmatch '^\d+(\.\d+)?\s*(B|KB|MB|GB)\s*/' -and $_ -notmatch '^\d{1,3}\s*%$' })
    foreach ($l in ($lines | Select-Object -Last 6)) { Write-ModLog ('  {0}' -f $l) }
    Write-ModLog ('winget ExitCode {0} (0x{1:X8})' -f $code, $code)
    return $code
}

function Uninstall-ModEntry {
    # Stille Deinstallation eines Uninstall-Eintrags. Startet NIE einen interaktiven Uninstaller.
    param([Parameter(Mandatory = $true)]$Entry, [int]$TimeoutSec = 900)
    Write-ModLog ('Deinstalliere {0} {1}' -f $Entry.DisplayName, $Entry.DisplayVersion)
    $code = $null
    if ($Entry.ProductCode) {
        $code = Invoke-ModProcess -FilePath (Join-Path $env:windir 'System32\msiexec.exe') -Arguments ('/x {0} /qn /norestart REBOOT=ReallySuppress' -f $Entry.ProductCode) -TimeoutSec $TimeoutSec
    }
    else {
        $cmd = $Entry.QuietUninstallString
        $extra = ''
        if (-not $cmd) {
            $cmd = $Entry.UninstallString
            $exePath = ([regex]::Match([string]$cmd, '(?i)^\s*"?(?<e>[^"]+?\.exe)')).Groups['e'].Value
            if ($cmd -match '(?i)/uninstall') { $extra = '/quiet /norestart' }                      # WiX-Burn-Bundle
            elseif ($exePath -and (Test-Path -LiteralPath $exePath) -and (Select-String -LiteralPath $exePath -Pattern 'Nullsoft' -SimpleMatch -Quiet)) { $extra = '/S' }
            elseif ($exePath -and (Test-Path -LiteralPath $exePath) -and (Select-String -LiteralPath $exePath -Pattern 'Inno Setup' -SimpleMatch -Quiet)) { $extra = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' }
            else {
                Write-ModLog ('Kein stiller Deinstallationsweg fuer {0} bekannt - nicht deinstalliert' -f $Entry.DisplayName) 'WARN'
                return $false
            }
        }
        $m = [regex]::Match([string]$cmd, '^\s*"(?<exe>[^"]+)"\s*(?<args>.*)$')
        if (-not $m.Success) { $m = [regex]::Match([string]$cmd, '^\s*(?<exe>\S+\.exe)\s*(?<args>.*)$') }
        if (-not $m.Success) { Write-ModLog ('Uninstall-Befehl nicht lesbar: {0}' -f $cmd) 'WARN'; return $false }
        $arguments = ('{0} {1}' -f $m.Groups['args'].Value, $extra).Trim()
        $code = Invoke-ModProcess -FilePath $m.Groups['exe'].Value -Arguments $arguments -TimeoutSec $TimeoutSec
    }
    # NSIS-Uninstaller kehren sofort zurueck -> kurz auf den Registry-Eintrag warten
    for ($i = 0; $i -lt 30; $i++) {
        if (-not (Test-Path -LiteralPath $Entry.KeyPath)) { break }
        Start-Sleep -Seconds 2
    }
    $gone = -not (Test-Path -LiteralPath $Entry.KeyPath)
    if ($gone) { Write-ModLog ('Entfernt: {0} {1} (Exit {2})' -f $Entry.DisplayName, $Entry.DisplayVersion, $code) }
    else { Write-ModLog ('Noch vorhanden nach Deinstallation: {0} {1} (Exit {2})' -f $Entry.DisplayName, $Entry.DisplayVersion, $code) 'WARN' }
    return $gone
}

function Invoke-ModSideBySideCleanup {
    # Fuer Software, die neue Versionen NEBEN alte installiert (VC++ 2005-2013, Ghostscript):
    # erst die neueste Version sicherstellen, DANACH aeltere Eintraege entfernen.
    # So ist nie keine Version installiert (anders als "erst alles deinstallieren").
    param(
        [Parameter(Mandatory = $true)][string]$Regex,
        [string]$WingetId,          # leer = nichts nachinstallieren, nur aufraeumen
        [string]$TargetVersion,
        [string[]]$WingetExtraArgs
    )
    $entries = @(Get-ModInstalledEntry -Regex $Regex)
    if ($entries.Count -le 1) { return }
    Write-ModLog ('{0} Versionen nebeneinander installiert: {1}' -f $entries.Count, ((@($entries) | ForEach-Object { $_.DisplayVersion }) -join ', '))

    $target = $null
    if ($TargetVersion) { $target = ConvertTo-ModVersion $TargetVersion }
    $highest = @($entries | Sort-Object -Property Version -Descending)[0]
    if ($WingetId -and (-not $target -or $highest.Version -lt $target)) {
        $wgArgs = @('install', '--id', $WingetId, '--exact', '--source', 'winget', '--silent',
            '--accept-source-agreements', '--accept-package-agreements', '--disable-interactivity') + @($WingetExtraArgs | Where-Object { $_ })
        $null = Invoke-ModWinget -Arguments $wgArgs
        $entries = @(Get-ModInstalledEntry -Regex $Regex)
        $highest = @($entries | Sort-Object -Property Version -Descending)[0]
        if ($target -and $highest.Version -lt $target) {
            Write-ModLog ('Neueste Version {0} nicht installiert (hoechste: {1}) - alte Versionen bleiben erhalten' -f $TargetVersion, $highest.DisplayVersion) 'WARN'
            return
        }
    }
    foreach ($e in $entries) {
        if ($e.KeyPath -eq $highest.KeyPath) { continue }
        if ($e.Version -ge $highest.Version) { continue }
        $null = Uninstall-ModEntry -Entry $e
    }
}
#endregion
