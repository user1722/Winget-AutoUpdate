#Sturcz Sicherheit
#Legt einen Temp-Ordner mit zufaelligem Namen an, auf den nur SYSTEM, Administratoren und
#der aufrufende Benutzer Zugriff haben. Rechte werden beim Anlegen gesetzt (kein Zeitfenster).
#Hintergrund: Als SYSTEM ist %TEMP% = C:\Windows\Temp. Dort duerfen Benutzer Dateien anlegen.
#Eine Datei mit festem Namen (z. B. VC_redist.x64.exe) kann ein Benutzer vorab anlegen, sie gehoert
#dann ihm, und er kann den Inhalt zwischen Download und Start austauschen -> Code als SYSTEM.

function New-WAUSecureTempDir {
    param([string]$Prefix = 'WAU')

    $base = [System.IO.Path]::GetTempPath()
    $dir = Join-Path $base ('{0}-{1}' -f $Prefix, [guid]::NewGuid().ToString('N'))

    $sec = New-Object System.Security.AccessControl.DirectorySecurity
    $sec.SetAccessRuleProtection($true, $false)
    $sids = @('S-1-5-18', 'S-1-5-32-544', [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value) | Select-Object -Unique
    foreach ($sid in $sids) {
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule(
            (New-Object System.Security.Principal.SecurityIdentifier($sid)), 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
        $sec.AddAccessRule($rule)
    }
    $null = [System.IO.Directory]::CreateDirectory($dir, $sec)
    return $dir
}
