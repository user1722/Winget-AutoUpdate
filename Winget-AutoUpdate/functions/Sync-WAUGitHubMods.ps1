#ST Sicherheit / Zuverlaessigkeit
#Gleicht den Mods-Ordner mit einem GitHub-Ordner ab (ersetzt den alten Block in Winget-Upgrade.ps1).
#  - Dateiliste ueber die GitHub-API; mit ETag (If-None-Match): unveraenderte Liste = Antwort 304,
#    die zaehlt nicht gegen das API-Limit (60 Abfragen/Stunde je oeffentlicher IP ohne Anmeldung)
#  - jede Datei wird gegen die Pruefsumme aus der API (git blob SHA-1) geprueft, bevor sie in den
#    Mods-Ordner kommt; abgebrochene Downloads oder alte Fassungen aus dem raw-Cache werden verworfen
#  - .ps1 wird vorher auf Syntaxfehler geprueft
#  - Download in einen geschuetzten Temp-Ordner, dann Austausch der fertigen Datei
#  - jeder Lauf vergleicht die lokalen Mods mit der Liste: lokal veraenderte Dateien werden durch die
#    GitHub-Fassung ersetzt (Meldung im Log)
#  - lokale Mods, die es auf GitHub nicht gibt, werden geloescht, wenn die Liste frisch ist oder
#    GitHub sie per 304 als unveraendert bestaetigt hat (nicht bei Limit oder Fehler)
#  - API nicht erreichbar oder Limit erreicht: vorhandene Mods bleiben unveraendert
#Rueckgabe: Ok (Liste verfuegbar), Downloaded, Deleted

function Get-WAUGitBlobSha {
    param([string]$Path)
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $header = [System.Text.Encoding]::ASCII.GetBytes(('blob {0}' -f $bytes.Length) + [char]0)
    $all = New-Object byte[] ($header.Length + $bytes.Length)
    [System.Array]::Copy($header, 0, $all, 0, $header.Length)
    [System.Array]::Copy($bytes, 0, $all, $header.Length, $bytes.Length)
    $sha1 = [System.Security.Cryptography.SHA1]::Create()
    try { return (($sha1.ComputeHash($all) | ForEach-Object { $_.ToString('x2') }) -join '') }
    finally { $sha1.Dispose() }
}

function Sync-WAUGitHubMods {
    param(
        [Parameter(Mandatory = $true)][string]$ModsUrl,
        [Parameter(Mandatory = $true)][string]$WAUPath
    )
    $result = [pscustomobject]@{ Ok = $false; Downloaded = 0; Deleted = 0 }

    # https://github.com/<owner>/<repo>/tree/<ref>/<pfad>
    if ($ModsUrl.TrimEnd('/') -notmatch '^https://github\.com/([^/]+)/([^/]+)/tree/([^/]+)/(.+)$') {
        Write-ToLog "GitHub mods: URL not understood: $ModsUrl" "Red"
        return $result
    }
    $ApiUrl = 'https://api.github.com/repos/{0}/{1}/contents/{2}?ref={3}' -f $Matches[1], $Matches[2], $Matches[4], $Matches[3]

    $ModsDir = Join-Path $WAUPath 'mods'
    $CacheFile = Join-Path $WAUPath 'config\github-mods.json'
    $AllowedPattern = '^(?:_WAU-[a-zA-Z0-9_-]+\.ps1|[a-zA-Z0-9._+\-]+-(?:install|preinstall|installed|notinstalled|override|custom|arguments|preuninstall|uninstall|uninstalled|upgrade)\.(?:ps1|txt))$'

    if (-not (Test-Path -LiteralPath $ModsDir)) { $null = New-Item -Path $ModsDir -ItemType Directory -Force }

    # Letzte bekannte Liste (fuer 304 und fuer Ausfaelle)
    $cache = $null
    if (Test-Path -LiteralPath $CacheFile) {
        try { $cache = Get-Content -LiteralPath $CacheFile -Raw | ConvertFrom-Json } catch { $cache = $null }
        if ($cache -and $cache.Url -ne $ApiUrl) { $cache = $null }
    }

    $listing = $null
    $fresh = $false
    $confirmed = $false
    try {
        if (-not (Get-Command Set-WAUTls -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'Set-WAUTls.ps1') }
        Set-WAUTls
        $req = [System.Net.HttpWebRequest]::Create($ApiUrl)
        $req.UserAgent = 'WAU-Updater'
        $req.Accept = 'application/vnd.github+json'
        $req.Timeout = 30000
        if ($cache -and $cache.ETag) { $req.Headers.Add('If-None-Match', [string]$cache.ETag) }
        $resp = $req.GetResponse()
        try {
            $reader = New-Object System.IO.StreamReader($resp.GetResponseStream())
            $json = $reader.ReadToEnd()
            $reader.Close()
            $etag = [string]$resp.Headers['ETag']
        }
        finally { $resp.Close() }
        # PS 5.1 gibt ein JSON-Array als ein Objekt weiter - erst zuweisen, dann aufzaehlen
        $parsed = $json | ConvertFrom-Json
        $items = @(foreach ($i in $parsed) { $i })
        $listing = @($items | Where-Object { $_.type -eq 'file' -and $_.name -match $AllowedPattern -and $_.sha -and $_.download_url } |
            ForEach-Object { [pscustomobject]@{ name = [string]$_.name; sha = [string]$_.sha; url = [string]$_.download_url } })
        $fresh = $true
        try {
            [pscustomobject]@{ Url = $ApiUrl; ETag = $etag; Saved = (Get-Date).ToString('o'); Files = $listing } |
                ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $CacheFile -Encoding UTF8
        }
        catch { Write-ToLog "GitHub mods: list cache not saved: $($_.Exception.Message)" "Yellow" }
        Write-ToLog "GitHub mods: list loaded ($($listing.Count) files)"
    }
    catch {
        $we = $_.Exception
        while ($we -and -not ($we -is [System.Net.WebException])) { $we = $we.InnerException }
        $code = 0
        if ($we -and $we.Response) { $code = [int]$we.Response.StatusCode }
        if ($code -eq 304 -and $cache) {
            $listing = @($cache.Files)
            $confirmed = $true
            Write-ToLog "GitHub mods: list unchanged (304)"
        }
        elseif ($code -eq 403 -or $code -eq 429) {
            Write-ToLog "GitHub mods: API rate limit ($code) - existing mods are kept" "Yellow"
            if ($cache) { $listing = @($cache.Files) }
        }
        else {
            Write-ToLog "GitHub mods: API error $code - existing mods are kept: $($_.Exception.Message)" "Red"
            if ($cache) { $listing = @($cache.Files) }
        }
    }
    if ($null -eq $listing) { return $result }
    $result.Ok = $true

    # Geaenderte/fehlende Dateien laden und pruefen
    $staging = $null
    foreach ($f in $listing) {
        if ($f.name -notmatch $AllowedPattern) { continue }
        $dest = Join-Path $ModsDir $f.name
        $localChange = $false
        if (Test-Path -LiteralPath $dest) {
            $localSha = Get-WAUGitBlobSha -Path $dest
            if ($localSha -eq $f.sha) { continue }
            # Entspricht die lokale Datei nicht der letzten bekannten GitHub-Fassung, wurde sie lokal veraendert
            $known = $null
            if ($cache) { $known = @($cache.Files | Where-Object { $_.name -eq $f.name }) | Select-Object -First 1 }
            if (-not $known -or [string]$known.sha -ne $localSha) { $localChange = $true }
        }
        if (-not $staging) {
            if (-not (Get-Command New-WAUSecureTempDir -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'New-WAUSecureTempDir.ps1') }
            $staging = New-WAUSecureTempDir -Prefix 'WAU-Mods'
        }
        $tmp = Join-Path $staging $f.name
        try {
            Invoke-WebRequest -Uri $f.url -OutFile $tmp -UseBasicParsing -UserAgent 'WAU-Updater' -ErrorAction Stop
            $sha = Get-WAUGitBlobSha -Path $tmp
            if ($sha -ne $f.sha) {
                Write-ToLog "GitHub mods: $($f.name) checksum differs (download incomplete or cache older) - old version kept" "Yellow"
                continue
            }
            if ($f.name -like '*.ps1') {
                $tokens = $null; $errors = $null
                $null = [System.Management.Automation.Language.Parser]::ParseFile($tmp, [ref]$tokens, [ref]$errors)
                if ($errors -and $errors.Count -gt 0) {
                    Write-ToLog "GitHub mods: $($f.name) has syntax errors - not used: $($errors[0].Message)" "Red"
                    continue
                }
            }
            Copy-Item -LiteralPath $tmp -Destination $dest -Force -ErrorAction Stop
            if ($localChange) { Write-ToLog "GitHub mods: $($f.name) was changed locally - replaced by the GitHub version" "Yellow" }
            else { Write-ToLog "GitHub mods: updated $($f.name)" }
            $result.Downloaded++
        }
        catch { Write-ToLog "GitHub mods: download of $($f.name) failed: $($_.Exception.Message)" "Red" }
    }
    if ($staging) { Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue }

    # Loeschen nur mit frischer oder per 304 bestaetigter, nicht leerer Liste
    if (($fresh -or $confirmed) -and $listing.Count -gt 0) {
        $names = @($listing | ForEach-Object { $_.name })
        foreach ($local in @(Get-ChildItem -LiteralPath $ModsDir -File -ErrorAction SilentlyContinue)) {
            if ($local.Name -match $AllowedPattern -and $names -notcontains $local.Name) {
                Remove-Item -LiteralPath $local.FullName -Force -ErrorAction SilentlyContinue
                Write-ToLog "GitHub mods: removed $($local.Name) (not on GitHub)"
                $result.Deleted++
            }
        }
    }
    return $result
}
