#Function to update WAU

#Sturcz Anpassung
#Links mit Romanitho austauschen gegen user1722
#Added Funktion Install mit Zip

#//github.com/user1722/
function Update-WAU {

    $OnClickAction = "https://github.com/user1722/$($GitHub_Repo)/releases"
    $Button1Text = $NotifLocale.local.outputs.output[10].message

    #Send available update notification
    $Title = $NotifLocale.local.outputs.output[2].title -f "Winget-AutoUpdate"
    $Message = $NotifLocale.local.outputs.output[2].message -f $WAUCurrentVersion, $WAUAvailableVersion
    $MessageType = "info"
    Start-NotifTask -Title $Title -Message $Message -MessageType $MessageType -Button1Action $OnClickAction -Button1Text $Button1Text
	
    #Run WAU update
    try {
        Write-ToLog "Downloading the GitHub Repository version $WAUAvailableVersion" "Cyan"

        #Sturcz Sicherheit: geschuetzter Temp-Ordner mit Zufallsnamen. Vorher Zeitstempel in
        #C:\Windows\Temp: ein Benutzer konnte den Ordner vorab anlegen und das MSI austauschen.
        if (-not (Get-Command New-WAUSecureTempDir -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'New-WAUSecureTempDir.ps1') }
        $MsiFolder = New-WAUSecureTempDir -Prefix 'WAU-Update'

        #Download the msi
        $MsiFile = Join-Path $MsiFolder "WAU.msi"
        Invoke-RestMethod -Uri "https://github.com/user1722/Winget-AutoUpdate/releases/download/v$($WAUAvailableVersion)/WAU.msi" -OutFile $MsiFile

        #Update WAU
        Write-ToLog "Updating WAU..." "Yellow"
        Start-Process msiexec.exe -ArgumentList "/i $MsiFile /qn /L*v ""$WorkingDir\logs\WAU-Installer.log"" RUN_WAU=YES INSTALLDIR=""$WorkingDir""" -Wait

        #Send success Notif
        Write-ToLog "WAU Update completed. Rerunning WAU..." "Green"
        $Title = $NotifLocale.local.outputs.output[3].title -f "Winget-AutoUpdate"
        $Message = $NotifLocale.local.outputs.output[3].message -f $WAUAvailableVersion
        $MessageType = "success"
        Start-NotifTask -Title $Title -Message $Message -MessageType $MessageType -Button1Action $OnClickAction -Button1Text $Button1Text
	
        #Remove temp folder and content
        Remove-Item $MsiFolder -Recurse -Force
		
        exit 0
    }

    catch {

        try {
            #Try WAU.zip (v1)

            Write-ToLog "No MSI found yet."

            #Sturcz Sicherheit: Zip und Entpacken im geschuetzten Temp-Ordner, nicht im WAU-Ordner
            #(dort konnten Benutzer vorab einen Ordner WAU_update mit eigenen Skripten anlegen,
            #die dann in den functions-Ordner kopiert wurden)
            if (-not (Get-Command New-WAUSecureTempDir -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'New-WAUSecureTempDir.ps1') }
            $ZipFolder = New-WAUSecureTempDir -Prefix 'WAU-Update'
            $ZipFile = Join-Path $ZipFolder "WAU_update.zip"

            #Download the zip
            Write-ToLog "Downloading the GitHub Repository Zip version $WAUAvailableVersion" "Cyan"
            Invoke-RestMethod -Uri "https://github.com/user1722/$($GitHub_Repo)/releases/download/v$($WAUAvailableVersion)/WAU.zip" -OutFile $ZipFile

            #Extract Zip File
            Write-ToLog "Unzipping the WAU Update package" "Cyan"
            $location = Join-Path $ZipFolder "WAU_update"
            Expand-Archive -Path $ZipFile -DestinationPath $location -Force
            Get-ChildItem -Path $location -Recurse | Unblock-File

            #Update scritps
            Write-ToLog "Updating WAU..." "Yellow"
            $TempPath = (Resolve-Path "$location\Winget-AutoUpdate\")[0].Path
            #Sturcz Sicherheit: ServiceUI.exe wird nicht mehr verwendet und nie mehr mitkopiert
            if ($TempPath) {
                Copy-Item -Path "$TempPath\*" -Destination "$WorkingDir\" -Exclude ("icons", "ServiceUI.exe") -Recurse -Force
            }

            #Get installed version
            $InstalledVersion = Get-Content "$TempPath\Version.txt"

            #Remove update zip file and update temp folder
            Write-ToLog "Done. Cleaning temp files..." "Cyan"
            Remove-Item -LiteralPath $ZipFolder -Recurse -Force -ErrorAction SilentlyContinue

            #Set new version to registry
            New-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Winget-AutoUpdate" -Name "DisplayVersion" -Value $InstalledVersion -Force | Out-Null

            #Set Post Update actions to 1
            New-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Winget-AutoUpdate" -Name "WAU_PostUpdateActions" -Value 1 -Force | Out-Null

            #Send success Notif
            Write-ToLog "WAU Update completed." "Green"
            $Title = $NotifLocale.local.outputs.output[3].title -f "Winget-AutoUpdate"
            $Message = $NotifLocale.local.outputs.output[3].message -f $WAUAvailableVersion
            $MessageType = "success"
            Start-NotifTask -Title $Title -Message $Message -MessageType $MessageType -Button1Action $OnClickAction -Button1Text $Button1Text
			
            #Rerun with newer version
            Write-ToLog "Re-run WAU"
            Start-Process powershell -ArgumentList "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -Command `"$WorkingDir\winget-upgrade.ps1`""

            exit 0

        }

        catch {

            #Send Error Notif
            $Title = $NotifLocale.local.outputs.output[4].title -f "Winget-AutoUpdate"
            $Message = $NotifLocale.local.outputs.output[4].message
            $MessageType = "error"
            Start-NotifTask -Title $Title -Message $Message -MessageType $MessageType -Button1Action $OnClickAction -Button1Text $Button1Text
            Write-ToLog "WAU Update failed" "Red"

            Remove-Item -Path $ZipFile -Force -ErrorAction SilentlyContinue

        }
    }

}