# FLOW. NetworkReports.ps1
function Read-Network {
    if (-not (Get-Command Get-NetAdapter -ErrorAction SilentlyContinue)) {
        throw 'Get-NetAdapter недоступен в этой системе.'
    }
    'Сетевые адаптеры (без внешних запросов):'
    Get-NetAdapter -ErrorAction Stop | Sort-Object Name | ForEach-Object {
        "  $($_.Name) | $($_.Status) | $($_.LinkSpeed)"
    }
    if (Get-Command Get-NetRoute -ErrorAction SilentlyContinue) {
        'Маршруты IPv4 по умолчанию (эффективная метрика = метрика маршрута + метрика интерфейса):'
        $routes = @(Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue)
        $interfaces = @()
        try { $interfaces = @(Get-NetIPInterface -AddressFamily IPv4 -ErrorAction Stop) } catch {}
        if ($routes.Count -eq 0) { '  Не найдены или недоступны.' }
        $rows = foreach ($r in $routes) {
            $ipif = $interfaces | Where-Object { $_.InterfaceIndex -eq $r.InterfaceIndex } | Select-Object -First 1
            $ifMetric = if ($ipif) { [int]$ipif.InterfaceMetric } else { $null }
            $effective = if ($null -ne $ifMetric) { [int]$r.RouteMetric + $ifMetric } else { $null }
            [pscustomobject]@{
                Alias=$r.InterfaceAlias; Gateway=$r.NextHop
                RouteMetric=[int]$r.RouteMetric; InterfaceMetric=$ifMetric
                EffectiveMetric=$effective
            }
        }
        $rows | Sort-Object @{ Expression={ if ($null -eq $_.EffectiveMetric) { [int]::MaxValue } else { $_.EffectiveMetric } } } |
            ForEach-Object {
                if ($null -ne $_.EffectiveMetric) {
                    "  $($_.Alias) | шлюз $($_.Gateway) | маршрут $($_.RouteMetric) + интерфейс $($_.InterfaceMetric) = итоговая метрика $($_.EffectiveMetric)"
                } else {
                    "  $($_.Alias) | шлюз $($_.Gateway) | маршрут $($_.RouteMetric) + интерфейс н/д = итоговая метрика н/д"
                }
            }
    }
    'Это локальный снимок, не проверка доступности интернета.'
}
function Read-NetworkDiagnostics {
    'Проверка фактического сетевого доступа (только исходящие тестовые запросы):'
    try {
        $dnsServers = @(Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction Stop |
            Where-Object { $_.ServerAddresses -and $_.ServerAddresses.Count -gt 0 })
        if ($dnsServers.Count -eq 0) { 'DNS-серверы: не определены.' }
        foreach ($d in $dnsServers) {
            "DNS $($d.InterfaceAlias): $($d.ServerAddresses -join ', ')"
        }
    } catch { "DNS-серверы: сведения недоступны ($($_.Exception.Message))" }

    try {
        $resolved = @(Resolve-DnsName -Name 'example.com' -Type A -DnsOnly -QuickTimeout -ErrorAction Stop |
            Where-Object { $_.IPAddress } | Select-Object -ExpandProperty IPAddress -Unique)
        if ($resolved.Count -gt 0) { "DNS example.com: OK | $($resolved -join ', ')" }
        else { 'DNS example.com: ответ без IPv4-адреса.' }
    } catch { "DNS example.com: ОШИБКА | $($_.Exception.Message)" }

    try {
        $route = @(Find-NetRoute -RemoteIPAddress '1.1.1.1' -ErrorAction Stop |
            Where-Object { $_.PSObject.Properties['NextHop'] -and $_.PSObject.Properties['InterfaceAlias'] } |
            Select-Object -First 1)
        if ($route.Count -gt 0) {
            $ifMetric = $null
            try {
                $ipif = Get-NetIPInterface -InterfaceIndex $route[0].InterfaceIndex -AddressFamily IPv4 -ErrorAction Stop |
                    Select-Object -First 1
                if ($ipif) { $ifMetric = [int]$ipif.InterfaceMetric }
            } catch {}
            if ($null -ne $ifMetric) {
                $effective = [int]$route[0].RouteMetric + $ifMetric
                "Маршрут до 1.1.1.1: $($route[0].InterfaceAlias) | шлюз $($route[0].NextHop) | маршрут $($route[0].RouteMetric) + интерфейс $ifMetric = итоговая метрика $effective"
            } else {
                "Маршрут до 1.1.1.1: $($route[0].InterfaceAlias) | шлюз $($route[0].NextHop) | маршрут $($route[0].RouteMetric) + интерфейс н/д = итоговая метрика н/д"
            }
        } else { 'Маршрут до 1.1.1.1: не определён. Итоговая метрика: н/д.' }
    } catch { "Маршрут до 1.1.1.1: сведения недоступны ($($_.Exception.Message)). Итоговая метрика: н/д." }

    $client = $null
    $async = $null
    try {
        $client = New-Object Net.Sockets.TcpClient
        $async = $client.BeginConnect('1.1.1.1',443,$null,$null)
        $connected = $async.AsyncWaitHandle.WaitOne(2500,$false)
        if ($connected) {
            try {
                $client.EndConnect($async)
                'TCP 1.1.1.1:443: доступен.'
            } catch { "TCP 1.1.1.1:443: соединение не установлено ($($_.Exception.Message))" }
        } else {
            'TCP 1.1.1.1:443: таймаут после 2,5 секунд.'
        }
    } catch { "TCP 1.1.1.1:443: ошибка проверки ($($_.Exception.Message))" }
    finally {
        if ($async -and $async.AsyncWaitHandle) { $async.AsyncWaitHandle.Close() }
        if ($client) { $client.Close() }
    }
    'Проверка использует DNS example.com и TCP Cloudflare 1.1.1.1:443; она не меняет настройки сети.'
}
function Read-Vpn {
    $services = @(Get-Service -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -match 'amnezia|wireguard|zapret|windivert|hiddify'
    } | Sort-Object Name)
    if ($services.Count -eq 0) { 'Подходящие службы не обнаружены или недоступны.' }
    foreach ($svc in $services) { "Служба: $($svc.Name) | $($svc.Status)" }

    $drivers = @()
    $driverQueryError = $null
    try {
        $drivers = @(Get-CimInstance -ClassName Win32_SystemDriver -OperationTimeoutSec 5 |
            Where-Object { "$($_.Name) $($_.DisplayName) $($_.PathName)" -match '(?i)WinDivert' })
    } catch { $driverQueryError = $_.Exception.Message }

    $registered = @()
    $registryQueryError = $null
    try {
        $registered = @(Get-ChildItem -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services' -ErrorAction Stop |
            Where-Object { $_.PSChildName -match '(?i)WinDivert' } | ForEach-Object {
                $props = Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction SilentlyContinue
                [pscustomobject]@{ Name=$_.PSChildName; ImagePath=$props.ImagePath; Start=$props.Start; Type=$props.Type }
            })
    } catch { $registryQueryError = $_.Exception.Message }

    if ($drivers.Count -eq 0 -and $registered.Count -eq 0) {
        if ($driverQueryError -or $registryQueryError) {
            'WinDivert: проверка неполная; запрос CIM или реестра не удался.'
            if ($driverQueryError) { "  CIM: $driverQueryError" }
            if ($registryQueryError) { "  Реестр: $registryQueryError" }
        } else {
            'WinDivert: записи драйвера не найдены ни в CIM, ни в разделе служб реестра. Это не исключает сторонний или переименованный драйвер.'
        }
    } else {
        foreach ($d in $drivers) {
            "WinDivert: CIM $($d.Name) | состояние $($d.State) | запуск $($d.StartMode) | путь $($d.PathName)"
        }
        foreach ($reg in $registered) {
            $matchingCim = @($drivers | Where-Object { $_.Name -ieq $reg.Name })
            if ($matchingCim.Count -eq 0) {
                "WinDivert: реестр $($reg.Name) | запись зарегистрирована, состояние загрузки не подтверждено | Start=$($reg.Start) | Type=$($reg.Type) | путь $($reg.ImagePath)"
            }
        }
    }
    'Состояние служб и записей драйверов не гарантирует наличие или отсутствие VPN-трафика.'
    'Ни одна служба, драйвер или запись реестра не были изменены.'
}
