#Uebernommen aus dem Original (Romanitho/Winget-AutoUpdate 2.9/2.11): Argumente pro App
#Sturcz: Get-ModsArguments ist eine eigene, zusaetzliche Funktion - Test-Mods bleibt unveraendert.

function ConvertTo-WingetArgumentArray {
    #Zerlegt eine Argumentzeile fuer winget in einzelne Argumente; beachtet "..." und '...'
    #Beispiel: '--locale "de-DE" --architecture x64' -> @('--locale', 'de-DE', '--architecture', 'x64')
    [CmdletBinding()]
    [OutputType([System.Object[]])]
    param(
        [Parameter(Mandatory = $false)]
        [string]$ArgumentString
    )

    if ([string]::IsNullOrWhiteSpace($ArgumentString)) {
        return @()
    }

    $ArgumentString = $ArgumentString.Trim()
    $pattern = '(?:"([^"]*)"|''([^'']*)''|(\S+))'

    try {
        $regex = [regex]::new($pattern)
        $regexMatches = $regex.Matches($ArgumentString)
        $result = @()
        foreach ($match in $regexMatches) {
            $value = if ($match.Groups[1].Success) { $match.Groups[1].Value }
            elseif ($match.Groups[2].Success) { $match.Groups[2].Value }
            else { $match.Groups[3].Value }
            if (-not [string]::IsNullOrWhiteSpace($value)) {
                $result += $value
            }
        }
        return $result
    }
    catch {
        Write-ToLog "Warning: Failed to parse arguments '$ArgumentString' - Error: $($_.Exception.Message)" "Yellow"
        Write-ToLog "Falling back to simple space split" "Yellow"
        return ($ArgumentString.Trim() -split '\s+')
    }
}

function Get-ModsArguments ($AppId) {
    #Liest <WAU>\mods\<AppId>-arguments.txt (Zeilen mit # und leere Zeilen werden ignoriert).
    #Gibt es fuer die App ein -override.txt oder -custom.txt, haben diese Vorrang: dann $null.
    $ModsDir = "$WorkingDir\mods"
    if ((Test-Path -LiteralPath "$ModsDir\$AppId-override.txt") -or (Test-Path -LiteralPath "$ModsDir\$AppId-custom.txt")) {
        return $null
    }
    $ArgsFile = "$ModsDir\$AppId-arguments.txt"
    if (-not (Test-Path -LiteralPath $ArgsFile)) {
        return $null
    }
    $lines = Get-Content -LiteralPath $ArgsFile | Where-Object { $_.Trim() -ne "" -and -not $_.TrimStart().StartsWith("#") }
    if ($lines) {
        return ($lines -join " ").Trim()
    }
    return $null
}
