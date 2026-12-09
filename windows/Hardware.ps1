# FLOW hardware inventory. Manual, read-only, no driver installation.
function Format-FlowHardwareValue($value,[string]$unit='') {
    if ($null -eq $value -or [string]::IsNullOrWhiteSpace([string]$value)) { return 'н/д' }
    return (([string]$value).Trim()+$unit)
}
function Convert-FlowNvidiaCsv([string]$csv) {
    if ([string]::IsNullOrWhiteSpace($csv)) { return }
    foreach ($row in @($csv | ConvertFrom-Csv -Header Index,Name,Temperature,GraphicsClock,MemoryClock,MemoryTotal,MemoryUsed,Utilization)) {
        $idx=0
        if (-not [int]::TryParse(([string]$row.Index).Trim(),[ref]$idx)) { continue }
        $result=[ordered]@{Index=$idx;Name=([string]$row.Name).Trim()}
        foreach ($key in @('Temperature','GraphicsClock','MemoryClock','MemoryTotal','MemoryUsed','Utilization')) {
            $v=0.0
            $raw=([string]$row.$key).Trim()
            if ([double]::TryParse($raw,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$v) -and -not [double]::IsNaN($v) -and -not [double]::IsInfinity($v) -and $v -ge 0 -and ($key -ne 'Utilization' -or $v -le 100) -and ($key -ne 'Temperature' -or $v -le 150)) { $result[$key]=$v }
            else { $result[$key]=$null }
        }
        [pscustomobject]$result
    }
}
function Read-FlowNvidia {
    # Only vendor utility from fixed system installation paths, no PATH lookup or shell.
    $paths=@((Join-Path ([Environment]::SystemDirectory) 'nvidia-smi.exe'))
    if ($env:ProgramFiles) { $paths += (Join-Path $env:ProgramFiles 'NVIDIA Corporation\NVSMI\nvidia-smi.exe') }
    $path=$paths | Where-Object { [IO.File]::Exists($_) } | Select-Object -First 1
    if (-not $path) { 'NVIDIA: штатная утилита не найдена; датчики н/д.'; return }
    $p=$null
    try {
        $info=New-Object Diagnostics.ProcessStartInfo
        $info.FileName=$path
        $info.WorkingDirectory=[IO.Path]::GetDirectoryName($path)
        $info.Arguments='--query-gpu=index,name,temperature.gpu,clocks.current.graphics,clocks.current.memory,memory.total,memory.used,utilization.gpu --format=csv,noheader,nounits'
        $info.UseShellExecute=$false
        $info.CreateNoWindow=$true
        $info.RedirectStandardOutput=$true
        $info.RedirectStandardError=$true
        $p=[Diagnostics.Process]::Start($info)
        $stdout=$p.StandardOutput.ReadToEndAsync()
        $stderr=$p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit(5000)) {
            # Stop only the diagnostic child just created by FLOW, never a user process.
            try { $p.Kill() } catch {}
            'NVIDIA: таймаут опроса (5 с).'; return
        }
        if ($p.ExitCode -ne 0) { 'NVIDIA: драйвер не предоставил сведения.'; return }
        if (-not $stdout.Wait(1000)) { 'NVIDIA: ответ не получен полностью.'; return }
        $rows=@(Convert-FlowNvidiaCsv $stdout.Result)
        if ($rows.Count -eq 0) { 'NVIDIA: нет распознанных данных.'; return }
        foreach ($g in $rows) {
            "NVIDIA #$($g.Index): $($g.Name) (nvidia-smi)"
            "  Температура GPU: $(Format-FlowHardwareValue $g.Temperature ' °C') | загрузка: $(Format-FlowHardwareValue $g.Utilization ' %')"
            "  Частота графики: $(Format-FlowHardwareValue $g.GraphicsClock ' МГц') | памяти: $(Format-FlowHardwareValue $g.MemoryClock ' МГц')"
            "  VRAM: $(Format-FlowHardwareValue $g.MemoryUsed ' МиБ') занято / $(Format-FlowHardwareValue $g.MemoryTotal ' МиБ')"
        }
    } catch { "NVIDIA: сведения недоступны ($($_.Exception.Message))." }
    finally { if ($p) { $p.Dispose() } }
}
function Read-FlowHardware {
    'Паспорт оборудования (CIM / SMBIOS; значения предоставляются прошивкой и драйверами).'
    'Серийные номера, UUID и ключи лицензий не выводятся.'
    ''
    'ПРОЦЕССОР'
    try {
        foreach ($cpu in @(Get-CimInstance Win32_Processor -OperationTimeoutSec 4 -ErrorAction Stop)) {
            "  $($cpu.Name.Trim()) | ядер: $(Format-FlowHardwareValue $cpu.NumberOfCores) | логических: $(Format-FlowHardwareValue $cpu.NumberOfLogicalProcessors)"
            "  Частоты WMI: текущая $(Format-FlowHardwareValue $cpu.CurrentClockSpeed ' МГц') / максимальная по WMI $(Format-FlowHardwareValue $cpu.MaxClockSpeed ' МГц')"
        }
        '  Частоты WMI не являются измерением эффективной частоты каждого ядра или гарантированного Turbo.'
    } catch { '  CPU: сведения недоступны.' }
    ''
    'МАТЕРИНСКАЯ ПЛАТА / BIOS'
    try {
        foreach ($b in @(Get-CimInstance Win32_BaseBoard -OperationTimeoutSec 4 -ErrorAction Stop)) {
            "  $(Format-FlowHardwareValue $b.Manufacturer) | $(Format-FlowHardwareValue $b.Product)"
        }
    } catch { '  Плата: сведения недоступны.' }
    try {
        foreach ($b in @(Get-CimInstance Win32_BIOS -OperationTimeoutSec 4 -ErrorAction Stop)) {
            $date=if ($b.ReleaseDate) { ([datetime]$b.ReleaseDate).ToString('dd.MM.yyyy') } else { 'н/д' }
            "  BIOS: $(Format-FlowHardwareValue $b.Manufacturer) | $(Format-FlowHardwareValue $b.SMBIOSBIOSVersion) | $date"
        }
    } catch { '  BIOS: сведения недоступны.' }
    ''
    'МОДУЛИ ОПЕРАТИВНОЙ ПАМЯТИ'
    try {
        $modules=@(Get-CimInstance Win32_PhysicalMemory -OperationTimeoutSec 4 -ErrorAction Stop)
        $types=@{20='DDR';21='DDR2';24='DDR3';26='DDR4';27='LPDDR';28='LPDDR2';29='LPDDR3';30='LPDDR4';34='DDR5';35='LPDDR5'}
        foreach ($m in $modules) {
            $type='н/д'
            if ($null -ne $m.SMBIOSMemoryType -and $types.ContainsKey([int]$m.SMBIOSMemoryType)) { $type=$types[[int]$m.SMBIOSMemoryType] }
            $capacity=if ($m.Capacity -gt 0) { Format-Size $m.Capacity } else { 'н/д' }
            $speed=if ($m.ConfiguredClockSpeed -gt 0) { Format-FlowHardwareValue $m.ConfiguredClockSpeed } else { 'н/д' }
            "  $(Format-FlowHardwareValue $m.DeviceLocator) | $capacity | $type | скорость SMBIOS: $speed | $(Format-FlowHardwareValue $m.Manufacturer) $(Format-FlowHardwareValue $m.PartNumber)"
        }
        if ($modules.Count -eq 0) { '  Модули не определены.' }
        '  Скорость SMBIOS приведена как сообщает прошивка; это не измерение частоты шины.'
    } catch { '  RAM: сведения недоступны.' }
    ''
    'ВИДЕОАДАПТЕРЫ'
    try {
        foreach ($g in @(Get-CimInstance Win32_VideoController -OperationTimeoutSec 4 -ErrorAction Stop)) {
            "  $(Format-FlowHardwareValue $g.Name) | драйвер $(Format-FlowHardwareValue $g.DriverVersion)"
            if ($g.CurrentHorizontalResolution -gt 0 -and $g.CurrentVerticalResolution -gt 0) {
                "    Текущий режим: $($g.CurrentHorizontalResolution)x$($g.CurrentVerticalResolution) | $(Format-FlowHardwareValue $g.CurrentRefreshRate ' Гц')"
            }
        }
        '  AdapterRAM (32-битное поле) намеренно не используется для полной ёмкости VRAM.'
    } catch { '  GPU: сведения недоступны.' }
    # Query vendor sensors only on a manually requested hardware report.
    Read-FlowNvidia
    ''
    'ФИЗИЧЕСКИЕ НАКОПИТЕЛИ'
    try {
        $disks=@(Get-CimInstance Win32_DiskDrive -OperationTimeoutSec 4 -ErrorAction Stop)
        foreach ($d in $disks) {
            $size=if ($d.Size -gt 0) { Format-Size $d.Size } else { 'н/д' }
            "  Диск $($d.Index): $(Format-FlowHardwareValue $d.Model) | $size | интерфейс WMI $(Format-FlowHardwareValue $d.InterfaceType)"
        }
    } catch { '  Инвентаризация дисков недоступна.' }
    try {
        $phys=@(Get-CimInstance -Namespace 'root/Microsoft/Windows/Storage' -ClassName MSFT_PhysicalDisk -OperationTimeoutSec 4 -ErrorAction Stop)
        if ($phys.Count -gt 8) { '  Датчики: только первые 8 физических дисков.' }
        foreach ($d in @($phys | Select-Object -First 8)) {
            $media=switch ([int]$d.MediaType) { 3 {'HDD'} 4 {'SSD'} 5 {'SCM'} default {'н/д'} }
            $health=switch ([int]$d.HealthStatus) { 0 {if ($null -eq $d.HealthStatus) {'н/д'} else {'Healthy'}} 1 {'Warning'} 2 {'Unhealthy'} default {'н/д'} }
            "  Storage #$($d.DeviceId): $(Format-FlowHardwareValue $d.FriendlyName) | $media | HealthStatus: $health"
            try {
                $c=Get-CimAssociatedInstance -InputObject $d -Association MSFT_PhysicalDiskToStorageReliabilityCounter -ResultClassName MSFT_StorageReliabilityCounter -OperationTimeoutSec 4 -ErrorAction Stop | Select-Object -First 1
                if ($c) {
                    $temp=if ($c.Temperature -gt 0 -and $c.Temperature -le 150) { Format-FlowHardwareValue $c.Temperature ' °C' } else { 'н/д' }
                    $wear=if ($null -ne $c.Wear -and $c.Wear -le 100) { Format-FlowHardwareValue $c.Wear ' %' } else { 'н/д' }
                    "    Температура: $temp | износ по драйверу: $wear | часы работы: $(Format-FlowHardwareValue $c.PowerOnHours)"
                    "    Неисправленные ошибки чтения: $(Format-FlowHardwareValue $c.ReadErrorsUncorrected) | записи: $(Format-FlowHardwareValue $c.WriteErrorsUncorrected)"
                } else { '    Счётчики надёжности н/д.' }
            } catch { '    Счётчики надёжности н/д (драйвер или права).' }
        }
        if ($phys.Count -eq 0) { '  Storage: накопители не определены.' }
        '  HealthStatus и счётчики драйвера не заменяют полный SMART/NVMe-тест.'
    } catch { '  Storage: сведения недоступны (драйвер или права).' }
    ''
    'ДАТЧИКИ'
    '  Температура CPU, вентиляторы и напряжения: н/д без надёжного источника.'
    '  ACPI-зоны не используются как температура CPU.'
    '  Опрос GPU/накопителей может вывести устройство из энергосберегающего режима. Драйверы не устанавливаются, настройки не меняются.'
}
