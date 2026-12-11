#Function to check if a directory is secured.
#Security: Some directories must be protected (Users could create scripts of their own - then they'll run in System Context)!
#ST wird benoetigt fuer manuellen install
#ST Sicherheit (Dezember 2026):
#  Invoke-DirProtect   sperrt einen Ordner: Besitzer Administratoren, keine Vererbung,
#                      SYSTEM/Administratoren Vollzugriff, Benutzer nur Lesen/Ausfuehren
#  Test-DirProtect     prueft genau das
#  Protect-WAUTree     prueft den GANZEN WAU-Baum: Verknuepfungen, Besitzer, eigene Rechte,
#                      fremde Dateien (-> Quarantaene). Vom Installer (vor dem Anlegen der
#                      SYSTEM-Aufgaben) und bei jedem SYSTEM-Lauf (Invoke-WAUSelfProtect) genutzt.
#  Invoke-WAUSelfProtect  Aufruf aus Winget-Upgrade.ps1; noetig, weil Server per Auto-Update
#                      (WAU.zip) aktualisiert werden - dabei laeuft der Installer nicht.
#  logs-Ordner         eigener gesperrter Ordner (nur SYSTEM/Administratoren schreiben, Benutzer
#                      lesen). Korrekturen an Logdateien werden zu EINER Logzeile zusammengefasst.

function Invoke-DirProtect ($ModsPath) {
    try {
        $directory = Get-Item -LiteralPath $ModsPath -Force -ErrorAction Stop
        if (-not $directory.PSIsContainer -or ($directory.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) { return $false }

        $acl = New-Object System.Security.AccessControl.DirectorySecurity
        $acl.SetOwner((New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')))
        $acl.SetAccessRuleProtection($true, $false)
        $rules = @(
            @('S-1-5-18', 'FullControl'),
            @('S-1-5-32-544', 'FullControl'),
            @('S-1-5-32-545', 'ReadAndExecute'),
            @('S-1-5-11', 'ReadAndExecute')
        )
        foreach ($r in $rules) {
            $rule = New-Object System.Security.AccessControl.FileSystemAccessRule(
                (New-Object System.Security.Principal.SecurityIdentifier($r[0])), $r[1], 'ContainerInherit,ObjectInherit', 'None', 'Allow')
            $acl.AddAccessRule($rule)
        }
        Set-Acl -LiteralPath $directory.FullName -AclObject $acl -ErrorAction Stop
        return $True
    }
    catch {
        return $false
    }
}

function Get-WAUReparsePoints ($Path) {
    #Listet Verknuepfungen (Junction/Symlink) im Ordner, ohne ihnen zu folgen
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return }
    $stack = New-Object System.Collections.Stack
    $stack.Push([string]$Path)
    while ($stack.Count -gt 0) {
        $dir = [string]$stack.Pop()
        foreach ($e in @([System.IO.Directory]::GetFileSystemEntries($dir))) {
            $attr = [System.IO.File]::GetAttributes($e)
            if ($attr -band [System.IO.FileAttributes]::ReparsePoint) { $e }
            elseif ($attr -band [System.IO.FileAttributes]::Directory) { $stack.Push($e) }
        }
    }
}

function Remove-WAUReparsePoints ($Path) {
    #Verknuepfungen entfernen, BEVOR rekursiv geloescht wird: Remove-Item -Recurse folgt in
    #Windows PowerShell 5.1 Verknuepfungen und loescht dann im Ziel - mit SYSTEM-Rechten.
    foreach ($e in @(Get-WAUReparsePoints $Path)) {
        if ([System.IO.File]::GetAttributes($e) -band [System.IO.FileAttributes]::Directory) { [System.IO.Directory]::Delete($e) }
        else { [System.IO.File]::Delete($e) }
    }
}

function Get-WAUTrustedSids {
    #SYSTEM, Administratoren, TrustedInstaller
    return @('S-1-5-18', 'S-1-5-32-544', 'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464')
}

function Test-DirProtect ($Path) {
    #$true: keine Vererbung, Besitzer SYSTEM/Administratoren, kein Schreib-/Loesch-/Rechte-Recht fuer Nicht-Admins
    try {
        $acl = Get-Acl -LiteralPath $Path -ErrorAction Stop
        if (-not $acl.AreAccessRulesProtected) { return $false }
        if (@('S-1-5-18', 'S-1-5-32-544') -notcontains $acl.GetOwner([System.Security.Principal.SecurityIdentifier]).Value) { return $false }
        return (-not (Test-WAUUserWritable $Path))
    }
    catch { return $false }
}

function Test-WAUUserWritable {
    #$true, wenn ein Nicht-Admin schreiben, loeschen oder Rechte aendern darf (-Explicit: nur eigene Regeln)
    param([string]$Path, [switch]$Explicit)
    try { $acl = Get-Acl -LiteralPath $Path -ErrorAction Stop } catch { return $false }
    $trusted = Get-WAUTrustedSids
    $mask = [System.Security.AccessControl.FileSystemRights]'WriteData, AppendData, WriteExtendedAttributes, WriteAttributes, Delete, DeleteSubdirectoriesAndFiles, ChangePermissions, TakeOwnership'
    foreach ($r in $acl.GetAccessRules($true, (-not $Explicit), [System.Security.Principal.SecurityIdentifier])) {
        if ($r.AccessControlType -ne 'Allow' -or $trusted -contains $r.IdentityReference.Value) { continue }
        if (($r.FileSystemRights -band $mask) -ne 0) { return $true }
    }
    return $false
}

function Get-WAUOwnerSid ($Path) {
    try { return [string](Get-Acl -LiteralPath $Path -ErrorAction Stop).GetOwner([System.Security.Principal.SecurityIdentifier]).Value }
    catch { return '' }
}

function Get-WAUAccountName ($Sid) {
    try { return (New-Object System.Security.Principal.SecurityIdentifier($Sid)).Translate([System.Security.Principal.NTAccount]).Value }
    catch { return $Sid }
}

function Get-WAUAdminSids {
    #Vertrauenswuerdige Besitzer + direkte Mitglieder der lokalen Administratoren
    $sids = @(Get-WAUTrustedSids)
    try {
        $sids += @(Get-LocalGroupMember -SID 'S-1-5-32-544' -ErrorAction Stop | ForEach-Object { $_.SID.Value })
    }
    catch {
        try {
            $name = (New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')).Translate([System.Security.Principal.NTAccount]).Value.Split('\')[-1]
            $group = [ADSI]("WinNT://./{0},group" -f $name)
            foreach ($m in @($group.psbase.Invoke('Members'))) {
                $bytes = $m.GetType().InvokeMember('objectSid', 'GetProperty', $null, $m, $null)
                if ($bytes) { $sids += (New-Object System.Security.Principal.SecurityIdentifier($bytes, 0)).Value }
            }
        }
        catch { }
    }
    return @($sids | Select-Object -Unique)
}

function Get-WAUKnownItems {
    #Dateien aus dem Installationspaket (auch frueherer Versionen). Gehoert so eine Datei einem
    #Nicht-Admin (z. B. manuelle Installation durch einen Domaenen-Admin), wird nur der Besitz
    #uebernommen. Unbekannte Dateien mit fremdem Besitzer kommen in die Quarantaene.
    return @{
        Dirs      = @('config', 'functions', 'icons', 'locale', 'logs', 'mods', 'ModState')
        RootFiles = @('Info.txt', 'Invisible.vbs', 'Uninstall.bat', 'User-Run.ps1', 'Version.txt', 'WAU-Installer-GUI.ps1',
            'WAU-Notify.ps1', 'WAU-Policies.ps1', 'WAU-Uninstall.bat', 'WAU-Uninstall.ps1', 'WAU-UpdateNow.ps1', 'WAU-UpdatePrompt.ps1',
            'Winget-Install.ps1', 'Winget-Notify.ps1', 'Winget-Upgrade.ps1', 'included_apps.txt', 'excluded_apps.txt')
        Functions = @('Add-ScopeMachine.ps1', 'Add-Shortcut.ps1', 'Compare-SemVer.ps1', 'Confirm-Installation.ps1',
            'ConvertTo-WingetArgumentArray.ps1', 'Get-AZCopy.ps1', 'Get-AppInfo.ps1', 'Get-AvailableWinGetVersion.ps1', 'Get-ExcludedApps.ps1',
            'Get-IncludedApps.ps1', 'Get-NotifLocal.ps1', 'Get-NotifLocale.ps1', 'Get-Policies.ps1', 'Get-StoreApps.ps1', 'Get-UpdateDeadlines.ps1',
            'Get-WAUAvailableVersion.ps1', 'Get-WAUConfig.ps1', 'Get-WAUCurrentVersion.ps1', 'Get-WAUUpdateStatus.ps1', 'Get-WinGetAvailableVersion.ps1',
            'Get-WingetCmd.ps1', 'Get-WingetOutdated.ps1', 'Get-WingetOutdatedApps.ps1', 'Get-WingetSystemApps.ps1', 'Install-Prerequisites.ps1',
            'Invoke-DirProtect.ps1', 'Invoke-LogRotation.ps1', 'Invoke-ModsProtect.ps1', 'Invoke-PostUpdateActions.ps1', 'New-WAUSecureTempDir.ps1',
            'Parse-WingetArguments.ps1', 'Set-UpdateDeadline.ps1', 'Start-Init.ps1', 'Start-NotifTask.ps1', 'Start-UpdatePromptTask.ps1',
            'Set-WAUTls.ps1', 'Start-WAUUpdateCheck.ps1', 'Sync-WAUGitHubMods.ps1', 'Test-ListPath.ps1', 'Test-Mods.ps1', 'Test-ModsPath.ps1', 'Test-Network.ps1',
            'Test-PendingReboot.ps1', 'Test-WAUMods.ps1', 'Update-App.ps1', 'Update-StoreApps.ps1', 'Update-WAU.ps1', 'Update-WinGet.ps1',
            'Write-CMTraceLog.ps1', 'Write-Log.ps1', 'Write-ToLog.ps1')
        Config    = @('WAU-MSI_Actions.ps1', 'about.xml', 'default_excluded_apps.txt', 'included_apps.txt', 'excluded_apps.txt')
    }
}

function Test-WAUKnownItem {
    param([string]$Rel, [bool]$IsDir, $Known)
    $parts = @($Rel -split '[\\/]')
    if ($parts.Count -eq 1) {
        if ($IsDir) { return ($Known.Dirs -contains $parts[0]) }
        return ($Known.RootFiles -contains $parts[0])
    }
    if ($IsDir -or $parts.Count -ne 2) { return $false }
    switch ($parts[0]) {
        'functions' { return ($Known.Functions -contains $parts[1]) }
        'config' { return ($Known.Config -contains $parts[1]) }
        'icons' { return ($parts[1] -match '\.png$') }
        'locale' { return ($parts[1] -match '\.xml$') }
    }
    return $false
}

function New-WAUAdminOnlySecurity {
    #Nur SYSTEM und Administratoren (fuer die Quarantaene)
    $sec = New-Object System.Security.AccessControl.DirectorySecurity
    $sec.SetOwner((New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')))
    $sec.SetAccessRuleProtection($true, $false)
    foreach ($sid in @('S-1-5-18', 'S-1-5-32-544')) {
        $sec.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule(
                    (New-Object System.Security.Principal.SecurityIdentifier($sid)), 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')))
    }
    return $sec
}

function Reset-WAUItemAcl {
    #Eigene Regeln entfernen, Vererbung einschalten, Besitzer Administratoren
    param([string]$Path, [switch]$File)
    if ($File) { $sec = New-Object System.Security.AccessControl.FileSecurity } else { $sec = New-Object System.Security.AccessControl.DirectorySecurity }
    $sec.SetOwner((New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')))
    $sec.SetAccessRuleProtection($false, $false)
    Set-Acl -LiteralPath $Path -AclObject $sec -ErrorAction Stop
}

function Set-WAUOwnerAdmins ($Path) {
    $acl = Get-Acl -LiteralPath $Path -ErrorAction Stop
    $acl.SetOwner((New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')))
    Set-Acl -LiteralPath $Path -AclObject $acl -ErrorAction Stop
}

function Move-WAUQuarantine {
    #Verschiebt eine Datei/einen Ordner nach <WAU>\quarantine\<Zeitpunkt>\ (nur SYSTEM/Admins)
    param([string]$Item, [hashtable]$Q, [string]$Reason)
    try {
        if (-not $Q.Dir) {
            if (Test-Path -LiteralPath $Q.Root) {
                $qi = Get-Item -LiteralPath $Q.Root -Force
                if (($qi.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -or ($Q.Trusted -notcontains (Get-WAUOwnerSid $Q.Root))) {
                    [System.IO.Directory]::Move($Q.Root, ('{0}-untrusted-{1}' -f $Q.Root, $Q.Stamp))
                    $Q.Res.Alerts.Add('quarantine folder was not trustworthy and was renamed')
                }
            }
            if (-not (Test-Path -LiteralPath $Q.Root)) { $null = [System.IO.Directory]::CreateDirectory($Q.Root, (New-WAUAdminOnlySecurity)) }
            $Q.Dir = Join-Path $Q.Root $Q.Stamp
            $null = [System.IO.Directory]::CreateDirectory($Q.Dir, (New-WAUAdminOnlySecurity))
        }
        $target = Join-Path $Q.Dir ($Item.Substring($Q.Base.Length).TrimStart('\', '/') -replace '[\\/]', '__')
        if ([System.IO.File]::GetAttributes($Item) -band [System.IO.FileAttributes]::Directory) { [System.IO.Directory]::Move($Item, $target) }
        else { [System.IO.File]::Move($Item, $target) }
        return $true
    }
    catch { $Q.Res.Failures.Add(('quarantine failed: {0} ({1}): {2}' -f $Item, $Reason, $_.Exception.Message)); return $false }
}

function Protect-WAUTree {
    #Prueft den ganzen WAU-Baum und korrigiert ihn. Rueckgabe: Ok, Actions, Alerts, Failures.
    #Ok = Stammordner gesperrt und nichts ist fehlgeschlagen.
    param([string]$WAUPath, [switch]$Install)

    $res = [pscustomobject]@{
        Ok       = $false
        Actions  = New-Object System.Collections.Generic.List[string]
        Alerts   = New-Object System.Collections.Generic.List[string]
        Failures = New-Object System.Collections.Generic.List[string]
    }
    if (-not $WAUPath -or -not (Test-Path -LiteralPath $WAUPath)) { $res.Failures.Add("WAU folder not found: $WAUPath"); return $res }
    $WAUPath = (Get-Item -LiteralPath $WAUPath -Force).FullName.TrimEnd('\', '/')
    if ((Get-Item -LiteralPath $WAUPath -Force).Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        $res.Failures.Add("WAU folder is a link: $WAUPath"); return $res
    }

    #1. Stammordner sperren
    if (-not (Test-DirProtect $WAUPath)) {
        if (Invoke-DirProtect $WAUPath) { $res.Actions.Add('WAU folder secured') } else { $res.Failures.Add('WAU folder could not be secured') }
    }

    #2. ServiceUI.exe wird nicht mehr verwendet
    $sui = Join-Path $WAUPath 'ServiceUI.exe'
    if (Test-Path -LiteralPath $sui) {
        Remove-Item -LiteralPath $sui -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $sui) { $res.Failures.Add('ServiceUI.exe could not be removed') } else { $res.Actions.Add('ServiceUI.exe removed') }
    }

    #3. ganzer Baum
    $trusted = Get-WAUTrustedSids
    $admins = Get-WAUAdminSids
    $known = Get-WAUKnownItems
    $qRoot = Join-Path $WAUPath 'quarantine'
    $stamp = '{0:yyyyMMdd-HHmmss}-{1}' -f (Get-Date), ([guid]::NewGuid().ToString('N').Substring(0, 6))
    $takenOver = @{}

    $q = @{ Root = $qRoot; Dir = $null; Stamp = $stamp; Base = $WAUPath; Trusted = $trusted; Res = $res }

    #logs: im Ordner liegen auch Logs anderer Skripte - Korrekturen nur zaehlen, nicht einzeln melden
    $logs = @{ Locked = $false; Items = @{}; Failed = 0 }

    $stack = New-Object System.Collections.Stack
    $stack.Push($WAUPath)
    while ($stack.Count -gt 0) {
        $dir = [string]$stack.Pop()
        try { $entries = @([System.IO.Directory]::GetFileSystemEntries($dir)) } catch { $res.Failures.Add("folder not readable: $dir"); continue }
        foreach ($e in $entries) {
            if ($e -eq $qRoot -or $e -like ($qRoot + '-untrusted-*')) { continue }
            try { $attr = [System.IO.File]::GetAttributes($e) } catch { continue }
            $isDir = [bool]($attr -band [System.IO.FileAttributes]::Directory)
            $rel = $e.Substring($WAUPath.Length).TrimStart('\', '/')
            $top = @($rel -split '[\\/]')[0]

            #Verknuepfungen sind im WAU-Ordner nie legitim - nur die Verknuepfung selbst entfernen
            if ($attr -band [System.IO.FileAttributes]::ReparsePoint) {
                try {
                    if ($isDir) { [System.IO.Directory]::Delete($e) } else { [System.IO.File]::Delete($e) }
                    $res.Alerts.Add("link removed: $rel")
                }
                catch { $res.Failures.Add("link could not be removed: $rel") }
                continue
            }

            $owner = Get-WAUOwnerSid $e
            if ($trusted -notcontains $owner) {
                $who = Get-WAUAccountName $owner
                $takeOver = $false
                if ($admins -contains $owner) { $takeOver = $true }
                elseif ($top -eq 'logs' -and -not $isDir) { $takeOver = $true; $logs.Items[$rel] = $true }
                elseif ($top -eq 'ModState') {
                    if (Move-WAUQuarantine -Item $e -Q $q -Reason "state file of $who") { $res.Alerts.Add("quarantined: $rel (owner $who)") }
                    continue
                }
                elseif ($top -eq 'mods' -and $rel -ne 'mods') {
                    #Mods werden im selben Lauf von GitHub neu geladen (mit Pruefsumme)
                    if (Move-WAUQuarantine -Item $e -Q $q -Reason "mod of $who") {
                        if ($Install) { $res.Actions.Add("mod removed, reloaded from GitHub: $rel (owner $who)") }
                        else { $res.Alerts.Add("quarantined: $rel (owner $who)") }
                    }
                    continue
                }
                elseif (Test-WAUKnownItem -Rel $rel -IsDir $isDir -Known $known) {
                    $takeOver = $true
                    if (-not $takenOver.ContainsKey($who)) { $takenOver[$who] = 0 }
                    $takenOver[$who]++
                }
                else {
                    if (Move-WAUQuarantine -Item $e -Q $q -Reason "owner $who") { $res.Alerts.Add("quarantined: $rel (owner $who, not an administrator)") }
                    continue
                }
                if ($takeOver) {
                    try { Set-WAUOwnerAdmins $e } catch { $res.Failures.Add("ownership could not be taken: $rel") }
                }
            }

            #Schreibrechte fuer Nicht-Admins entfernen (auch auf Logdateien)
            if ($isDir -and $rel -eq 'logs') {
                #logs-Ordner selbst sperren (wie der Stammordner); Inhalt erbt danach nur noch Leserechte
                if (-not (Test-DirProtect $e)) {
                    if (Invoke-DirProtect $e) { $logs.Locked = $true } else { $res.Failures.Add('logs folder could not be write-protected') }
                }
                $stack.Push($e)
            }
            elseif ($isDir) {
                if (Test-WAUUserWritable -Path $e) {
                    try {
                        Reset-WAUItemAcl -Path $e
                        if ($top -eq 'logs') { $logs.Items[$rel] = $true } else { $res.Actions.Add("user write access removed: $rel") }
                    }
                    catch { if ($top -eq 'logs') { $logs.Failed++ } else { $res.Failures.Add("permissions could not be fixed: $rel") } }
                }
                $stack.Push($e)
            }
            elseif (Test-WAUUserWritable -Path $e -Explicit) {
                try {
                    Reset-WAUItemAcl -Path $e -File
                    if ($top -eq 'logs') { $logs.Items[$rel] = $true } else { $res.Actions.Add("user write access removed: $rel") }
                }
                catch { if ($top -eq 'logs') { $logs.Failed++ } else { $res.Failures.Add("permissions could not be fixed: $rel") } }
            }
        }
    }
    if ($logs.Locked -or $logs.Items.Count -gt 0) {
        $msg = 'logs folder write-protected (write access only for SYSTEM/administrators)'
        if ($logs.Items.Count -gt 0) { $msg += (', permissions of {0} log files reset' -f $logs.Items.Count) }
        $res.Actions.Add($msg)
    }
    if ($logs.Failed -gt 0) { $res.Failures.Add(('logs folder: permissions of {0} log files could not be reset' -f $logs.Failed)) }
    foreach ($who in $takenOver.Keys) {
        $msg = '{0} WAU files belonged to {1} - ownership taken' -f $takenOver[$who], $who
        if ($Install) { $res.Actions.Add($msg) } else { $res.Alerts.Add("$msg (manual installation? otherwise reinstall WAU)") }
    }

    $res.Ok = (Test-DirProtect $WAUPath) -and ($res.Failures.Count -eq 0)
    return $res
}

function Invoke-WAUSelfProtect ($WAUPath) {
    #Laeuft bei jedem SYSTEM-Lauf aus Winget-Upgrade.ps1. Schreibt nur ins Log, wenn etwas geaendert wurde.
    if (-not $WAUPath -or -not (Test-Path -LiteralPath (Join-Path $WAUPath 'Winget-Upgrade.ps1'))) { return }
    try { $r = Protect-WAUTree -WAUPath $WAUPath }
    catch { Write-ToLog "Self-protection ERROR: $($_.Exception.Message)" "Red"; return }

    #alte WAU-Symlinks im Intune-Logordner (zeigten u. a. auf Dateien in Benutzerprofilen)
    $ime = Join-Path $env:ProgramData 'Microsoft\IntuneManagementExtension\Logs'
    foreach ($f in @(Get-ChildItem -LiteralPath $ime -Filter 'WAU-*.log' -Force -ErrorAction SilentlyContinue)) {
        if ($f.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            try { $f.Delete(); $r.Actions.Add("symlink removed: $($f.Name)") } catch { }
        }
    }

    if ($r.Actions.Count -gt 0) { Write-ToLog ("Self-protection: " + ($r.Actions -join ' | ')) "Yellow" }
    if ($r.Alerts.Count -gt 0) { Write-ToLog ("Self-protection WARNING: " + ($r.Alerts -join ' | ')) "Red" }
    if ($r.Failures.Count -gt 0) { Write-ToLog ("Self-protection ERROR: " + ($r.Failures -join ' | ')) "Red" }
}
