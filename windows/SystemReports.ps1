# FLOW. SystemReports.ps1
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
