#region LOAD FUNCTIONS

# ST Anpassungen Funktionen eingefügt.

# Get the Working Dir
[string]$Script:WorkingDir = $PSScriptRoot;

# Get Functions
# ST Sicherheit: Funktionsdateien laufen als SYSTEM. Geladen werden NUR die Dateien aus
# $KnownFunctionFiles (Stand dieser Version), egal wem andere Dateien gehoeren. Nicht geladen werden:
#  - Verknuepfungen (Symlink/Junction)
#  - Reste aelterer WAU-Versionen (Installation mit -NoClean) - still, sie werden nicht mehr gebraucht
#  - alle anderen Dateien - Meldung "Security WARNING" im Log
# Neue Funktionsdatei: hier eintragen (die Liste kommt mit derselben Version wie die Datei).
# Bekannte Dateien mit fremdem Besitzer (manuelle Installation durch einen Admin) werden geladen;
# Invoke-WAUSelfProtect uebernimmt danach den Besitz.
$Script:SkippedFunctions = @();
$UnlistedFunctions = @();
$KnownFunctionFiles = @('Add-ScopeMachine.ps1', 'Add-Shortcut.ps1', 'Compare-SemVer.ps1', 'Confirm-Installation.ps1', 'ConvertTo-WingetArgumentArray.ps1', 'Get-AZCopy.ps1', 'Get-AppInfo.ps1',
    'Get-ExcludedApps.ps1', 'Get-IncludedApps.ps1', 'Get-NotifLocale.ps1', 'Get-WAUAvailableVersion.ps1', 'Get-WAUConfig.ps1', 'Get-WingetCmd.ps1',
    'Get-WingetOutdatedApps.ps1', 'Get-WingetSystemApps.ps1', 'Install-Prerequisites.ps1', 'Invoke-DirProtect.ps1', 'Invoke-LogRotation.ps1',
    'New-WAUSecureTempDir.ps1', 'Start-NotifTask.ps1', 'Set-WAUTls.ps1', 'Sync-WAUGitHubMods.ps1', 'Test-ListPath.ps1', 'Test-Mods.ps1', 'Test-ModsPath.ps1',
    'Test-Network.ps1', 'Test-PendingReboot.ps1', 'Update-App.ps1', 'Update-StoreApps.ps1', 'Update-WAU.ps1', 'Write-ToLog.ps1');
Get-ChildItem -Path "$($Script:WorkingDir)\functions" -File -Filter "*.ps1" -Depth 0 | ForEach-Object {
    $FunctionOwner = '';
    try { $FunctionOwner = (Get-Acl -LiteralPath $_.FullName).GetOwner([System.Security.Principal.SecurityIdentifier]).Value; } catch { }
    if ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { $Script:SkippedFunctions += "$($_.Name) (link)"; }
    elseif ($KnownFunctionFiles -notcontains $_.Name) { $UnlistedFunctions += [pscustomobject]@{ Name = $_.Name; Owner = $FunctionOwner }; }
    else { . $_.FullName; }
}
# Reste aelterer WAU-Versionen still uebergehen, alles andere melden
$OldFunctionFiles = @();
if (Get-Command Get-WAUKnownItems -ErrorAction SilentlyContinue) { $OldFunctionFiles = @((Get-WAUKnownItems).Functions); }
foreach ($u in $UnlistedFunctions) {
    if ($OldFunctionFiles -notcontains $u.Name) { $Script:SkippedFunctions += "$($u.Name) (unknown file, owner $($u.Owner))"; }
}
#endregion LOAD FUNCTIONS

<# MAIN #>

# Config console output encoding
# ST Sicherheit: cmd mit vollem Pfad (Haertung aus dem Original 2.7)
$null = & "$env:WINDIR\System32\cmd.exe" /c '';
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8;
$Script:ProgressPreference = [System.Management.Automation.ActionPreference]::SilentlyContinue;
# ST: TLS fuer alle Downloads dieses Laufs (Whitelist, Mods, Releases, Prerequisites): Vorgabe von
# Windows behalten bzw. TLS 1.2 und - wo Windows es kann - TLS 1.3 zuschalten (Set-WAUTls)
Set-WAUTls;

# Set GitHub Repo
[string]$Script:GitHub_Repo = "Winget-AutoUpdate";

# Log initialization
# ST Sicherheit: Benutzerlaeufe schreiben in ein eigenes Log im Benutzerprofil. Vorher bekamen alle
# authentifizierten Benutzer Aendern-Rechte auf logs\updates.log (Protokoll aenderbar/loeschbar).
if ([System.Security.Principal.WindowsIdentity]::GetCurrent().IsSystem) {
    [string]$LogFile = [System.IO.Path]::Combine($Script:WorkingDir, 'logs', 'updates.log');
}
else {
    [string]$LogFile = [System.IO.Path]::Combine($env:LOCALAPPDATA, 'Winget-AutoUpdate', 'logs', 'updates.log');
}

#region Get settings and Domain/Local Policies (GPO) if activated.
Write-ToLog "Reading WAUConfig";
if ($Script:SkippedFunctions.Count -gt 0) {
    Write-ToLog "Security WARNING: function files NOT loaded: $($Script:SkippedFunctions -join ', ')" "Red";
}
$Script:WAUConfig = Get-WAUConfig;

if ($WAUConfig.WAU_ActivateGPOManagement -eq 1) {
    Write-ToLog "WAU Policies management Enabled.";
}
#endregion Get settings and Domain/Local Policies (GPO) if activated.

# Default name of winget repository used within this script
[string]$DefaultWingetRepoName = 'winget';

#region Winget Source Custom
# Defining a custom source even if not used below (failsafe suggested by github/sebneus mentioned in issues/823)
[string]$Script:WingetSourceCustom = $DefaultWingetRepoName;

# Defining custom repository for winget tool (only if GPO management is active)
if ($Script:WAUConfig.WAU_ActivateGPOManagement) {
    if ($null -ne $Script:WAUConfig.WAU_WingetSourceCustom) {
        $Script:WingetSourceCustom = $Script:WAUConfig.WAU_WingetSourceCustom.Trim();
        Write-ToLog "Selecting winget repository named '$($Script:WingetSourceCustom)'";
    }
}
#endregion Winget Source Custom

#region Checking execution context
# Check if running account is system or interactive logon System(default) otherwise User
[bool]$Script:IsSystem = [System.Security.Principal.WindowsIdentity]::GetCurrent().IsSystem;

# Check for current session ID (O = system without ServiceUI)
[Int32]$Script:SessionID = [System.Diagnostics.Process]::GetCurrentProcess().SessionId;
#endregion

# Preparation to run in current context
if ($true -eq $IsSystem) {

    #If log file doesn't exist, force create it
    if (!(Test-Path -Path $LogFile)) {
        Write-ToLog "New log file created";
    }

    # ST Sicherheit:
    # - keine Symlinks mehr in den Intune-Logordner (zeigten u. a. auf Dateien in Benutzerprofilen;
    #   im Original seit 2.8 entfernt)
    # - kein Neustart ueber ServiceUI.exe: damit liefen WAU, alle Installer und Mods als SYSTEM auf
    #   dem Desktop des angemeldeten Benutzers. Zudem startete conhost 'powershell.exe' ohne Pfad
    #   mit dem WAU-Ordner als Arbeitsverzeichnis, und ServiceUI.exe laedt DLLs aus dem WAU-Ordner.
    #   WAU laeuft jetzt immer unsichtbar in Sitzung 0.
    if ($SessionID -eq 0) {
        Write-ToLog -LogMsg "CHECK FOR APP UPDATES (System context)" -IsHeader
    }
    else {
        Write-ToLog -LogMsg "CHECK FOR APP UPDATES (System context - Connected user)" -IsHeader
    }

    # ST Sicherheit: WAU-Ordner bei jedem SYSTEM-Lauf pruefen/schuetzen (Server werden per
    # Auto-Update aktualisiert, dabei laeuft der Installer nicht)
    Invoke-WAUSelfProtect $Script:WorkingDir
}
else {
    Write-ToLog -LogMsg "CHECK FOR APP UPDATES (User context)" -IsHeader
}

#region Log running context
if ($true -eq $IsSystem) {

    # Maximum number of log files to keep. Default is 3. Setting MaxLogFiles to 0 will keep all log files.
    $MaxLogFiles = $WAUConfig.WAU_MaxLogFiles
    if ($null -eq $MaxLogFiles) {
        [int32]$MaxLogFiles = 3;
    }
    else {
        [int32]$MaxLogFiles = $MaxLogFiles;
    }

    # Maximum size of log file.
    $MaxLogSize = $WAUConfig.WAU_MaxLogSize;
    if (!$MaxLogSize) {
        [int64]$MaxLogSize = [int64]1MB; # in bytes, default is 1 MB = 1048576
    }
    else {
        [int64]$MaxLogSize = $MaxLogSize;
    }

    #LogRotation if System
    [bool]$LogRotate = Invoke-LogRotation $LogFile $MaxLogFiles $MaxLogSize;
    if ($false -eq $LogRotate) {
        Write-ToLog "An Exception occurred during Log Rotation..."
    }
}
#endregion Log running context

#region Run Scope Machine function if run as System
if ($true -eq $IsSystem) {
    Add-ScopeMachine;
}
#endregion Run Scope Machine function if run as System

#region Get Notif Locale function
[string]$LocaleDisplayName = Get-NotifLocale;
Write-ToLog "Notification Level: $($WAUConfig.WAU_NotificationLevel). Notification Language: $LocaleDisplayName" "Cyan";
#endregion

#Check network connectivity
if (Test-Network) {

    #Check prerequisites
    if ($true -eq $IsSystem) {
        Install-Prerequisites;
    }

    #Check if Winget is installed and get Winget cmd
    [string]$Script:Winget = Get-WingetCmd;
    Write-ToLog "Selected winget instance: $($Script:Winget)";

    if ($Script:Winget) {

        if ($true -eq $IsSystem) {

            #Get Current Version
#ST Anfang anpassung damit Version angezeigt wird
            $WAUCurrentVersion = $WAUConfig.DisplayVersion;
#ST Ende
            Write-ToLog "WAU current version: $WAUCurrentVersion";

            #Check if WAU update feature is enabled or not if run as System
            $WAUDisableAutoUpdate = $WAUConfig.WAU_DisableAutoUpdate;
            #If yes then check WAU update if run as System
            if ($WAUDisableAutoUpdate -eq 1) {
                Write-ToLog "WAU AutoUpdate is Disabled." "Gray";
            }
            else {
                Write-ToLog "WAU AutoUpdate is Enabled." "Green";
                #Get Available Version
                $Script:WAUAvailableVersion = Get-WAUAvailableVersion;
                #Compare
                if ((Compare-SemVer -Version1 $WAUCurrentVersion -Version2 $WAUAvailableVersion) -lt 0) {
                    #If new version is available, update it
                    Write-ToLog "WAU Available version: $WAUAvailableVersion" "Yellow";
					Update-WAU;
					
                }
                else {
                    Write-ToLog "WAU is up to date." "Green";
                }
            }

            #Delete previous list_/winget_error (if they exist) if run as System
            [string]$fp4 = [System.IO.Path]::Combine($Script:WorkingDir, 'logs', 'error.txt');
            if (Test-Path $fp4) {
                Remove-Item $fp4 -Force;
            }

            #Get External ListPath if run as System
            if ($WAUConfig.WAU_ListPath) {
                $ListPathClean = $($WAUConfig.WAU_ListPath.TrimEnd(" ", "\", "/"))
                Write-ToLog "WAU uses External Lists from: $ListPathClean"
                if ($ListPathClean -ne "GPO") {
                    #ST: Bei einer Datei-URL (.../included_apps.txt) laedt der ST-Block unten die Liste.
                    #    Test-ListPath wuerde den Dateinamen ein zweites Mal anhaengen (immer 404) - auslassen.
                    if ($ListPathClean -like "http*" -and $ListPathClean -match '_apps\.txt($|\?)') {
                        $NewList = $False
                    }
                    else {
                        $NewList = Test-ListPath $ListPathClean $WAUConfig.WAU_UseWhiteList $WAUConfig.InstallLocation.TrimEnd(" ", "\")
                    }

                    #ST: bisherige Liste merken - fuer die Pruefung nach dem Download
                    if ($WAUConfig.WAU_UseWhiteList) { $STListFile = "$WorkingDir\included_apps.txt"; $STListType = 'white' }
                    else { $STListFile = "$WorkingDir\excluded_apps.txt"; $STListType = 'black' }
                    $STListOld = $null
                    $STListShown = $False
                    $STListKept = $False
                    if (Test-Path -LiteralPath $STListFile) { $STListOld = @(Get-Content -LiteralPath $STListFile -ErrorAction SilentlyContinue) }
					
					
					#ST Anfang
					# Test if the list path is a URL
					if ($ListPathClean -like "http*" ) {
					try {
						# Download the content from the URL
						$URLcontentIncludedMS = (Invoke-WebRequest -Uri $ListPathClean -UseBasicParsing).Content

						# Write the content to the appropriate file based on the list type
						if ($WAUConfig.WAU_UseWhiteList) {
							$URLcontentIncludedMS | Out-File -FilePath "$WorkingDir\included_apps.txt" -Force
							(Get-Content "$WorkingDir\included_apps.txt" | Where-Object { $_.Trim() -ne "" }) | Set-Content "$WorkingDir\included_apps.txt"
							$Script:ReachNoPath = $False
						}
						else {
							$URLcontentIncludedMS | Out-File -FilePath "$WorkingDir\excluded_apps.txt" -Force
							(Get-Content "$WorkingDir\excluded_apps.txt" | Where-Object { $_.Trim() -ne "" }) | Set-Content "$WorkingDir\excluded_apps.txt"
							$Script:ReachNoPath = $False
						}
					}
					catch {
						Write-ToLog "Error downloading list content from $ListPathClean : $_" "Red"
						$Script:ReachNoPath = $True
						}
					}
					else {
						Write-ToLog "Invalid URL format for list path: $ListPathClean" "Red"
					$Script:ReachNoPath = $True
					}
					#ST ende	

					#ST Pruefung der geladenen Liste (ergaenzt den Block oben): leer oder eine Webseite
					#   (z. B. Sperrseite eines Proxys/einer Firewall) -> bisherige Liste behalten
					if ($ListPathClean -like "http*" -and $ReachNoPath) { $STListKept = $True }
					elseif ($ListPathClean -like "http*") {
						$STListNew = @(Get-Content -LiteralPath $STListFile -ErrorAction SilentlyContinue | Where-Object { $_.Trim() -and $_.Trim() -notlike '#*' })
						if ($STListNew.Count -eq 0 -or ($STListNew -join "`n") -match '(?i)<\s*(!doctype|html|head|body|script)\b') {
							if ($null -ne $STListOld) {
								Set-Content -LiteralPath $STListFile -Value $STListOld
								Write-ToLog "Downloaded list from $ListPathClean is empty or not an app list" "Red"
								$STListKept = $True
							}
							else {
								Remove-Item -LiteralPath $STListFile -Force -ErrorAction SilentlyContinue
								Write-ToLog "Downloaded list from $ListPathClean is empty or not an app list" "Red"
							}
						}
						else {
							$STListState = 'changed'
							if ($null -ne $STListOld -and (($STListOld | ForEach-Object { $_.Trim() }) -join "`n") -eq ((Get-Content -LiteralPath $STListFile | ForEach-Object { $_.Trim() }) -join "`n")) { $STListState = 'unchanged' }
							Write-ToLog "List ($STListType) downloaded: $($STListNew.Count) entries, $STListState" "Green"
							$STListShown = $True
						}
					}
									
					
                    if ($ReachNoPath) {
                        Write-ToLog "Couldn't reach/find/compare/copy from $ListPathClean..." "Red"
                        if ($ListPathClean -notlike "http*") {
                            if (Test-Path -Path "$ListPathClean" -PathType Leaf) {
                                Write-ToLog "PATH must end with a Directory, not a File..." "Red"
                            }
                        }
                        else {
                            #ST: Datei-URLs sind hier gewollt (ST-Block) - Hinweis nur ohne Dateinamen sinnvoll
                            if ($ListPathClean -match "_apps.txt" -and $ListPathClean -notlike "http*") {
                                Write-ToLog "PATH must end with a Directory, not a File..." "Red"
                            }
                        }
                        $Script:ReachNoPath = $False
                    }
                    if ($NewList) {
                        if ($AlwaysDownloaded) {
                            Write-ToLog "List downloaded/copied to local path: $($WAUConfig.InstallLocation.TrimEnd(" ", "\"))" "Yellow"
                        }
                        else {
                            Write-ToLog "Newer List downloaded/copied to local path: $($WAUConfig.InstallLocation.TrimEnd(" ", "\"))" "Yellow"
                        }
                        $Script:AlwaysDownloaded = $False
                    }
                    else {
                        if ($WAUConfig.WAU_UseWhiteList -and (Test-Path "$WorkingDir\included_apps.txt")) {
                            if ($STListKept) { Write-ToLog "List (white) not updated - previous local list is used." "Yellow" }
                            elseif (-not $STListShown) { Write-ToLog "List (white) is up to date." "Green" }
                        }
                        elseif (!$WAUConfig.WAU_UseWhiteList -and (Test-Path "$WorkingDir\excluded_apps.txt")) {
                            if ($STListKept) { Write-ToLog "List (black) not updated - previous local list is used." "Yellow" }
                            elseif (-not $STListShown) { Write-ToLog "List (black) is up to date." "Green" }
                        }
                        else {
                            Write-ToLog "Critical: White/Black List doesn't exist, exiting..." "Red"
                            New-Item "$WorkingDir\logs\error.txt" -Value "White/Black List doesn't exist" -Force
                            Exit 1
                        }
                    }
                }
            }

            #Get External ModsPath if run as System
            if ($WAUConfig.WAU_ModsPath) {
                $ModsPathClean = $($WAUConfig.WAU_ModsPath.TrimEnd(" ", "\", "/"))
                Write-ToLog "WAU uses External Mods from: $ModsPathClean"
                if ($ModsPathClean -like "*github.com*") {
                    # ST: GitHub-Ordner ueber die API mit Pruefsumme. Test-ModsPath wird hier NICHT
                    # mehr aufgerufen: es kann die GitHub-Seite nicht lesen und loescht dann lokale Mods.
                    $GitHubSync = Sync-WAUGitHubMods -ModsUrl $ModsPathClean -WAUPath $WAUConfig.InstallLocation.TrimEnd(" ", "\")
                    $NewMods = $GitHubSync.Downloaded
                    $DeletedMods = $GitHubSync.Deleted
                    $Script:ReachNoPath = -not $GitHubSync.Ok
                }
                elseif ($WAUConfig.WAU_AzureBlobSASURL) {
                    $NewMods, $DeletedMods = Test-ModsPath $ModsPathClean $WAUConfig.InstallLocation.TrimEnd(" ", "\") $WAUConfig.WAU_AzureBlobSASURL.TrimEnd(" ")
                }
                else {
                    $NewMods, $DeletedMods = Test-ModsPath $ModsPathClean $WAUConfig.InstallLocation.TrimEnd(" ", "\")
                }
								
				
                if ($ReachNoPath) {
                    Write-ToLog "Couldn't reach/find/compare/copy from $ModsPathClean..." "Red"
                    $Script:ReachNoPath = $False
                }
                if ($NewMods -gt 0) {
                    Write-ToLog "$NewMods newer Mods downloaded/copied to local path: $($WAUConfig.InstallLocation.TrimEnd(" ", "\"))\mods" "Yellow"
                }
                else {
                    if (Test-Path "$WorkingDir\mods\*.ps1") {
                        Write-ToLog "Mods are up to date." "Green"
                    }
                    else {
                        Write-ToLog "No Mods are implemented..." "Yellow"
                    }
                }
                if ($DeletedMods -gt 0) {
                    Write-ToLog "$DeletedMods Mods deleted (not externally managed) from local path: $($WAUConfig.InstallLocation.TrimEnd(" ", "\"))\mods" "Red"
                }
            }

            #Test if _WAU-mods.ps1 exist: Mods for WAU (if Network is active/any Winget is installed/running as SYSTEM)
            $Mods = "$WorkingDir\mods"
            if (Test-Path "$Mods\_WAU-mods.ps1") {
                Write-ToLog "Running Mods for WAU..." "Yellow"
                # ST: Exit-Code vorher auf 0 - ein leerer Mod liesse sonst einen alten Exit-Code
                # stehen, und bei 1 startet WAU sich neu
                $global:LASTEXITCODE = 0
                & "$Mods\_WAU-mods.ps1"
                $ModsExitCode = $LASTEXITCODE
                #If _WAU-mods.ps1 has ExitCode 1 - Re-run WAU
                if ($ModsExitCode -eq 1) {
                    Write-ToLog "Re-run WAU"
                    Start-Process powershell -ArgumentList "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -Command `"$WorkingDir\winget-upgrade.ps1`""
                    Exit
                }
            }

        }

        if ($($WAUConfig.WAU_ListPath) -eq "GPO") {
            $Script:GPOList = $True
        }

        #Get White or Black list
        if ($WAUConfig.WAU_UseWhiteList -eq 1) {
            Write-ToLog "WAU uses White List config"
            $toUpdate = Get-IncludedApps
            $UseWhiteList = $true
        }
        else {
            Write-ToLog "WAU uses Black List config"
            $toSkip = Get-ExcludedApps
        }

        #Fix and count the array if GPO List as ERROR handling!
        if ($GPOList) {
            if ($UseWhiteList) {
                if (-not $toUpdate) {
                    Write-ToLog "Critical: Whitelist doesn't exist in GPO, exiting..." "Red"
                    New-Item "$WorkingDir\logs\error.txt" -Value "Whitelist doesn't exist in GPO" -Force
                    Exit 1
                }
                foreach ($app in $toUpdate) { Write-ToLog "Include app ${app}" }
            }
            else {
                if (-not $toSkip) {
                    Write-ToLog "Critical: Blacklist doesn't exist in GPO, exiting..." "Red"
                    New-Item "$WorkingDir\logs\error.txt" -Value "Blacklist doesn't exist in GPO" -Force
                    Exit 1
                }
                foreach ($app in $toSkip) { Write-ToLog "Exclude app ${app}" }
            }
        }

        #Get outdated Winget packages
        Write-ToLog "Checking application updates on Winget Repository named '$($Script:WingetSourceCustom)' .." "yellow"
        $outdated = Get-WingetOutdatedApps -src $Script:WingetSourceCustom;

        #If something unusual happened or no update found
        if ($outdated -like "No update found.*") {
            Write-ToLog "$outdated" "cyan"
        }
        #Run only if $outdated is populated!
        else {
            #Log list of app to update
            foreach ($app in $outdated) {
                #List available updates
                $Log = "-> Available update : $($app.Name). Current version : $($app.Version). Available version : $($app.AvailableVersion)."
                $Log | Write-Host
                $Log | Out-File -FilePath $LogFile -Append
            }

            #Count good update installations
            $Script:InstallOK = 0

            #Trick under user context when -BypassListForUsers is used
            if ($IsSystem -eq $false -and $WAUConfig.WAU_BypassListForUsers -eq 1) {
                Write-ToLog "Bypass system list in user context is Enabled."
                $UseWhiteList = $false
                $toSkip = $null
            }

            #If White List
            if ($UseWhiteList) {
                #For each app, notify and update
                foreach ($app in $outdated) {
                    #if current app version is unknown, skip it
                    if ($($app.Version) -eq "Unknown") {
                        Write-ToLog "$($app.Name) : Skipped upgrade because current version is 'Unknown'" "Gray"
                    }
                    #if app is in "include list", update it
                    elseif ($toUpdate -contains $app.Id) {
                        Update-App $app
                    }
                    #if app with wildcard is in "include list", update it
                    elseif ($toUpdate | Where-Object { $app.Id -like $_ }) {
                        Write-ToLog "$($app.Name) is wildcard in the include list."
                        Update-App $app
                    }
                    #else, skip it
                    else {
                        Write-ToLog "$($app.Name) : Skipped upgrade because it is not in the included app list" "Gray"
                    }
                }
            }
            #If Black List or default
            else {
                #For each app, notify and update
                foreach ($app in $outdated) {
                    #if current app version is unknown, skip it
                    if ($($app.Version) -eq "Unknown") {
                        Write-ToLog "$($app.Name) : Skipped upgrade because current version is 'Unknown'" "Gray"
                    }
                    #if app is in "excluded list", skip it
                    elseif ($toSkip -contains $app.Id) {
                        Write-ToLog "$($app.Name) : Skipped upgrade because it is in the excluded app list" "Gray"
                    }
                    #if app with wildcard is in "excluded list", skip it
                    elseif ($toSkip | Where-Object { $app.Id -like $_ }) {
                        Write-ToLog "$($app.Name) : Skipped upgrade because it is *wildcard* in the excluded app list" "Gray"
                    }
                    # else, update it
                    else {
                        Update-App $app
                    }
                }
            }

            if ($InstallOK -gt 0) {
                Write-ToLog "$InstallOK apps updated ! No more update." "Green"
            }
        }

        if ($InstallOK -eq 0 -or !$InstallOK) {
            Write-ToLog "No new update." "Green"
        }

        #Test if _WAU-mods-postsys.ps1 exists: Mods for WAU (postsys) - if Network is active/any Winget is installed/running as SYSTEM _after_ SYSTEM updates
        if ($true -eq $IsSystem) {
            if (Test-Path "$Mods\_WAU-mods-postsys.ps1") {
                Write-ToLog "Running Mods (postsys) for WAU..." "Yellow"
                & "$Mods\_WAU-mods-postsys.ps1"
            }
        }

        #Check if user context is activated during system run
        if ($IsSystem -and ($WAUConfig.WAU_UserContext -eq 1)) {

            $UserContextTask = Get-ScheduledTask -TaskName 'Winget-AutoUpdate-UserContext' -ErrorAction SilentlyContinue

            $explorerprocesses = @(Get-CimInstance -Query "SELECT * FROM Win32_Process WHERE Name='explorer.exe'" -ErrorAction SilentlyContinue)
            If ($explorerprocesses.Count -eq 0) {
                Write-ToLog "No explorer process found / Nobody interactively logged on..."
            }
            Else {
                #Get Winget system apps to escape them before running user context
                Write-ToLog "User logged on, get a list of installed Winget apps in System context..."
                Get-WingetSystemApps -src $Script:WingetSourceCustom;

                #Run user context scheduled task
                Write-ToLog "Starting WAU in User context..."
                $null = $UserContextTask | Start-ScheduledTask -ErrorAction SilentlyContinue
                Exit 0
            }
        }
    }
#ST Anfang
	else {
	Write-ToLog "Critical: Winget Komponenten Fehlen" "red"
   	Install-Prerequisites
	$TestWinget = Get-WingetCmd
	if ($Winget) {

	Write-ToLog "Critical: Winget wurde Nachinstalliert und ist beim naechsten mal einsetzbar" "red"
	}
    else {
        Write-ToLog "Critical: Winget not installed or detected, exiting..." "red"
        New-Item "$WorkingDir\logs\error.txt" -Value "Winget not installed or detected" -Force
        Write-ToLog "End of process!" "Cyan"
        Exit 1
    }
 }
}
else{
	Write-ToLog "No Internet Connection"
	Write-ToLog "End of process!" "Cyan"
    Exit 1
}
#ST Ende

#End
Write-ToLog "End of process!" "Cyan"
Start-Sleep 3
