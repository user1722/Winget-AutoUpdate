#Function to check if a directory is secured.
#Security: Some directories must be protected (Users could create scripts of their own - then they'll run in System Context)!
#Sturcz wird benoetigt fuer manuellen install
#Sturcz Sicherheit: schuetzt jetzt den GANZEN WAU-Ordner (vorher nur mods und functions; im
#Stammordner durften Benutzer Dateien anlegen, z. B. eine eigene powershell.exe oder DLL fuer
#ServiceUI.exe). Setzt ausserdem den Besitzer auf Administratoren (sonst koennte ein Benutzer,
#der den Ordner vorab angelegt hat, die Rechte wieder aendern) und schreibt die ACL in einem Schritt.
#  Besitzer: Administratoren; keine Vererbung von ProgramData
#  SYSTEM, Administratoren: Vollzugriff | Benutzer, Authentifizierte Benutzer: Lesen/Ausfuehren
#Unterordner/Dateien erben das. Ausnahme bleibt die Dateiberechtigung auf logs\updates.log
#(Authentifizierte Benutzer: Aendern), die Write-ToLog fuer den Benutzerkontext setzt.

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

function Remove-WAUReparsePoints ($Path) {
    #Sturcz Sicherheit: Verknuepfungen (Junction/Symlink) im WAU-Ordner entfernen, BEVOR rekursiv
    #geloescht wird. Remove-Item -Recurse folgt in Windows PowerShell 5.1 Verknuepfungen und loescht
    #dann im Ziel (z. B. in C:\Windows) - mit SYSTEM-Rechten. Entfernt wird nur die Verknuepfung selbst.
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return }
    $stack = New-Object System.Collections.Stack
    $stack.Push([string]$Path)
    while ($stack.Count -gt 0) {
        $dir = [string]$stack.Pop()
        foreach ($e in @([System.IO.Directory]::GetFileSystemEntries($dir))) {
            $attr = [System.IO.File]::GetAttributes($e)
            if ($attr -band [System.IO.FileAttributes]::ReparsePoint) {
                if ($attr -band [System.IO.FileAttributes]::Directory) { [System.IO.Directory]::Delete($e) }
                else { [System.IO.File]::Delete($e) }
            }
            elseif ($attr -band [System.IO.FileAttributes]::Directory) { $stack.Push($e) }
        }
    }
}
