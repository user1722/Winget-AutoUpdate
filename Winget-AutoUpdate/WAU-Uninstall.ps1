<#

Sturcz Anpassung
Links mit Romanitho austauschen gegen user1722
//github.com/user1722/

.SYNOPSIS
Uninstall Winget-AutoUpdate

.DESCRIPTION
Uninstalls Winget-AutoUpdate (DEFAULT: clean old install)
https://github.com/user1722/Winget-AutoUpdate

.PARAMETER NoClean
Uninstall Winget-AutoUpdate (keep critical files)

.EXAMPLE
.\WAU-Uninstall.ps1 -NoClean

#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $False)] [Switch] $NoClean = $false
)

Write-Host "`n"
Write-Host "`t        888       888        d8888  888     888" -ForegroundColor Magenta
Write-Host "`t        888   o   888       d88888  888     888" -ForegroundColor Magenta
Write-Host "`t        888  d8b  888      d88P888  888     888" -ForegroundColor Magenta
Write-Host "`t        888 d888b 888     d88P 888  888     888" -ForegroundColor Magenta
Write-Host "`t        888d88888b888    d88P  888  888     888" -ForegroundColor Magenta
Write-Host "`t        88888P Y88888   d88P   888  888     888" -ForegroundColor Cyan
Write-Host "`t        8888P   Y8888  d88P    888  888     888" -ForegroundColor Magenta
Write-Host "`t        888P     Y888 d88P     888   Y8888888P`n" -ForegroundColor Magenta
Write-Host "`t                    Winget-AutoUpdate`n" -ForegroundColor Cyan
Write-Host "`t     https://github.com/user1722/Winget-AutoUpdate`n" -ForegroundColor Magenta
Write-Host "`t________________________________________________________`n`n"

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

try {
    Write-host "Uninstalling WAU..." -ForegroundColor Yellow
    #Get registry install location
    $InstallLocation = Get-ItemPropertyValue -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Winget-AutoUpdate\" -Name InstallLocation

    #Check if installed location exists and delete
    if (Test-Path ($InstallLocation)) {

        Remove-WAUReparsePoints $InstallLocation #Sturcz Sicherheit
        if (!$NoClean) {
            Remove-Item "$InstallLocation\*" -Force -Recurse -Exclude "*.log"
        }
        else {
            #Keep critical files
            Get-ChildItem -Path $InstallLocation -Exclude *.txt, mods, logs | Remove-Item -Recurse -Force
        }
        Get-ScheduledTask -TaskName "Winget-AutoUpdate" -ErrorAction SilentlyContinue | Unregister-ScheduledTask -Confirm:$False
        Get-ScheduledTask -TaskName "Winget-AutoUpdate-Notify" -ErrorAction SilentlyContinue | Unregister-ScheduledTask -Confirm:$False
        Get-ScheduledTask -TaskName "Winget-AutoUpdate-UserContext" -ErrorAction SilentlyContinue | Unregister-ScheduledTask -Confirm:$False
        Get-ScheduledTask -TaskName "Winget-AutoUpdate-Policies" -ErrorAction SilentlyContinue | Unregister-ScheduledTask -Confirm:$False
        & reg delete "HKCR\AppUserModelId\Windows.SystemToast.Winget.Notification" /f | Out-Null
        & reg delete "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Winget-AutoUpdate" /f | Out-Null
        if (Test-Path "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Winget-AutoUpdate") {
            & reg delete "HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Winget-AutoUpdate" /f | Out-Null
        }

        if ((Test-Path "${env:ProgramData}\Microsoft\Windows\Start Menu\Programs\Winget-AutoUpdate (WAU)")) {
            Remove-Item -Path "${env:ProgramData}\Microsoft\Windows\Start Menu\Programs\Winget-AutoUpdate (WAU)" -Recurse -Force | Out-Null
        }

        if ((Test-Path "${env:Public}\Desktop\WAU - Check for updated Apps.lnk")) {
            Remove-Item -Path "${env:Public}\Desktop\WAU - Check for updated Apps.lnk" -Force | Out-Null
        }

        #Remove Intune Logs if they are existing
        if (Test-Path "${env:ProgramData}\Microsoft\IntuneManagementExtension\Logs\WAU-updates.log") {
            Remove-Item -Path "${env:ProgramData}\Microsoft\IntuneManagementExtension\Logs\WAU-updates.log" -Force -ErrorAction SilentlyContinue | Out-Null
        }
        if (Test-Path "${env:ProgramData}\Microsoft\IntuneManagementExtension\Logs\WAU-install.log") {
            Remove-Item -Path "${env:ProgramData}\Microsoft\IntuneManagementExtension\Logs\WAU-install.log" -Force -ErrorAction SilentlyContinue | Out-Null
        }

        Write-host "Uninstallation succeeded!" -ForegroundColor Green
    }
    else {
        Write-host "$InstallLocation not found! Uninstallation failed!" -ForegroundColor Red
    }
}
catch {
    Write-host "`nUninstallation failed! Run as admin ?" -ForegroundColor Red
}

Start-sleep 2
