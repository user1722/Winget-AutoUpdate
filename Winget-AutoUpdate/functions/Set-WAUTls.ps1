#ST Sicherheit: TLS fuer Downloads aus PowerShell (Invoke-WebRequest, HttpWebRequest).
#Windows PowerShell 5.1 nutzt je nach .NET-Einstellung die Vorgabe von Windows ("SystemDefault") oder
#eine alte .NET-Vorgabe ("Ssl3, Tls"). Bisher wurde immer nur TLS 1.2 dazugeschaltet - aus
#"SystemDefault" wurde dadurch "nur TLS 1.2", TLS 1.3 war so nie moeglich.
#  - "SystemDefault": nichts aendern - Windows waehlt selbst (Windows 11 / Server 2022+: TLS 1.3,
#    Windows 10 / Server 2016 / 2019: TLS 1.2)
#  - alte .NET-Vorgabe: TLS 1.2 dazuschalten, TLS 1.3 nur wo Windows es kann (ab Build 20348 =
#    Server 2022 / Windows 11; Windows 10 und Server 2016/2019 haben kein TLS 1.3)
#  - vorhandene Protokolle werden wie bisher nicht abgeschaltet

function Set-WAUTls {
    $current = [int][Net.ServicePointManager]::SecurityProtocol
    if ($current -eq 0) { return }
    $wanted = $current -bor 3072
    if ([Environment]::OSVersion.Version.Build -ge 20348 -and [enum]::IsDefined([Net.SecurityProtocolType], 12288)) {
        $wanted = $wanted -bor 12288
    }
    if ($wanted -eq $current) { return }
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]$wanted }
    catch { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]($current -bor 3072) }
}
