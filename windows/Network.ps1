# FLOW. Network inventory: local sockets and routes only.
function Format-FlowEndpoint([string]$Address,$Port) {
    if ($Address -match ':') { return "[$Address]:$Port" }
    return "$($Address):$Port"
}
function Get-FlowAddressScope([string]$Address) {
    $ip=$null
    if (-not [Net.IPAddress]::TryParse($Address,[ref]$ip)) { return 'не определён' }
    if ($ip.IsIPv4MappedToIPv6) { $ip=$ip.MapToIPv4() }
    if ([Net.IPAddress]::IsLoopback($ip)) { return 'loopback' }
    if ($ip.Equals([Net.IPAddress]::Any) -or $ip.Equals([Net.IPAddress]::IPv6Any)) { return 'все адреса' }
    $bytes=$ip.GetAddressBytes()
    if ($bytes.Length -eq 4) {
        if ($bytes[0] -eq 10 -or ($bytes[0] -eq 172 -and $bytes[1] -ge 16 -and $bytes[1] -le 31) -or ($bytes[0] -eq 192 -and $bytes[1] -eq 168)) { return 'частный' }
        if ($bytes[0] -eq 169 -and $bytes[1] -eq 254) { return 'link-local' }
        if ($bytes[0] -eq 100 -and $bytes[1] -ge 64 -and $bytes[1] -le 127) { return 'CGNAT' }
        if ($bytes[0] -ge 224 -or $bytes[0] -eq 0) { return 'специальный' }
    } else {
        if ($ip.IsIPv6LinkLocal) { return 'link-local' }
        if ($ip.IsIPv6Multicast) { return 'multicast' }
        if (($bytes[0] -band 254) -eq 252) { return 'частный IPv6' }
    }
    return 'прочий (не оценка репутации)'
}
function Get-FlowSocketOwner($owners,$socket) {
    $id=$socket.OwningProcess
    if ($null -eq $id -or -not $owners.ContainsKey([int]$id)) { return 'н/д' }
    $p=$owners[[int]$id]
    if ($socket.CreationTime -and $p.Started -and ([datetime]$socket.CreationTime).ToUniversalTime() -lt $p.Started.AddSeconds(-1)) { return 'PID мог измениться' }
    return $p.Name
}
function Read-FlowNetworkInventory {
    'СОЕДИНЕНИЯ И ПОРТЫ / локальный снимок IPv4 и IPv6'
    'Без DNS-разрешения удалённых адресов, сканирования портов или внешних запросов.'
    $owners=@{}
    foreach ($p in [Diagnostics.Process]::GetProcesses()) {
        try {
            $started=$null
            try { $started=$p.StartTime.ToUniversalTime() } catch {}
            $owners[$p.Id]=[pscustomobject]@{Name=$p.ProcessName;Started=$started}
        } catch {} finally { $p.Dispose() }
    }
    try {
        $tcp=@(Get-NetTCPConnection -ErrorAction Stop)
        $est=@($tcp | Where-Object State -eq 'Established')
        $listen=@($tcp | Where-Object State -eq 'Listen')
        "TCP: $($tcp.Count) записей | Established: $($est.Count) | Listen: $($listen.Count)"
        'Активные соединения: группы по PID (до 30):'
        foreach ($group in @($est | Group-Object OwningProcess | Sort-Object Count -Descending | Select-Object -First 30)) {
            $owner=Get-FlowSocketOwner $owners $group.Group[0]
            "  PID $($group.Name) | $owner | $($group.Count) соединений"
        }
        'TCP Established (до 100):'
        foreach ($c in @($est | Sort-Object OwningProcess,RemoteAddress,RemotePort | Select-Object -First 100)) {
            "  PID $($c.OwningProcess) $(Get-FlowSocketOwner $owners $c) | $(Format-FlowEndpoint $c.LocalAddress $c.LocalPort) -> $(Format-FlowEndpoint $c.RemoteAddress $c.RemotePort) | $(Get-FlowAddressScope $c.RemoteAddress)"
        }
        'TCP Listen (до 100):'
        foreach ($c in @($listen | Sort-Object LocalPort,LocalAddress | Select-Object -First 100)) {
            "  PID $($c.OwningProcess) $(Get-FlowSocketOwner $owners $c) | $(Format-FlowEndpoint $c.LocalAddress $c.LocalPort) | $(Get-FlowAddressScope $c.LocalAddress)"
        }
        if ($est.Count -gt 100 -or $listen.Count -gt 100) { 'Вывод TCP ограничен; итоговые количества включают все полученные записи.' }
    } catch { "TCP: сведения недоступны ($($_.Exception.Message))." }
    try {
        $udp=@(Get-NetUDPEndpoint -ErrorAction Stop)
        "UDP: $($udp.Count) локальных привязок (до 100; удалённый адрес этим API не определяется)."
        foreach ($c in @($udp | Sort-Object LocalPort,LocalAddress | Select-Object -First 100)) {
            "  PID $($c.OwningProcess) $(Get-FlowSocketOwner $owners $c) | $(Format-FlowEndpoint $c.LocalAddress $c.LocalPort) | $(Get-FlowAddressScope $c.LocalAddress)"
        }
    } catch { "UDP: сведения недоступны ($($_.Exception.Message))." }
    'IPv6 / адреса и маршруты по умолчанию:'
    try {
        $interfaces=@(Get-NetIPInterface -AddressFamily IPv6 -ErrorAction Stop)
        $addresses=@(Get-NetIPAddress -AddressFamily IPv6 -ErrorAction Stop)
        foreach ($a in @($addresses | Sort-Object InterfaceIndex,IPAddress | Select-Object -First 50)) {
            "  $($a.InterfaceAlias) | $($a.IPAddress)/$($a.PrefixLength) | $($a.AddressState) | $(Get-FlowAddressScope $a.IPAddress)"
        }
        if ($addresses.Count -gt 50) { '  Список адресов ограничен 50 записями.' }
        $routes=@(Get-NetRoute -AddressFamily IPv6 -DestinationPrefix '::/0' -ErrorAction SilentlyContinue)
        if ($routes.Count -eq 0) { '  Маршруты ::/0 не найдены или недоступны.' }
        foreach ($r in $routes) {
            $ifc=$interfaces | Where-Object InterfaceIndex -eq $r.InterfaceIndex | Select-Object -First 1
            $metric=if ($ifc) { [string]([long]$r.RouteMetric+[long]$ifc.InterfaceMetric) } else {'н/д'}
            "  ::/0 | $($r.InterfaceAlias) | шлюз $($r.NextHop) | итоговая метрика $metric"
        }
        '  Наличие IPv6-маршрута не подтверждает доступ в интернет или утечку VPN.'
    } catch { "IPv6: сведения недоступны ($($_.Exception.Message))." }
    'Имена процессов сопоставлены по PID на момент снимка; возможны гонки при завершении процессов. Listen/UDP не доказывают доступность порта извне: учитываются брандмауэр и маршрутизация.'
    'Адреса и PID остаются в локальном отчёте. Проверь отчёт перед отправкой.'
}
