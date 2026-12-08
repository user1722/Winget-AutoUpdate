Function Confirm-Installation ($AppName, $AppVer) {

    #Sturcz Sicherheit: Export in einen geschuetzten Temp-Ordner. Vorher fester Name
    #C:\Windows\Temp\InstalledApps.json: ein Benutzer konnte die Datei vorab anlegen und den Inhalt
    #aendern -> WAU haelt ein Update fuer erfolgreich/fehlgeschlagen, wie der Benutzer will.
    if (-not (Get-Command New-WAUSecureTempDir -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'New-WAUSecureTempDir.ps1') }
    $TempDir = New-WAUSecureTempDir -Prefix 'WAU-Confirm'

    try {
        #Set json export file
        $JsonFile = Join-Path $TempDir 'InstalledApps.json'

        #Get installed apps and version in json file
        & $Winget export -s winget -o $JsonFile --include-versions | Out-Null

        #Get json content
        $Json = Get-Content $JsonFile -Raw | ConvertFrom-Json

        #Get apps and version in hashtable
        $Packages = $Json.Sources.Packages

        # Search for specific app and version
        $Apps = $Packages | Where-Object { $_.PackageIdentifier -eq $AppName -and $_.Version -like "$AppVer*" }

        if ($Apps) {
            return $true
        }
        else {
            return $false
        }
    }
    finally {
        Remove-Item -LiteralPath $TempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
