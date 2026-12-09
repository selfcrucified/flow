# FLOW security triage. Read-only; no uploads, remediation or code execution.
function Get-FlowAuditSignals([string]$Name,[string]$Path,[string]$Command,$Cpu=$null,$Gpu=$null) {
    $leaf=($Name -replace '^.*[\\/]','') -replace '\.[^.]+$',''
    if ($leaf -match '^(xmrig(?:-cuda)?|xmr-stak|lolminer|gminer|nbminer|t-rex|srbminer(?:-multi)?|phoenixminer|teamredminer|nanominer|nicehashminer)$') { 'Имя известного майнингового ПО (может быть установлено намеренно)' }
    if ($Command -match '(?i)stratum(?:\+tcp|\+ssl|\+tls)?://|(?:^|\s)--(?:donate-level|coin|algo)\s+.*(?:randomx|rx/0|kawpow|ethash)') { 'Аргументы похожи на конфигурацию майнинга' }
    if ($Path -match '(?i)\\(?:Temp|Downloads|INetCache)\\' -or $Command -match '(?i)\\(?:Temp|Downloads|INetCache)\\[^"\r\n]*\.(?:exe|dll|ps1|vbs|js)(?:["\s]|$)') { 'Исполняемый файл расположен в временной папке или загрузках' }
    if ($Path -and $leaf -match '^(svchost|lsass|services|winlogon|csrss|smss|wininit)$') {
        $expected=Join-Path $env:SystemRoot 'System32'
        if (-not $Path.StartsWith($expected+'\',[StringComparison]::OrdinalIgnoreCase)) { 'Имя системного процесса вне ожидаемого System32' }
    }
    if ($Command -match '(?i)(?:^|\s)-(?:encodedcommand|enc)\s+[A-Za-z0-9+/=]{12,}') { 'Закодированная команда PowerShell; требует проверки контекста' }
    if ($null -ne $Cpu -and $Cpu -ge 15) { 'CPU >= 15% общей мощности за короткий интервал; не признак заражения сам по себе' }
    if ($null -ne $Gpu -and $Gpu -ge 70) { 'GPU >= 70% одного движка в момент опроса; не признак заражения сам по себе' }
}
function Get-FlowAuditCpu {
    $rows=@{}
    foreach ($p in [Diagnostics.Process]::GetProcesses()) {
        try {
            if ($p.Id -ne 0) { $rows["$($p.Id):$($p.StartTime.ToUniversalTime().Ticks)"]=[pscustomobject]@{Id=$p.Id; Seconds=$p.TotalProcessorTime.TotalSeconds} }
        } catch {} finally { $p.Dispose() }
    }
    return $rows
}
function Find-FlowAuditIdentity($index,[int]$id,$created) {
    if ($null -eq $created -or -not $index.ContainsKey($id)) {return}
    try {
        $ticks=([datetime]$created).ToUniversalTime().Ticks
        $keys=@($index[$id] | Where-Object {[Math]::Abs([long]($_.Split(':')[1])-$ticks) -le 20000})
        if ($keys.Count -eq 1) {return [string]$keys[0]}
    } catch {}
}
function Read-FlowSuspiciousProcesses {
    'ПРОВЕРКА ПОДОЗРИТЕЛЬНЫХ ПРОЦЕССОВ / эвристики, не антивирус.'
    'CPU: короткий интервал около 3 секунд; GPU: моментальная оценка WDDM при наличии. Не доказательство скрытого майнинга.'
    $meta=@()
    try { $meta=@(Get-CimInstance Win32_Process -Property ProcessId,Name,ExecutablePath,CommandLine,CreationDate -OperationTimeoutSec 5 -ErrorAction Stop) }
    catch { 'Список процессов CIM недоступен; проверка неполная.'; return }
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $a=Get-FlowAuditCpu
    $t1=$clock.Elapsed.TotalSeconds
    Start-Sleep -Milliseconds 3000
    $b=Get-FlowAuditCpu
    $elapsed=$clock.Elapsed.TotalSeconds-$t1
    $cpu=@{}
    foreach ($key in $b.Keys) {
        if ($a.ContainsKey($key) -and $elapsed -gt 0 -and $b[$key].Seconds -ge $a[$key].Seconds) {
            $cpu[$key]=[Math]::Min(100,100*($b[$key].Seconds-$a[$key].Seconds)/$elapsed/[Environment]::ProcessorCount)
        }
    }
    $identityIndex=@{}
    foreach ($key in $b.Keys) {
        $id=[int]$b[$key].Id
        if (-not $identityIndex.ContainsKey($id)) {$identityIndex[$id]=New-Object 'System.Collections.Generic.List[string]'}
        $identityIndex[$id].Add([string]$key)
    }
    $gpu=@{}
    $gpuAvailable=$false
    try {
        $engines=@(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -OperationTimeoutSec 3 -ErrorAction Stop)
        $gpuAvailable=$engines.Count -gt 0
        foreach ($e in $engines) {
            if ($e.Name -match '^pid_(\d+)_') {
                $id=[int]$Matches[1]; $value=[double]$e.UtilizationPercentage
                if (-not $gpu.ContainsKey($id) -or $value -gt $gpu[$id]) { $gpu[$id]=[Math]::Min(100,[Math]::Max(0,$value)) }
            }
        }
    } catch {}
    $findings=New-Object 'System.Collections.Generic.List[object]'
    $missing=0; $pathKnown=0; $commandKnown=0; $cpuKnown=0; $gpuKnown=0; $identityKnown=0; $checked=0
    foreach ($p in $meta) {
        $id=[int]$p.ProcessId
        if ($id -eq 0) { continue }
        $checked++
        if ($p.ExecutablePath) {$pathKnown++}
        if ($p.CommandLine) {$commandKnown++}
        if (-not $p.ExecutablePath -or -not $p.CommandLine) { $missing++ }
        $v=$null; $g=$null
        $identity=Find-FlowAuditIdentity $identityIndex $id $p.CreationDate
        if ($identity) {
            $identityKnown++
            if ($cpu.ContainsKey($identity)) {$v=$cpu[$identity];$cpuKnown++}
            if ($gpu.ContainsKey($id)) {$g=$gpu[$id];$gpuKnown++}
        }
        $signals=@(Get-FlowAuditSignals $p.Name $p.ExecutablePath $p.CommandLine $v $g)
        if ($signals.Count -gt 0) {
            $specific=@($signals | Where-Object { $_ -match 'майнинг|системного процесса' }).Count
            $level=if ($specific -gt 0) {'Приоритет проверки'} elseif ($signals.Count -ge 2) {'Проверить сочетание признаков'} else {'Информация'}
            [void]$findings.Add([pscustomobject]@{Name=$p.Name;Id=$id;Path=$p.ExecutablePath;CPU=$v;GPU=$g;Signals=$signals;Priority=$specific;Level=$level})
        }
    }
    "Процессов в CIM: $($meta.Count) | проверено (без Idle): $checked"
    "Покрытие: путь $pathKnown/$checked | аргументы $commandKnown/$checked | CPU $cpuKnown/$checked | GPU $gpuKnown/$checked"
    "Совпадение PID и времени запуска: $identityKnown/$checked | GPU-счётчики доступны: $gpuAvailable"
    if ($missing -gt 0 -or $cpuKnown -lt $checked) {'ВНИМАНИЕ: проверка неполная. Отсутствующие сведения не считаются безопасными или нулевой нагрузкой.'}
    'Отсутствие записи GPU для процесса не означает нулевую загрузку.'
    "Процессов с признаками: $($findings.Count) (до 40 в отчёте)."
    foreach ($f in @($findings | Sort-Object @{Expression='Priority';Descending=$true},@{Expression={$_.Signals.Count};Descending=$true},@{Expression='CPU';Descending=$true} | Select-Object -First 40)) {
        $c=if ($null -eq $f.CPU) {'н/д'} else {'{0:N1}%' -f $f.CPU}
        $g=if ($null -eq $f.GPU) {'н/д'} else {'{0:N1}%' -f $f.GPU}
        "$($f.Level): $($f.Name) | PID $($f.Id) | CPU $c | GPU $g"
        if ($f.Path) { "  Путь: $($f.Path)" }
        foreach ($reason in $f.Signals) { "  - $reason" }
    }
    'ЛОКАЛЬНЫЕ СВЕДЕНИЯ О ФАЙЛАХ / до 5 разных путей с характерными признаками'
    $seenPaths=@{}
    foreach ($f in @($findings | Where-Object { $_.Path -and $_.Priority -gt 0 } | Sort-Object Priority -Descending)) {
        if ($seenPaths.Count -ge 5) { break }
        if ($seenPaths.ContainsKey($f.Path)) { continue }
        $seenPaths[$f.Path]=$true
        "  $($f.Name) | $($f.Path)"
        Read-FlowFileEvidence $f.Path
    }
    if ($seenPaths.Count -eq 0) { '  Кандидатов с характерными признаками и доступным путём нет.' }
    'MICROSOFT DEFENDER / доступные сведения'
    try {
        $mp=Get-MpComputerStatus -ErrorAction Stop
        $signatureDate=if ($mp.AntivirusSignatureLastUpdated) {([datetime]$mp.AntivirusSignatureLastUpdated).ToString('dd.MM.yyyy HH:mm:ss')} else {'н/д'}
        "Антивирус: $($mp.AntivirusEnabled) | защита в реальном времени: $($mp.RealTimeProtectionEnabled) | дата сигнатур: $signatureDate"
        $detections=@(Get-MpThreatDetection -ErrorAction Stop | Select-Object -First 100)
        "Доступных записей обнаружений (до 100): $($detections.Count). Исторические записи не означают активное заражение."
        foreach ($d in @($detections | Select-Object -First 10)) { "  ThreatID $($d.ThreatID) | время $($d.InitialDetectionTime) | действие успешно: $($d.ActionSuccess)" }
    } catch { 'Defender: сведения недоступны; это не означает отсутствие защиты или угроз.' }
    'При подозрении проверь процесс в Process Explorer и запусти штатную проверку антивируса. FLOW ничего не завершает, не удаляет и не отправляет.'
    'Ограничения: нет полной проверки подписей с отзывом и каталогами, памяти процесса, сетевой репутации или длительного наблюдения за простаивающим ПК. Пустой результат не означает чистую систему.'
}
function Read-FlowStartupAudit {
    'АУДИТ АВТОЗАПУСКА / ограниченный набор источников Windows, не полный Autoruns.'
    'Командные строки анализируются локально; целиком не выводятся. Записи не отключаются.'
    foreach ($base in @('HKCU:\Software\Microsoft\Windows\CurrentVersion','HKLM:\Software\Microsoft\Windows\CurrentVersion','HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion')) {
        foreach ($sub in @('Run','RunOnce')) {
            $key=Join-Path $base $sub
            try {
                if (-not (Test-Path -LiteralPath $key -ErrorAction Stop)) { continue }
                $item=Get-ItemProperty -LiteralPath $key -ErrorAction Stop
                $props=@($item.PSObject.Properties | Where-Object Name -notin @('PSPath','PSParentPath','PSChildName','PSDrive','PSProvider'))
                "$key : $($props.Count) записей"
                foreach ($p in @($props | Select-Object -First 100)) {
                    "  $($p.Name)"
                    foreach ($r in @(Get-FlowAuditSignals $p.Name '' ([string]$p.Value))) { "    - $r" }
                }
                if ($props.Count -gt 100) { '  Вывод ограничен 100 записями.' }
            } catch { "$key : недоступно." }
        }
    }
    'Папки автозагрузки:'
    foreach ($kind in @('Startup','CommonStartup')) {
        try {
            $path=[Environment]::GetFolderPath($kind)
            if (-not $path -or -not [IO.Directory]::Exists($path)) { "$kind : отсутствует или недоступна."; continue }
            $files=@(Get-ChildItem -LiteralPath $path -File -Force -ErrorAction Stop | Select-Object -First 101)
            foreach ($f in @($files | Select-Object -First 100)) { "  $kind : $($f.Name)" }
            if ($files.Count -gt 100) { '  Вывод ограничен 100 файлами.' }
        } catch { "$kind : недоступна." }
    }
    'Автоматические службы:'
    try {
        $svc=@(Get-CimInstance Win32_Service -Filter "StartMode='Auto'" -OperationTimeoutSec 5 -ErrorAction Stop)
        "  Всего: $($svc.Count); первые 150."
        foreach ($s in @($svc | Sort-Object Name | Select-Object -First 150)) {
            "  $($s.Name) | $($s.State)"
            foreach ($r in @(Get-FlowAuditSignals $s.Name '' $s.PathName)) { "    - $r" }
        }
    } catch { '  Сведения о службах недоступны.' }
    'Задачи планировщика (видимые текущему пользователю):'
    try {
        $tasks=@(Get-ScheduledTask -ErrorAction Stop)
        $other=@($tasks | Where-Object { $_.TaskPath -notlike '\Microsoft\Windows\*' })
        "  Всего видимых: $($tasks.Count); вне ветки Microsoft\Windows: $($other.Count)."
        '  Первые 100 сторонних по расположению (не обязательно сторонние по издателю):'
        foreach ($t in @($other | Sort-Object TaskPath,TaskName | Select-Object -First 100)) {
            "  $($t.TaskPath)$($t.TaskName) | $($t.State)"
            foreach ($action in @($t.Actions)) {
                $exe=[string]$action.Execute
                $exeLeaf=($exe.Trim('"') -replace '^.*[\\/]','')
                if ($exe) { "    Исполняемый файл: $exeLeaf" }
                foreach ($r in @(Get-FlowAuditSignals $exeLeaf $exe ([string]$action.Arguments))) { "    - $r" }
            }
        }
    } catch { '  Сведения о задачах недоступны.' }
    'Установленные программы (Uninstall, без Win32_Product):'
    $apps=@()
    foreach ($key in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*','HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*')) {
        try { $apps+=@(Get-ItemProperty -Path $key -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -and $_.SystemComponent -ne 1 }) } catch {}
    }
    $apps=@($apps | Sort-Object DisplayName,DisplayVersion -Unique)
    "  Записей: $($apps.Count); первые 150. Не включает все portable/Store-программы."
    foreach ($app in @($apps | Select-Object -First 150)) { "  $($app.DisplayName) | $($app.DisplayVersion)" }
    'Аудит завершён. Службы, задачи, файлы и реестр не изменялись.'
}
