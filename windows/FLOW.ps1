# FLOW. Windows 0.6.3-preview
# Local, manual, allowlisted workflows. No installation or automatic execution.
# Windows PowerShell 5.1, Windows Forms.
[CmdletBinding()]
param([switch]$Check, [switch]$SmokeTest, [switch]$MonitorSmokeTest, [switch]$ProcessSmokeTest, [switch]$SnapshotSmokeTest, [switch]$StorageSmokeTest)
$ErrorActionPreference = 'Stop'
$script:FlowVersion = '0.6.3-preview'
if ($Check) {
    Write-Output "FLOW. Windows $script:FlowVersion - script parsed."
    return
}
if ($env:OS -ne 'Windows_NT') { throw 'Windows is required.' }
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$NL = [Environment]::NewLine
$bg = [Drawing.Color]::FromArgb(18,19,23)
$panel = [Drawing.Color]::FromArgb(28,30,35)
$fg = [Drawing.Color]::FromArgb(224,227,233)
$muted = [Drawing.Color]::FromArgb(150,155,165)
$accent = [Drawing.Color]::FromArgb(120,56,65)

function Format-Size([double]$bytes) {
    if ($bytes -ge 1GB) { return ('{0:N2} ГБ' -f ($bytes / 1GB)) }
    if ($bytes -ge 1MB) { return ('{0:N1} МБ' -f ($bytes / 1MB)) }
    if ($bytes -ge 1KB) { return ('{0:N1} КБ' -f ($bytes / 1KB)) }
    return ('{0:N0} Б' -f $bytes)
}
function Get-DownloadsPath {
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    $guid = '{374DE290-123F-4565-9164-39C4925E467B}'
    try {
        $p = (Get-ItemProperty -LiteralPath $key -Name $guid -ErrorAction Stop).$guid
        if ($p) { return [Environment]::ExpandEnvironmentVariables($p) }
    } catch {}
    return (Join-Path $env:USERPROFILE 'Downloads')
}
function Test-IsRootPath([string]$Path) {
    try {
        $full = [IO.Path]::GetFullPath($Path)
        return ($full -match '^[A-Za-z]:\\?$' -or $full -match '^\\\\[^\\]+\\[^\\]+\\?$')
    } catch { return $false }
}
function Get-FolderFiles {
    $full=[IO.Path]::GetFullPath($script:scanPath)
    if ($script:scanPath -notmatch '^[A-Za-z]:\\' -or $full.Substring(2).Contains(':')) {throw 'Только локальные папки фиксированных дисков.'}
    if ((New-Object IO.DriveInfo([IO.Path]::GetPathRoot($full))).DriveType -ne 'Fixed') {throw 'Только фиксированные диски.'}
    $root=[IO.Path]::GetPathRoot($full)
    $current=$root
    $parts=@($full.Substring($root.Length).Split('\') | Where-Object {$_})
    foreach ($part in @('')+$parts) {
        if ($part) {$current=Join-Path $current $part}
        $entry=Get-Item -LiteralPath $current -Force -ErrorAction Stop
        if (-not $entry.PSIsContainer -or (([int]$entry.Attributes -band 0x441400) -ne 0)) {throw 'Ссылочные и облачные папки исключены.'}
    }
    # Read-only, non-recursive and bounded. Skip system and offline files.
    $all = @(Get-ChildItem -LiteralPath $script:scanPath -File -Force -ErrorAction Stop | Select-Object -First 2001)
    $script:folderLimitReached = ($all.Count -gt 2000)
    if ($script:folderLimitReached) { $all = @($all | Select-Object -First 2000) }
    $script:folderSkippedSystem = @($all | Where-Object {
        (($_.Attributes -band [IO.FileAttributes]::System) -ne 0) -or
        ($_.Name -match '^(?i:pagefile|swapfile|hiberfil)\.sys$|^(?i:DumpStack).*\.log(?:\.tmp)?$|^\.GamingRoot$')
    })
    $script:folderSkippedLinks=@($all | Where-Object {([int]$_.Attributes -band 0x441400) -ne 0})
    $files = @($all | Where-Object {
        (([int]$_.Attributes -band 0x441404) -eq 0) -and
        ($_.Name -notmatch '^(?i:pagefile|swapfile|hiberfil)\.sys$|^(?i:DumpStack).*\.log(?:\.tmp)?$|^\.GamingRoot$')
    })
    return @($files)
}
function Get-FolderScanNotes {
    $notes = New-Object System.Collections.Generic.List[string]
    if (Test-IsRootPath $script:scanPath) {
        [void]$notes.Add('Предупреждение: выбран корень диска. Анализируются только файлы в корне, без вложенных папок.')
    }
    if ($script:folderSkippedSystem.Count -gt 0) {
        $names = @($script:folderSkippedSystem | Select-Object -ExpandProperty Name)
        [void]$notes.Add("Пропущено системных/служебных файлов: $($names.Count) ($($names -join ', ')).")
    }
    if ($script:folderSkippedLinks.Count -gt 0) {
        [void]$notes.Add("Пропущено ссылочных/облачных файлов: $($script:folderSkippedLinks.Count).")
    }
    if ($script:folderLimitReached) {
        [void]$notes.Add('Ограничение: просмотрены первые 2000 файлов; результат неполный.')
    }
    return $notes.ToArray()
}
function Get-GroupName($ext) {
    switch -Regex ($ext.ToLowerInvariant()) {
        '^\.(jpg|jpeg|png|webp|gif|heic|bmp|tiff|svg)$' { return 'Изображения' }
        '^\.(mp4|mkv|avi|mov|webm|wmv)$' { return 'Видео' }
        '^\.(mp3|wav|flac|m4a|ogg)$' { return 'Аудио' }
        '^\.(pdf|docx?|xlsx?|pptx?|txt|rtf|odt|csv)$' { return 'Документы' }
        '^\.(zip|rar|7z|gz|tar)$' { return 'Архивы' }
        '^\.(exe|msi|msix)$' { return 'Установщики' }
        '^\.(html|htm|mhtml|mht)$' { return 'Веб' }
        '^\.(url|webloc)$' { return 'Ссылки' }
        '^\.(ps1|bat|cmd|js|py|css|json)$' { return 'Код' }
        default { return 'Прочее' }
    }
}
function Read-System {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -OperationTimeoutSec 5
    $cpuInfo = @(Get-CimInstance -ClassName Win32_Processor -OperationTimeoutSec 5)
    $cpu = @($cpuInfo | Select-Object -ExpandProperty Name)
    $cpuLoads = @($cpuInfo | Where-Object { $null -ne $_.LoadPercentage } | Select-Object -ExpandProperty LoadPercentage)
    $cpuLoad = if ($cpuLoads.Count -gt 0) { "$([Math]::Round((($cpuLoads | Measure-Object -Average).Average),0)) %" } else { 'н/д' }
    $total = [double]$os.TotalVisibleMemorySize * 1024
    $free = [double]$os.FreePhysicalMemory * 1024
    $lastBoot = ([datetime]$os.LastBootUpTime).ToString('dd.MM.yyyy HH:mm:ss')
    @(
        "Windows: $($os.Caption) / $($os.Version)"
        "Процессор: $($cpu -join '; ')"
        "Загрузка CPU (оценка WMI): $cpuLoad"
        "ОЗУ: $(Format-Size ($total-$free)) занято / $(Format-Size $total)"
        "Последняя загрузка Windows: $lastBoot"
        "Время работы: $([Math]::Round(((Get-Date)-$os.LastBootUpTime).TotalHours,1)) ч"
    )
}
function Read-Disks {
    $drives = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' })
    foreach ($d in $drives) {
        try {
            if ($d.IsReady) {
                $pct = if ($d.TotalSize -gt 0) { [Math]::Round(100*$d.AvailableFreeSpace/$d.TotalSize,1) } else { 0 }
                $tag = if ($pct -lt 10) { ' | Мало места' } else { '' }
                "$($d.Name)  свободно $(Format-Size $d.AvailableFreeSpace) из $(Format-Size $d.TotalSize) ($pct %)$tag"
            }
        } catch { "$($d.Name)  недоступен" }
    }
}
function Read-Processes {
    Get-Process -ErrorAction SilentlyContinue | Sort-Object WorkingSet64 -Descending |
        Select-Object -First 12 | ForEach-Object {
            '{0,-28} PID {1,-7} RAM {2}' -f $_.ProcessName,$_.Id,(Format-Size $_.WorkingSet64)
        }
}
function Read-ProcessesByApp {
    $groups = @(Get-Process -ErrorAction SilentlyContinue | Group-Object -Property ProcessName | ForEach-Object {
        $total = ($_.Group | Measure-Object -Property WorkingSet64 -Sum).Sum
        [pscustomobject]@{ Name=$_.Name; Count=$_.Count; Total=[double]$total }
    } | Sort-Object Total -Descending | Select-Object -First 15)
    'Суммарная память процессов, сгруппированных по имени приложения:'
    foreach ($g in $groups) {
        '{0,-28} {1,2} процессов | RAM {2}' -f $g.Name,$g.Count,(Format-Size $g.Total)
    }
    'Это сумма рабочих наборов процессов, а не уникальная физическая память.'
}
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
function Read-Folder {
    $files = @(Get-FolderFiles)
    "Папка: $script:scanPath"
    foreach ($note in (Get-FolderScanNotes)) { $note }
    $sum = ($files | Measure-Object Length -Sum).Sum
    "Файлов: $($files.Count) | размер: $(Format-Size $sum)"
    'Крупнейшие файлы среди просмотренных:'
    $files | Sort-Object Length -Descending | Select-Object -First 15 | ForEach-Object {
        '  {0} ({1:N0} Б) | {2}' -f (Format-Size $_.Length),$_.Length,$_.Name
    }
}
function Read-Duplicates {
    $files = @(Get-FolderFiles)
    "Папка: $script:scanPath"
    foreach ($note in (Get-FolderScanNotes)) { $note }
    'Сравнение SHA-256 по точному размеру в байтах. Файлы не изменяются.'
    $incomplete=[bool]($script:folderLimitReached -or $script:folderSkippedLinks.Count -gt 0)
    $rounded = @($files | Group-Object -Property { Format-Size $_.Length } | Where-Object {
        $_.Count -gt 1 -and @($_.Group | Select-Object -ExpandProperty Length -Unique).Count -gt 1
    })
    if ($rounded.Count -gt 0) {
        'Одинаково округляются, но различаются по числу байт:'
        foreach ($g in $rounded) {
            "  Отображаемый размер: $($g.Name)"
            foreach ($item in @($g.Group | Sort-Object Length,Name)) {
                "    $($item.Length) Б | $($item.Name)"
            }
        }
    }
    $sameSize = @($files | Group-Object -Property Length | Where-Object { $_.Count -gt 1 })
    if ($sameSize.Count -eq 0) {
        "Проверено файлов: $($files.Count) | групп одинакового точного размера: 0"
        'Равенство проверяется по числу байт, а не по округлённому размеру в МБ.'
        if ($incomplete) { 'Дубликаты не обнаружены в доступной части; выборка неполная из-за ограничений или пропусков.' }
        else { 'Кандидатов для хеширования нет. Дубликаты не найдены.' }
        return
    }
    $candidates = @($sameSize | ForEach-Object { $_.Group })
    $tooLarge = @($candidates | Where-Object { $_.Length -gt 536870912 })
    $eligible = @($candidates | Where-Object { $_.Length -le 536870912 })
    if ($tooLarge.Count -gt 0) {
        $incomplete=$true
        "Пропущено файлов больше 512 МБ: $($tooLarge.Count)"
    }
    $candidates = @($eligible | Select-Object -First 500)
    if ($eligible.Count -gt 500) {
        $incomplete=$true
        'ВНИМАНИЕ: ограничение 500 кандидатов, выборка неполная.'
    }
    "Файлов-кандидатов для хеширования: $($candidates.Count)"
    $hashes = @{}
    $failed = 0
    $hashed = 0
    $totalRead = 0L
    $clock = [Diagnostics.Stopwatch]::StartNew()
    foreach ($file in $candidates) {
        try {
            if ($clock.Elapsed.TotalSeconds -ge 180 -or $totalRead+$file.Length -gt 4GB) {
                $incomplete=$true
                'ВНИМАНИЕ: достигнут лимит 180 секунд или 4 ГиБ чтения; выборка неполная.'
                break
            }
            $fresh = Get-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
            if (([int]$fresh.Attributes -band 0x441404) -ne 0 -or $fresh.Length -ne $file.Length) {
                $failed++;$incomplete=$true
                continue
            }
            $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256 -ErrorAction Stop).Hash
            $totalRead += $file.Length
            $hashed++
            if (-not $hashes.ContainsKey($hash)) { $hashes[$hash] = New-Object System.Collections.ArrayList }
            [void]$hashes[$hash].Add($file)
        } catch {
            $failed++;$incomplete=$true
            "Не удалось прочитать: $($file.Name) | $($_.Exception.Message)"
        }
    }
    $dupes = @($hashes.GetEnumerator() | Where-Object { $_.Value.Count -gt 1 } | Sort-Object { $_.Value[0].Name })
    if ($dupes.Count -eq 0) {
        if ($incomplete) { 'Полные дубликаты не обнаружены в проверенной части; поиск неполный.' }
        else { 'Полных дубликатов по SHA-256 не найдено.' }
    }
    foreach ($group in $dupes) {
        $items = @($group.Value)
        $bytes = [long]$items[0].Length
        "Одинаковое содержимое: $($items.Count) файла(ов) | $(Format-Size $bytes) ($bytes Б) | SHA-256 $($group.Key.Substring(0,12))…"
        foreach ($item in $items) { "  $($item.Name)" }
    }
    "Групп дубликатов: $($dupes.Count) | хешировано файлов: $hashed | прочитано: $(Format-Size $totalRead) | ошибок чтения: $failed"
    if ($incomplete) { 'ВНИМАНИЕ: поиск неполный. Отсутствие найденных совпадений не доказывает отсутствие дубликатов во всей папке.' }
    'Это только отчёт. Жёсткие ссылки и изменения между проверкой метаданных и чтением полностью не исключаются; для расширенного поиска используй «Файлы / Дубликаты».'
    'Удаление и перемещение не выполняются.'
}
function Read-SortPlan {
    $files = @(Get-FolderFiles)
    "Папка: $script:scanPath"
    foreach ($note in (Get-FolderScanNotes)) { $note }
    'Предложение по сортировке. Файлы НЕ перемещаются.'
    if ($files.Count -gt 2000) {
        'Ограничение: план только для первых 2000 файлов.'
        $files = @($files | Select-Object -First 2000)
    }
    if ($files.Count -eq 0) { 'Нет файлов.'; return }
    $files | Group-Object -Property { Get-GroupName $_.Extension } |
        Sort-Object Name | ForEach-Object {
            $size = ($_.Group | Measure-Object Length -Sum).Sum
            "  $($_.Name): $($_.Count) файлов / $(Format-Size $size)"
            $_.Group | Select-Object -First 4 | ForEach-Object { "    $($_.Name)" }
            if ($_.Count -gt 4) { "    ... ещё $($_.Count-4)" }
        }
}
. (Join-Path $PSScriptRoot 'Events.ps1')
. (Join-Path $PSScriptRoot 'Hardware.ps1')
. (Join-Path $PSScriptRoot 'Security.ps1')
. (Join-Path $PSScriptRoot 'Evidence.ps1')
. (Join-Path $PSScriptRoot 'Network.ps1')
$tasks = @(
    @{ Title='Система и память'; Run={ Read-System } }
    @{ Title='Свободное место на дисках'; Run={ Read-Disks } }
    @{ Title='Топ процессов по памяти'; Run={ Read-Processes } }
    @{ Title='Память по приложениям'; Run={ Read-ProcessesByApp } }
    @{ Title='Сеть и маршруты'; Run={ Read-Network } }
    @{ Title='AmneziaWG / Zapret / WinDivert'; Run={ Read-Vpn } }
    @{ Title='DNS и доступность интернета'; Run={ Read-NetworkDiagnostics } }
    @{ Title='Крупные файлы в папке'; Run={ Read-Folder } }
    @{ Title='План сортировки папки'; Run={ Read-SortPlan } }
    @{ Title='Поиск дубликатов SHA-256'; Run={ Read-Duplicates } }
    @{ Title='Сбои и события Windows'; Run={ Read-FlowEvents } }
    @{ Title='Паспорт оборудования'; Run={ Read-FlowHardware } }
    @{ Title='Автозапуск и программы'; Run={ Read-FlowStartupAudit } }
    @{ Title='Подозрительные процессы'; Run={ Read-FlowSuspiciousProcesses } }
    @{ Title='Соединения, порты и IPv6'; Run={ Read-FlowNetworkInventory } }
)
$script:scanPath = Get-DownloadsPath
$script:busy = $false
$script:queue = @()
$script:position = 0
$script:failed = 0
$script:cancel = $false
$script:runHistory = New-Object System.Collections.ArrayList
$script:currentHistory = -1
$form = New-Object Windows.Forms.Form
$form.Text = "FLOW. / Windows $script:FlowVersion"
$form.StartPosition = 'CenterScreen'
$form.Size = New-Object Drawing.Size(1060,690)
$form.MinimumSize = New-Object Drawing.Size(840,590)
$form.BackColor = $bg
$form.ForeColor = $fg
$form.Font = New-Object Drawing.Font('Segoe UI',10)
$form.AutoScaleMode = 'Dpi'

function New-Button([string]$label,[int]$width) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $label
    $b.Width = $width
    $b.Height = 34
    $b.FlatStyle = 'Flat'
    $b.FlatAppearance.BorderSize = 0
    $b.BackColor = $panel
    $b.ForeColor = $fg
    $b.Margin = New-Object Windows.Forms.Padding(3)
    return $b
}
function New-Label([string]$value) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $value
    $l.AutoSize = $true
    $l.ForeColor = $muted
    return $l
}
. (Join-Path $PSScriptRoot 'Monitor.ps1')
. (Join-Path $PSScriptRoot 'Processes.ps1')
. (Join-Path $PSScriptRoot 'Snapshots.ps1')
. (Join-Path $PSScriptRoot 'Plans.ps1')
. (Join-Path $PSScriptRoot 'Storage.ps1')
if ($StorageSmokeTest) {
    try { Show-FlowDiskScan -Test } finally { $form.Dispose() }
    return
}
if ($SnapshotSmokeTest) {
    try { Show-FlowSnapshots -Test } finally { $form.Dispose() }
    return
}
if ($ProcessSmokeTest) {
    try { Show-FlowProcesses -Test } finally { $form.Dispose() }
    return
}
if ($MonitorSmokeTest) {
    try { Show-FlowMonitor -Test } finally { $form.Dispose() }
    return
}
$root = New-Object Windows.Forms.TableLayoutPanel
$root.Dock = 'Fill'
$root.Padding = New-Object Windows.Forms.Padding(12)
$root.ColumnCount = 1
$root.RowCount = 4
[void]$root.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
foreach ($h in @(46,45)) { [void]$root.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$h))) }
[void]$root.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
[void]$root.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',36)))
$form.Controls.Add($root)
$title = New-Label 'FLOW.    /    СЦЕНАРИИ'
$title.Font = New-Object Drawing.Font('Segoe UI',18)
$title.ForeColor = $fg
$title.Anchor = 'Left'
$titleBar = New-Object Windows.Forms.TableLayoutPanel
$titleBar.Dock = 'Fill'
$titleBar.ColumnCount = 5
$titleBar.RowCount = 1
[void]$titleBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
[void]$titleBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',160)))
[void]$titleBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',140)))
[void]$titleBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',130)))
[void]$titleBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',115)))
$titleBar.Controls.Add($title,0,0)
$monitor = New-Button 'Мониторинг' 150
$monitor.BackColor = $accent
$monitor.Anchor = 'Right'
$titleBar.Controls.Add($monitor,1,0)
$processes = New-Button 'Процессы' 130
$processes.Anchor = 'Right'
$titleBar.Controls.Add($processes,2,0)
$snapshots = New-Button 'Снимки' 120
$snapshots.Anchor = 'Right'
$titleBar.Controls.Add($snapshots,3,0)
$storage = New-Button 'Файлы' 105
$storage.Anchor = 'Right'
$titleBar.Controls.Add($storage,4,0)
$storage.Add_Click({
    try { Show-FlowDiskScan -Owner $form }
    catch { [void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'FLOW. / Файлы') }
})
$snapshots.Add_Click({
    try { Show-FlowSnapshots -Owner $form }
    catch { [void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'FLOW. / Снимки') }
})
$processes.Add_Click({
    try { Show-FlowProcesses -Owner $form }
    catch { [void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'FLOW. / Процессы') }
})
$root.Controls.Add($titleBar,0,0)
$monitor.Add_Click({
    try { Show-FlowMonitor -Owner $form }
    catch { [void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'FLOW. / Мониторинг') }
})
$bar = New-Object Windows.Forms.FlowLayoutPanel
$bar.Dock = 'Fill'
$bar.WrapContents = $false
$run = New-Button 'Запустить' 120
$run.BackColor = $accent
$stop = New-Button 'Остановить' 115
$stop.Enabled = $false
$copy = New-Button 'Копировать отчёт' 150
$save = New-Button 'Сохранить отчёт' 150
$clear = New-Button 'Очистить' 100
$history = New-Button 'История' 100
$bar.Controls.AddRange(@($run,$stop,$copy,$save,$clear,$history))
$root.Controls.Add($bar,0,1)

$body = New-Object Windows.Forms.TableLayoutPanel
$body.Dock = 'Fill'
$body.ColumnCount = 2
$body.RowCount = 1
[void]$body.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',300)))
[void]$body.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
[void]$body.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
$root.Controls.Add($body,0,2)
$left = New-Object Windows.Forms.TableLayoutPanel
$left.Dock = 'Fill'
$left.BackColor = $panel
$left.Padding = New-Object Windows.Forms.Padding(10)
$left.ColumnCount = 1
$left.RowCount = 7
[void]$left.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
foreach ($height in @(25,42,24)) { [void]$left.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$height))) }
[void]$left.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
foreach ($height in @(24,44,38)) { [void]$left.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$height))) }
$body.Controls.Add($left,0,0)
$left.Controls.Add((New-Label 'ГОТОВЫЕ СЦЕНАРИИ'),0,0)
$preset = New-Object Windows.Forms.ComboBox
$preset.Dock = 'Top'
$preset.DropDownStyle = 'DropDownList'
$preset.BackColor = $bg
$preset.ForeColor = $fg
[void]$preset.Items.AddRange(@('Снимок компьютера','Проблемы с VPN / сетью','Разбор загрузок','Полная диагностика','Сбои Windows','Оборудование','Безопасность','Свой набор'))
$left.Controls.Add($preset,0,1)
$left.Controls.Add((New-Label 'ШАГИ (В ПОРЯДКЕ ВЫПОЛНЕНИЯ)'),0,2)
$checks = New-Object Windows.Forms.CheckedListBox
$checks.Dock = 'Fill'
$checks.CheckOnClick = $true
$checks.BorderStyle = 'None'
$checks.BackColor = $panel
$checks.ForeColor = $fg
$checks.IntegralHeight = $false
foreach ($t in $tasks) { [void]$checks.Items.Add($t.Title) }
$left.Controls.Add($checks,0,3)
$left.Controls.Add((New-Label 'ПАПКА ДЛЯ АНАЛИЗА'),0,4)
$pathLabel = New-Object Windows.Forms.Label
$pathLabel.Dock = 'Fill'
$pathLabel.ForeColor = $fg
$pathLabel.Text = $script:scanPath
$left.Controls.Add($pathLabel,0,5)
$folderBar = New-Object Windows.Forms.FlowLayoutPanel
$folderBar.Dock = 'Fill'
$folderBar.WrapContents = $false
$choose = New-Button 'Выбрать' 110
$open = New-Button 'Открыть' 110
$folderBar.Controls.AddRange(@($choose,$open))
$left.Controls.Add($folderBar,0,6)

$output = New-Object Windows.Forms.TextBox
$output.Dock = 'Fill'
$output.Multiline = $true
$output.ReadOnly = $true
$output.ScrollBars = 'Both'
$output.WordWrap = $false
$output.BackColor = $bg
$output.ForeColor = $fg
$output.BorderStyle = 'FixedSingle'
$output.Font = New-Object Drawing.Font('Consolas',10)
$body.Controls.Add($output,1,0)
$status = New-Label 'Готово. Только чтение. Ничего не запускается автоматически.'
$status.Anchor = 'Left'
$root.Controls.Add($status,0,3)

function Add-Log([string]$line) {
    $output.AppendText($line + $NL)
}
$script:settingPreset = $false
$preset.Add_SelectedIndexChanged({
    if ($script:settingPreset) { return }
    $indices = switch ($preset.SelectedIndex) {
        0 { @(0,1,2,3) }
        1 { @(4,5,6,14) }
        2 { @(7,8,9) }
        3 { @(0..14) }
        4 { @(10) }
        5 { @(11) }
        6 { @(12,13,14) }
        default { return }
    }
    $script:settingPreset = $true
    try {
        for ($i=0;$i -lt $tasks.Count;$i++) { $checks.SetItemChecked($i,($indices -contains $i)) }
    } finally { $script:settingPreset = $false }
})
$checks.Add_ItemCheck({
    if (-not $script:settingPreset -and -not $script:busy) {
        $script:settingPreset = $true
        try { $preset.SelectedIndex = 7 } finally { $script:settingPreset = $false }
    }
})
$preset.SelectedIndex = 0
$choose.Add_Click({
    $dialog = New-Object Windows.Forms.FolderBrowserDialog
    $dialog.Description = 'Выберите папку для анализа без изменения файлов'
    $dialog.ShowNewFolderButton = $false
    if (Test-Path -LiteralPath $script:scanPath -PathType Container) { $dialog.SelectedPath = $script:scanPath }
    try {
        if ($dialog.ShowDialog($form) -eq 'OK') {
            $script:scanPath = $dialog.SelectedPath
            $pathLabel.Text = if (Test-IsRootPath $script:scanPath) { "$($script:scanPath)  [корень диска]" } else { $script:scanPath }
        }
    } finally { $dialog.Dispose() }
})
$open.Add_Click({
    try {
        if (-not (Test-Path -LiteralPath $script:scanPath -PathType Container)) { throw 'Папка недоступна.' }
        # Open a folder only, never a file or a user-supplied command.
        $info = New-Object Diagnostics.ProcessStartInfo
        $info.FileName = $script:scanPath
        $info.UseShellExecute = $true
        [void][Diagnostics.Process]::Start($info)
    } catch { [void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'FLOW.') }
})
$copy.Add_Click({
    try {
        if ($output.TextLength -gt 0) { [Windows.Forms.Clipboard]::SetText($output.Text); $status.Text='Отчёт скопирован.' }
    } catch { $status.Text = 'Не удалось скопировать отчёт.' }
})
$save.Add_Click({
    if ($output.TextLength -eq 0) { return }
    $dialog = New-Object Windows.Forms.SaveFileDialog
    $dialog.Filter = 'Текстовый отчёт (*.txt)|*.txt'
    $dialog.DefaultExt = 'txt'
    $dialog.AddExtension = $true
    $dialog.OverwritePrompt = $true
    $dialog.FileName = 'FLOW-report-' + (Get-Date -Format 'yyyy-MM-dd-HHmmss') + '.txt'
    try {
        if ($dialog.ShowDialog($form) -eq 'OK') {
            # Never overwrite, even after a save-dialog race.
            $stream = [IO.File]::Open($dialog.FileName,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write)
            try {
                $bytes = [Text.Encoding]::UTF8.GetBytes($output.Text)
                $stream.Write($bytes,0,$bytes.Length)
            } finally { $stream.Dispose() }
            $status.Text = 'Отчёт сохранён.'
        }
    } catch { [void][Windows.Forms.MessageBox]::Show($form,('Не сохранено: '+$_.Exception.Message),'FLOW.') }
    finally { $dialog.Dispose() }
})
$clear.Add_Click({ $output.Clear(); $status.Text='Журнал очищен.' })
$history.Add_Click({
    if ($script:runHistory.Count -eq 0) {
        [void][Windows.Forms.MessageBox]::Show($form,'В этой сессии запусков ещё не было. История хранится только до закрытия FLOW.','История FLOW.')
        return
    }
    $lines = foreach ($entry in @($script:runHistory | Select-Object -Last 20)) {
        $finished = if ($entry.Finished) { $entry.Finished.ToString('HH:mm:ss') } else { 'выполняется' }
        "[$($entry.Started.ToString('HH:mm:ss'))–$finished] $($entry.Scenario) | шагов: $($entry.Steps) | ошибок: $($entry.Errors) | $($entry.Result)"
        "  $($entry.TaskNames -join ', ')"
    }
    [void][Windows.Forms.MessageBox]::Show($form,($lines -join $NL), 'История запусков (текущий сеанс)')
})
$timer = New-Object Windows.Forms.Timer
$timer.Interval = 100
function Set-Busy([bool]$value) {
    $script:busy = $value
    foreach ($c in @($run,$preset,$checks,$choose,$open,$clear,$copy,$save,$history,$monitor,$processes,$snapshots,$storage)) { $c.Enabled = -not $value }
    $stop.Enabled = $value
}
function Finish-Run {
    $timer.Stop()
    $done = if ($script:cancel) { 'Остановлено между шагами' } else { 'Выполнение завершено' }
    Add-Log ''
    Add-Log "[$done] Ошибок: $script:failed. Системные настройки не изменялись."
    if ($script:currentHistory -ge 0) {
        $entry = $script:runHistory[$script:currentHistory]
        $entry.Finished = Get-Date
        $entry.Errors = $script:failed
        $entry.Result = $done
    }
    $status.Text = "$done | ошибок: $script:failed"
    Set-Busy $false
}
$run.Add_Click({
    if ($script:busy) { return }
    $script:queue = @($checks.CheckedIndices | ForEach-Object { [int]$_ } | Sort-Object)
    if ($script:queue.Count -eq 0) { $status.Text='Выберите хотя бы один шаг.'; return }
    $folderTasksSelected = @($script:queue | Where-Object { $_ -in @(7,8,9) }).Count -gt 0
    if ($folderTasksSelected -and (Test-IsRootPath $script:scanPath)) {
        $answer = [Windows.Forms.MessageBox]::Show(
            $form,
            'Выбран корень диска. FLOW проверит только файлы непосредственно в корне, без вложенных папок. Системные и служебные файлы будут пропущены. Продолжить?',
            'FLOW. / предупреждение',
            [Windows.Forms.MessageBoxButtons]::YesNo,
            [Windows.Forms.MessageBoxIcon]::Warning
        )
        if ($answer -ne [Windows.Forms.DialogResult]::Yes) {
            $status.Text = 'Запуск анализа папки отменён.'
            return
        }
    }
    $script:position = 0
    $script:failed = 0
    $script:cancel = $false
    $output.Clear()
    $selectedNames = @($script:queue | ForEach-Object { $tasks[$_].Title })
    $scenario = if ($preset.SelectedIndex -ge 0 -and $preset.SelectedIndex -lt 7) { [string]$preset.SelectedItem } else { 'Свой набор' }
    [void]$script:runHistory.Add([pscustomobject]@{
        Started=Get-Date; Finished=$null; Scenario=$scenario
        Steps=$script:queue.Count; Errors=0; Result='Выполняется'; TaskNames=$selectedNames
    })
    $script:currentHistory = $script:runHistory.Count - 1
    Add-Log ("FLOW. / Windows $script:FlowVersion / "+(Get-Date -Format 'dd.MM.yyyy HH:mm:ss'))
    Add-Log 'Режим чтения. Отчёт остаётся локально до явного сохранения или копирования.'
    Set-Busy $true
    $timer.Start()
})
$stop.Add_Click({ $script:cancel = $true; $status.Text='Остановка после текущего шага...' })
$timer.Add_Tick({
    $timer.Stop()
    if ($script:cancel -or $script:position -ge $script:queue.Count) { Finish-Run; return }
    $item = $tasks[$script:queue[$script:position]]
    $script:position++
    $status.Text = "Шаг $script:position / $($script:queue.Count): $($item.Title)"
    $status.Refresh()
    Add-Log ''
    Add-Log "[$script:position/$($script:queue.Count)] $($item.Title)"
    try {
        $lines = @(& $item.Run)
        if ($lines.Count -eq 0) { Add-Log 'Нет доступных данных.' }
        foreach ($line in $lines) { Add-Log ([string]$line) }
    } catch {
        $script:failed++
        Add-Log ('ОШИБКА: '+$_.Exception.Message)
    }
    $timer.Start()
})
$form.Add_FormClosing({
    $timer.Stop()
})
$form.Add_FormClosed({ $timer.Dispose() })
Add-Log 'Выбери сценарий или отметь собственный набор шагов.'
Add-Log 'Нажми «Запустить». Все проверки выполняются локально.'
Add-Log 'FLOW не меняет файлы, службы, сетевые параметры или автозапуск.'
if ($SmokeTest) {
    # CI exercises the real UI initialization, controls, timer and all read-only tasks.
    # Only a temporary fixture directory is used for the file diagnostics.
    $fixture = Join-Path ([IO.Path]::GetTempPath()) ('flow-ci-' + [Guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($fixture)
    $watch = New-Object Windows.Forms.Timer
    $watch.Interval = 100
    $deadline = [DateTime]::UtcNow.AddSeconds(150)
    $script:smokeError = $null
    $script:smokeRan = $false
    try {
        [IO.File]::WriteAllText((Join-Path $fixture 'example.txt'),'FLOW smoke fixture')
        [IO.File]::WriteAllText((Join-Path $fixture 'example-copy.txt'),'FLOW smoke fixture')
        [IO.File]::WriteAllBytes((Join-Path $fixture 'example.png'),[byte[]]@(1,2,3,4))
        [IO.File]::WriteAllText((Join-Path $fixture 'example.html'),'<html><body>FLOW</body></html>')
        [IO.File]::WriteAllBytes((Join-Path $fixture 'near-a.bin'),(New-Object byte[] 1048576))
        [IO.File]::WriteAllBytes((Join-Path $fixture 'near-b.bin'),(New-Object byte[] 1048577))
        $systemFixture = Join-Path $fixture 'pagefile.sys'
        [IO.File]::WriteAllText($systemFixture,'FLOW system-file fixture')
        [IO.File]::SetAttributes($systemFixture,([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System))
        $script:scanPath = $fixture
        $pathLabel.Text = $fixture
        $driveRoot = [IO.Path]::GetPathRoot($fixture)
        if (-not (Test-IsRootPath $driveRoot)) { throw 'Drive-root detection failed.' }
        if (Test-IsRootPath $fixture) { throw 'Regular-folder detection failed.' }
        if ((Get-FlowEventCategory ([pscustomobject]@{ProviderName='Microsoft-Windows-Kernel-Power';Id=41})) -ne 'Некорректное завершение работы') { throw 'Power event categorization failed.' }
        if ((Get-FlowEventCategory ([pscustomobject]@{ProviderName='Application Error';Id=1000})) -ne 'Сбой приложения') { throw 'Application event categorization failed.' }
        if ((Get-FlowEventCategory ([pscustomobject]@{ProviderName='Microsoft-Windows-WindowsUpdateClient';Id=20})) -ne 'Обновления Windows') { throw 'Windows Update event categorization failed.' }
        $eventMessage=Get-FlowEventMessagePreview ([pscustomobject]@{Message=($env:USERPROFILE+'\FLOW-test'+[Environment]::NewLine+'second line')})
        if ($eventMessage -notmatch '%USERPROFILE%' -or $eventMessage -match '[\r\n]' -or $eventMessage.Length -gt 300) { throw 'Event message redaction/preview failed.' }
        $preset.SelectedIndex = 4
        if ($checks.CheckedIndices.Count -ne 1 -or $checks.CheckedIndices[0] -ne 10) { throw 'Event preset selection failed.' }
        $gpuFixture=@(Convert-FlowNvidiaCsv '0, NVIDIA Test GPU, 51, 1800, 9000, 16384, 1024, 0')
        if ($gpuFixture.Count -ne 1 -or $gpuFixture[0].MemoryTotal -ne 16384 -or $gpuFixture[0].Utilization -ne 0) { throw 'NVIDIA parser lost capacity or zero.' }
        $gpuMissing=@(Convert-FlowNvidiaCsv '1, Test, N/A, [Not Supported], N/A, N/A, N/A, N/A')
        if ($gpuMissing.Count -ne 1 -or $null -ne $gpuMissing[0].Temperature -or $null -ne $gpuMissing[0].MemoryTotal) { throw 'NVIDIA missing value handling failed.' }
        $preset.SelectedIndex = 5
        if ($checks.CheckedIndices.Count -ne 1 -or $checks.CheckedIndices[0] -ne 11) { throw 'Hardware preset selection failed.' }
        $stamp=[datetime]::UtcNow
        $identityKey="42:$($stamp.Ticks)"
        $identityIndex=@{42=@($identityKey)}
        if ((Find-FlowAuditIdentity $identityIndex 42 $stamp) -ne $identityKey -or (Find-FlowAuditIdentity $identityIndex 42 ($stamp.AddSeconds(1))) -or (Find-FlowAuditIdentity $identityIndex 43 $stamp)) {throw 'Process identity lookup failed.'}
        $identityIndex[42]=@($identityKey,"42:$($stamp.AddTicks(1).Ticks)")
        if (Find-FlowAuditIdentity $identityIndex 42 $stamp) {throw 'Ambiguous process identity accepted.'}
        $miner=@(Get-FlowAuditSignals 'xmrig.exe' 'C:\Users\Test\Downloads\xmrig.exe' 'xmrig --url stratum+tcp://example.invalid:3333' 25 0)
        if ($miner.Count -lt 4 -or ($miner -join ' ') -notmatch 'майнинг') { throw 'Miner heuristic fixture failed.' }
        $ordinary=@(Get-FlowAuditSignals 'render.exe' 'C:\Program Files\Renderer\render.exe' '' 90 95)
        if ($ordinary.Count -ne 2 -or ($ordinary -join ' ') -match 'майнинг') { throw 'High load false-positive fixture failed.' }
        $spoof=@(Get-FlowAuditSignals 'svchost.exe' 'C:\Users\Test\Temp\svchost.exe' '' $null $null)
        if (($spoof -join ' ') -notmatch 'системного процесса') { throw 'System name spoof fixture failed.' }
        $preset.SelectedIndex = 6
        if ($checks.CheckedIndices.Count -ne 3 -or $checks.CheckedIndices[0] -ne 12 -or $checks.CheckedIndices[1] -ne 13 -or $checks.CheckedIndices[2] -ne 14) { throw 'Security preset selection failed.' }
        if ((Format-FlowEndpoint '::1' 443) -ne '[::1]:443' -or (Get-FlowAddressScope '::ffff:192.168.1.1') -ne 'частный' -or (Get-FlowAddressScope '100.64.1.2') -ne 'CGNAT') { throw 'Endpoint formatting or scope failed.' }
        $evidence=@(Read-FlowFileEvidence (Join-Path $fixture 'example.txt')) -join ' '
        $expectedHash=(Get-FileHash -LiteralPath (Join-Path $fixture 'example.txt') -Algorithm SHA256).Hash
        if ($evidence -notmatch $expectedHash -or $evidence -notmatch 'Authenticode:') { throw 'Local file evidence failed.' }
        Initialize-FlowOfflineTrust
        $trustCode=[Flow.OfflineTrust]::Verify((Join-Path $fixture 'example.txt'))
        if ($trustCode -notmatch '^[0-9A-F]{8}$' -or $trustCode -eq '00000000') { throw 'Unsigned fixture trust check failed.' }
        $preset.SelectedIndex = 1
        if ($checks.CheckedIndices.Count -ne 4 -or $checks.CheckedIndices[3] -ne 14) { throw 'Network preset selection failed.' }
        $preset.SelectedIndex = 3
        if ($checks.CheckedIndices.Count -ne $tasks.Count) { throw 'Full preset did not select every task.' }
        $form.Add_Shown({
            try {
                $run.PerformClick()
                if (-not $script:busy) { throw 'Run button did not start the workflow.' }
                $script:smokeRan = $true
                $watch.Start()
            } catch {
                $script:smokeError = $_.Exception.Message
                $form.Close()
            }
        })
        $watch.Add_Tick({
            if ([DateTime]::UtcNow -gt $deadline) {
                $script:smokeError = 'Workflow timed out.'
                $form.Close()
                return
            }
            if (-not $script:busy) {
                try {
                    if ($script:failed -ne 0) { throw "Diagnostic failures: $script:failed" }
                    if ($script:position -ne $tasks.Count) { throw 'Not all steps executed.' }
                    if ($output.Text -notmatch 'example\.txt' -or $output.Text -notmatch 'example\.png') { throw 'Missing fixture files in report.' }
                    if ($output.Text -notmatch 'Документы' -or $output.Text -notmatch 'Изображения' -or $output.Text -notmatch 'Веб') { throw 'Incorrect file grouping.' }
                    if ($output.Text -notmatch 'Одинаковое содержимое' -or $output.Text -notmatch 'example-copy\.txt') { throw 'SHA-256 duplicate detection failed.' }
                    if ($output.Text -notmatch 'Одинаково округляются, но различаются по числу байт' -or $output.Text -notmatch 'near-a\.bin' -or $output.Text -notmatch 'near-b\.bin') { throw 'Exact-size duplicate explanation failed.' }
                    if ($output.Text -notmatch 'Память по приложениям' -or $output.Text -notmatch 'DNS example\.com') { throw 'New diagnostic steps are missing.' }
                    if ($output.Text -notmatch ([regex]::Escape("FLOW. / Windows $script:FlowVersion / ")) -or $output.Text -notmatch 'Последняя загрузка Windows') { throw 'Report version or boot-time label missing.' }
                    if ($output.Text -notmatch 'Загрузка CPU \(оценка WMI\)' -or $output.Text -notmatch 'WinDivert:' -or $output.Text -notmatch 'Итоговая метрика') { throw 'CPU, WinDivert or effective-route diagnostics are missing.' }
                    if ($output.Text -notmatch 'Пропущено системных/служебных файлов: 1' -or $output.Text -notmatch '\d{2}\.\d{2}\.\d{4}') { throw 'System-file filtering or date formatting failed.' }
                    if ($output.Text -notmatch 'События Windows за последние 7 дней' -or $output.Text -notmatch 'Записей в выборке:') { throw 'Event report missing.' }
                    if ($output.Text -notmatch 'Паспорт оборудования \(CIM / SMBIOS' -or $output.Text -notmatch 'МОДУЛИ ОПЕРАТИВНОЙ ПАМЯТИ' -or $output.Text -notmatch 'ФИЗИЧЕСКИЕ НАКОПИТЕЛИ') { throw 'Hardware report missing.' }
                    if ($output.Text -notmatch 'АУДИТ АВТОЗАПУСКА' -or $output.Text -notmatch 'ПРОВЕРКА ПОДОЗРИТЕЛЬНЫХ ПРОЦЕССОВ' -or $output.Text -notmatch 'Покрытие: путь') { throw 'Security report missing.' }
                    if ($output.Text -notmatch 'СОЕДИНЕНИЯ И ПОРТЫ' -or $output.Text -notmatch 'IPv6 / адреса') { throw 'Network inventory missing.' }
                    if ($script:runHistory.Count -ne 1 -or $script:runHistory[0].Result -ne 'Выполнение завершено' -or $script:runHistory[0].Errors -ne 0) { throw 'Session history was not recorded correctly.' }
                    if (@([IO.Directory]::GetFiles($fixture)).Count -ne 7) { throw 'Fixture files changed.' }
                } catch { $script:smokeError = $_.Exception.Message }
                $form.Close()
            }
        })
        [void]$form.ShowDialog()
        Write-Output $output.Text
        if (-not $script:smokeRan) { throw 'UI did not start the test.' }
        if ($script:smokeError) { throw $script:smokeError }
        Write-Output 'FLOW smoke test passed: UI + all 15 tasks + network and local evidence checks.'
    } finally {
        $watch.Stop()
        $watch.Dispose()
        foreach ($name in @('example.txt','example-copy.txt','example.png','example.html','near-a.bin','near-b.bin','pagefile.sys')) {
            [IO.File]::Delete((Join-Path $fixture $name))
        }
        [IO.Directory]::Delete($fixture)
        $form.Dispose()
    }
    return
}
[void]$form.ShowDialog()
$form.Dispose()
