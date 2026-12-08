# FLOW. Windows 0.2.0
# Local, manual, allowlisted workflows. No installation or automatic execution.
# Windows PowerShell 5.1, Windows Forms.
[CmdletBinding()]
param([switch]$Check, [switch]$SmokeTest)
$ErrorActionPreference = 'Stop'
if ($Check) {
    Write-Output 'FLOW. Windows 0.2.0 - script parsed.'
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
    return ('{0:N0} КБ' -f ($bytes / 1KB))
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
function Get-FolderFiles {
    if (-not (Test-Path -LiteralPath $script:scanPath -PathType Container)) {
        throw 'Папка недоступна. Выберите существующую локальную папку.'
    }
    # Read only, no recursion; bounded enumeration.
    return @(Get-ChildItem -LiteralPath $script:scanPath -File -Force -ErrorAction Stop | Select-Object -First 2001)
}
function Get-GroupName($ext) {
    switch -Regex ($ext.ToLowerInvariant()) {
        '^\.(jpg|jpeg|png|webp|gif|heic|bmp|tiff|svg)$' { return 'Изображения' }
        '^\.(mp4|mkv|avi|mov|webm|wmv)$' { return 'Видео' }
        '^\.(mp3|wav|flac|m4a|ogg)$' { return 'Аудио' }
        '^\.(pdf|docx?|xlsx?|pptx?|txt|rtf|odt|csv)$' { return 'Документы' }
        '^\.(zip|rar|7z|gz|tar)$' { return 'Архивы' }
        '^\.(exe|msi|msix)$' { return 'Установщики' }
        '^\.(html|htm|mhtml|mht)
        default { return 'Прочее' }
    }
}
function Read-System {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -OperationTimeoutSec 5
    $cpu = @(Get-CimInstance -ClassName Win32_Processor -OperationTimeoutSec 5 | Select-Object -ExpandProperty Name)
    $total = [double]$os.TotalVisibleMemorySize * 1024
    $free = [double]$os.FreePhysicalMemory * 1024
    @(
        "Windows: $($os.Caption) / $($os.Version)"
        "Процессор: $($cpu -join '; ')"
        "ОЗУ: $(Format-Size ($total-$free)) занято / $(Format-Size $total)"
        "Последний запуск: $($os.LastBootUpTime)"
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
        'Маршруты IPv4 по умолчанию:'
        $routes = @(Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue)
        if ($routes.Count -eq 0) { '  Не найдены или недоступны.' }
        $routes | Sort-Object RouteMetric | ForEach-Object {
            "  $($_.InterfaceAlias) | шлюз $($_.NextHop) | метрика маршрута $($_.RouteMetric)"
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
            "Маршрут до 1.1.1.1: $($route[0].InterfaceAlias) | шлюз $($route[0].NextHop) | метрика $($route[0].RouteMetric)"
        } else { 'Маршрут до 1.1.1.1: не определён.' }
    } catch { "Маршрут до 1.1.1.1: сведения недоступны ($($_.Exception.Message))" }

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
    foreach ($s in $services) { "Служба: $($s.Name) | $($s.Status)" }
    try {
        $drivers = @(Get-CimInstance -ClassName Win32_SystemDriver -OperationTimeoutSec 5 | Where-Object { $_.Name -match 'WinDivert' -or $_.PathName -match 'WinDivert' })
        foreach ($d in $drivers) { "Драйвер: $($d.Name) | $($d.State) | запуск: $($d.StartMode)" }
        if ($drivers.Count -eq 0) { 'Драйверы WinDivert не обнаружены.' }
    } catch { "Сведения о драйверах недоступны: $($_.Exception.Message)" }
    'Состояние служб не гарантирует наличие или отсутствие VPN-трафика.'
    'Ни одна служба или драйвер не были изменены.'
}
function Read-Folder {
    $files = @(Get-FolderFiles)
    "Папка: $script:scanPath"
    if ($files.Count -gt 2000) {
        'Ограничение: показаны первые 2000 файлов, итог неполный.'
        $files = @($files | Select-Object -First 2000)
    }
    $sum = ($files | Measure-Object Length -Sum).Sum
    "Файлов: $($files.Count) | размер: $(Format-Size $sum)"
    'Крупнейшие файлы среди просмотренных:'
    $files | Sort-Object Length -Descending | Select-Object -First 15 | ForEach-Object {
        '  {0}  |  {1}' -f (Format-Size $_.Length),$_.Name
    }
}
function Read-Duplicates {
    $files = @(Get-FolderFiles)
    "Папка: $script:scanPath"
    'Сравнение SHA-256. Файлы не изменяются.'
    if ($files.Count -gt 2000) {
        'Ограничение: просмотрены первые 2000 файлов.'
        $files = @($files | Select-Object -First 2000)
    }
    $sameSize = @($files | Group-Object -Property Length | Where-Object { $_.Count -gt 1 })
    if ($sameSize.Count -eq 0) { 'Кандидатов с одинаковым размером нет. Дубликаты не найдены.'; return }
    $candidates = @($sameSize | ForEach-Object { $_.Group })
    $tooLarge = @($candidates | Where-Object { $_.Length -gt 536870912 })
    $candidates = @($candidates | Where-Object { $_.Length -le 536870912 } | Select-Object -First 500)
    "Файлов-кандидатов для хеширования: $($candidates.Count)"
    if ($tooLarge.Count -gt 0) { "Пропущено файлов больше 512 МБ: $($tooLarge.Count)" }
    $hashes = @{}
    $failed = 0
    foreach ($file in $candidates) {
        try {
            $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256 -ErrorAction Stop).Hash
            if (-not $hashes.ContainsKey($hash)) { $hashes[$hash] = New-Object System.Collections.ArrayList }
            [void]$hashes[$hash].Add($file)
        } catch {
            $failed++
            "Не удалось прочитать: $($file.Name) | $($_.Exception.Message)"
        }
    }
    $dupes = @($hashes.GetEnumerator() | Where-Object { $_.Value.Count -gt 1 } | Sort-Object { $_.Value[0].Name })
    if ($dupes.Count -eq 0) { 'Полных дубликатов по SHA-256 не найдено.' }
    foreach ($group in $dupes) {
        $items = @($group.Value)
        $bytes = [double]$items[0].Length
        "Одинаковое содержимое: $($items.Count) файла(ов) | $(Format-Size $bytes) | SHA-256 $($group.Key.Substring(0,12))…"
        foreach ($item in $items) { "  $($item.Name)" }
    }
    "Групп дубликатов: $($dupes.Count) | ошибок чтения: $failed"
    'Это только отчёт. Удаление и перемещение не выполняются.'
}
function Read-SortPlan {
    $files = @(Get-FolderFiles)
    "Папка: $script:scanPath"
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
$form.Text = 'FLOW. / Windows 0.2.0'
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
$title = New-Label 'FLOW.    /    ЛОКАЛЬНЫЕ СЦЕНАРИИ'
$title.Font = New-Object Drawing.Font('Segoe UI',18)
$title.ForeColor = $fg
$title.Anchor = 'Left'
$root.Controls.Add($title,0,0)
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
[void]$preset.Items.AddRange(@('Снимок компьютера','Проблемы с VPN / сетью','Разбор загрузок','Полная диагностика','Свой набор'))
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
        1 { @(4,5,6) }
        2 { @(7,8,9) }
        3 { @(0,1,2,3,4,5,6,7,8,9) }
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
        try { $preset.SelectedIndex = 4 } finally { $script:settingPreset = $false }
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
            $pathLabel.Text = $script:scanPath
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
    foreach ($c in @($run,$preset,$checks,$choose,$open,$clear,$copy,$save,$history)) { $c.Enabled = -not $value }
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
    $script:position = 0
    $script:failed = 0
    $script:cancel = $false
    $output.Clear()
    $selectedNames = @($script:queue | ForEach-Object { $tasks[$_].Title })
    $scenario = if ($preset.SelectedIndex -ge 0 -and $preset.SelectedIndex -lt 4) { [string]$preset.SelectedItem } else { 'Свой набор' }
    $script:currentHistory = $script:runHistory.Add([pscustomobject]@{
        Started=Get-Date; Finished=$null; Scenario=$scenario
        Steps=$script:queue.Count; Errors=0; Result='Выполняется'; TaskNames=$selectedNames
    }) - 1
    Add-Log ('FLOW. / '+(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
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
    $deadline = [DateTime]::UtcNow.AddSeconds(90)
    $script:smokeError = $null
    $script:smokeRan = $false
    try {
        [IO.File]::WriteAllText((Join-Path $fixture 'example.txt'),'FLOW smoke fixture')
        [IO.File]::WriteAllText((Join-Path $fixture 'example-copy.txt'),'FLOW smoke fixture')
        [IO.File]::WriteAllBytes((Join-Path $fixture 'example.png'),[byte[]]@(1,2,3,4))
        [IO.File]::WriteAllText((Join-Path $fixture 'example.html'),'<html><body>FLOW</body></html>')
        $script:scanPath = $fixture
        $pathLabel.Text = $fixture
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
                    if ($output.Text -notmatch 'Память по приложениям' -or $output.Text -notmatch 'DNS example\.com') { throw 'New diagnostic steps are missing.' }
                    if (@([IO.Directory]::GetFiles($fixture)).Count -ne 4) { throw 'Fixture files changed.' }
                } catch { $script:smokeError = $_.Exception.Message }
                $form.Close()
            }
        })
        [void]$form.ShowDialog()
        Write-Output $output.Text
        if (-not $script:smokeRan) { throw 'UI did not start the test.' }
        if ($script:smokeError) { throw $script:smokeError }
        Write-Output 'FLOW smoke test passed: UI + all 10 tasks.'
    } finally {
        $watch.Stop()
        $watch.Dispose()
        foreach ($name in @('example.txt','example-copy.txt','example.png','example.html')) {
            [IO.File]::Delete((Join-Path $fixture $name))
        }
        [IO.Directory]::Delete($fixture)
        $form.Dispose()
    }
    return
}
[void]$form.ShowDialog()
$form.Dispose()
 { return 'Веб' }
        '^\.(url|webloc)
        default { return 'Прочее' }
    }
}
function Read-System {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -OperationTimeoutSec 5
    $cpu = @(Get-CimInstance -ClassName Win32_Processor -OperationTimeoutSec 5 | Select-Object -ExpandProperty Name)
    $total = [double]$os.TotalVisibleMemorySize * 1024
    $free = [double]$os.FreePhysicalMemory * 1024
    @(
        "Windows: $($os.Caption) / $($os.Version)"
        "Процессор: $($cpu -join '; ')"
        "ОЗУ: $(Format-Size ($total-$free)) занято / $(Format-Size $total)"
        "Последний запуск: $($os.LastBootUpTime)"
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
function Read-Network {
    if (-not (Get-Command Get-NetAdapter -ErrorAction SilentlyContinue)) {
        throw 'Get-NetAdapter недоступен в этой системе.'
    }
    'Сетевые адаптеры (без внешних запросов):'
    Get-NetAdapter -ErrorAction Stop | Sort-Object Name | ForEach-Object {
        "  $($_.Name) | $($_.Status) | $($_.LinkSpeed)"
    }
    if (Get-Command Get-NetRoute -ErrorAction SilentlyContinue) {
        'Маршруты IPv4 по умолчанию:'
        $routes = @(Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue)
        if ($routes.Count -eq 0) { '  Не найдены или недоступны.' }
        $routes | Sort-Object RouteMetric | ForEach-Object {
            "  $($_.InterfaceAlias) | шлюз $($_.NextHop) | метрика маршрута $($_.RouteMetric)"
        }
    }
    'Это локальный снимок, не проверка доступности интернета.'
}
function Read-Vpn {
    $services = @(Get-Service -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -match 'amnezia|wireguard|zapret|windivert|hiddify'
    } | Sort-Object Name)
    if ($services.Count -eq 0) { 'Подходящие службы не обнаружены или недоступны.' }
    foreach ($s in $services) { "Служба: $($s.Name) | $($s.Status)" }
    try {
        $drivers = @(Get-CimInstance -ClassName Win32_SystemDriver -Filter "Name LIKE 'WinDivert%'" -OperationTimeoutSec 5)
        foreach ($d in $drivers) { "Драйвер: $($d.Name) | $($d.State) | запуск: $($d.StartMode)" }
        if ($drivers.Count -eq 0) { 'Драйверы WinDivert не обнаружены.' }
    } catch { "Сведения о драйверах недоступны: $($_.Exception.Message)" }
    'Состояние служб не гарантирует наличие или отсутствие VPN-трафика.'
    'Ни одна служба или драйвер не были изменены.'
}
function Read-Folder {
    $files = @(Get-FolderFiles)
    "Папка: $script:scanPath"
    if ($files.Count -gt 2000) {
        'Ограничение: показаны первые 2000 файлов, итог неполный.'
        $files = @($files | Select-Object -First 2000)
    }
    $sum = ($files | Measure-Object Length -Sum).Sum
    "Файлов: $($files.Count) | размер: $(Format-Size $sum)"
    'Крупнейшие файлы среди просмотренных:'
    $files | Sort-Object Length -Descending | Select-Object -First 15 | ForEach-Object {
        '  {0}  |  {1}' -f (Format-Size $_.Length),$_.Name
    }
}
function Read-SortPlan {
    $files = @(Get-FolderFiles)
    "Папка: $script:scanPath"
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
$tasks = @(
    @{ Title='Система и память'; Run={ Read-System } }
    @{ Title='Свободное место на дисках'; Run={ Read-Disks } }
    @{ Title='Топ процессов по памяти'; Run={ Read-Processes } }
    @{ Title='Сеть и маршруты'; Run={ Read-Network } }
    @{ Title='AmneziaWG / Zapret / WinDivert'; Run={ Read-Vpn } }
    @{ Title='Крупные файлы в папке'; Run={ Read-Folder } }
    @{ Title='План сортировки папки'; Run={ Read-SortPlan } }
)
$script:scanPath = Get-DownloadsPath
$script:busy = $false
$script:queue = @()
$script:position = 0
$script:failed = 0
$script:cancel = $false
$form = New-Object Windows.Forms.Form
$form.Text = 'FLOW. / Windows 0.1.0'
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
$title = New-Label 'FLOW.    /    ЛОКАЛЬНЫЕ СЦЕНАРИИ'
$title.Font = New-Object Drawing.Font('Segoe UI',18)
$title.ForeColor = $fg
$title.Anchor = 'Left'
$root.Controls.Add($title,0,0)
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
$bar.Controls.AddRange(@($run,$stop,$copy,$save,$clear))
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
[void]$preset.Items.AddRange(@('Снимок компьютера','Проблемы с VPN / сетью','Разбор загрузок','Полная диагностика','Свой набор'))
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
        0 { @(0,1,2) }
        1 { @(3,4) }
        2 { @(5,6) }
        3 { @(0,1,2,3,4,5,6) }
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
        try { $preset.SelectedIndex = 4 } finally { $script:settingPreset = $false }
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
            $pathLabel.Text = $script:scanPath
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
$timer = New-Object Windows.Forms.Timer
$timer.Interval = 100
function Set-Busy([bool]$value) {
    $script:busy = $value
    foreach ($c in @($run,$preset,$checks,$choose,$open,$clear,$copy,$save)) { $c.Enabled = -not $value }
    $stop.Enabled = $value
}
function Finish-Run {
    $timer.Stop()
    $done = if ($script:cancel) { 'Остановлено между шагами' } else { 'Выполнение завершено' }
    Add-Log ''
    Add-Log "[$done] Ошибок: $script:failed. Системные настройки не изменялись."
    $status.Text = "$done | ошибок: $script:failed"
    Set-Busy $false
}
$run.Add_Click({
    if ($script:busy) { return }
    $script:queue = @($checks.CheckedIndices | ForEach-Object { [int]$_ } | Sort-Object)
    if ($script:queue.Count -eq 0) { $status.Text='Выберите хотя бы один шаг.'; return }
    $script:position = 0
    $script:failed = 0
    $script:cancel = $false
    $output.Clear()
    Add-Log ('FLOW. / '+(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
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
    $deadline = [DateTime]::UtcNow.AddSeconds(90)
    $script:smokeError = $null
    $script:smokeRan = $false
    try {
        [IO.File]::WriteAllText((Join-Path $fixture 'example.txt'),'FLOW smoke fixture')
        [IO.File]::WriteAllBytes((Join-Path $fixture 'example.png'),[byte[]]@(1,2,3,4))
        $script:scanPath = $fixture
        $pathLabel.Text = $fixture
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
                    if ($output.Text -notmatch 'Документы' -or $output.Text -notmatch 'Изображения') { throw 'Incorrect file grouping.' }
                    if (@([IO.Directory]::GetFiles($fixture)).Count -ne 2) { throw 'Fixture files changed.' }
                } catch { $script:smokeError = $_.Exception.Message }
                $form.Close()
            }
        })
        [void]$form.ShowDialog()
        Write-Output $output.Text
        if (-not $script:smokeRan) { throw 'UI did not start the test.' }
        if ($script:smokeError) { throw $script:smokeError }
        Write-Output 'FLOW smoke test passed: UI + all 7 tasks.'
    } finally {
        $watch.Stop()
        $watch.Dispose()
        foreach ($name in @('example.txt','example.png')) {
            [IO.File]::Delete((Join-Path $fixture $name))
        }
        [IO.Directory]::Delete($fixture)
        $form.Dispose()
    }
    return
}
[void]$form.ShowDialog()
$form.Dispose()
 { return 'Ссылки' }
        '^\.(ps1|bat|cmd|js|py|css|json)
        default { return 'Прочее' }
    }
}
function Read-System {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -OperationTimeoutSec 5
    $cpu = @(Get-CimInstance -ClassName Win32_Processor -OperationTimeoutSec 5 | Select-Object -ExpandProperty Name)
    $total = [double]$os.TotalVisibleMemorySize * 1024
    $free = [double]$os.FreePhysicalMemory * 1024
    @(
        "Windows: $($os.Caption) / $($os.Version)"
        "Процессор: $($cpu -join '; ')"
        "ОЗУ: $(Format-Size ($total-$free)) занято / $(Format-Size $total)"
        "Последний запуск: $($os.LastBootUpTime)"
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
function Read-Network {
    if (-not (Get-Command Get-NetAdapter -ErrorAction SilentlyContinue)) {
        throw 'Get-NetAdapter недоступен в этой системе.'
    }
    'Сетевые адаптеры (без внешних запросов):'
    Get-NetAdapter -ErrorAction Stop | Sort-Object Name | ForEach-Object {
        "  $($_.Name) | $($_.Status) | $($_.LinkSpeed)"
    }
    if (Get-Command Get-NetRoute -ErrorAction SilentlyContinue) {
        'Маршруты IPv4 по умолчанию:'
        $routes = @(Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue)
        if ($routes.Count -eq 0) { '  Не найдены или недоступны.' }
        $routes | Sort-Object RouteMetric | ForEach-Object {
            "  $($_.InterfaceAlias) | шлюз $($_.NextHop) | метрика маршрута $($_.RouteMetric)"
        }
    }
    'Это локальный снимок, не проверка доступности интернета.'
}
function Read-Vpn {
    $services = @(Get-Service -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -match 'amnezia|wireguard|zapret|windivert|hiddify'
    } | Sort-Object Name)
    if ($services.Count -eq 0) { 'Подходящие службы не обнаружены или недоступны.' }
    foreach ($s in $services) { "Служба: $($s.Name) | $($s.Status)" }
    try {
        $drivers = @(Get-CimInstance -ClassName Win32_SystemDriver -Filter "Name LIKE 'WinDivert%'" -OperationTimeoutSec 5)
        foreach ($d in $drivers) { "Драйвер: $($d.Name) | $($d.State) | запуск: $($d.StartMode)" }
        if ($drivers.Count -eq 0) { 'Драйверы WinDivert не обнаружены.' }
    } catch { "Сведения о драйверах недоступны: $($_.Exception.Message)" }
    'Состояние служб не гарантирует наличие или отсутствие VPN-трафика.'
    'Ни одна служба или драйвер не были изменены.'
}
function Read-Folder {
    $files = @(Get-FolderFiles)
    "Папка: $script:scanPath"
    if ($files.Count -gt 2000) {
        'Ограничение: показаны первые 2000 файлов, итог неполный.'
        $files = @($files | Select-Object -First 2000)
    }
    $sum = ($files | Measure-Object Length -Sum).Sum
    "Файлов: $($files.Count) | размер: $(Format-Size $sum)"
    'Крупнейшие файлы среди просмотренных:'
    $files | Sort-Object Length -Descending | Select-Object -First 15 | ForEach-Object {
        '  {0}  |  {1}' -f (Format-Size $_.Length),$_.Name
    }
}
function Read-SortPlan {
    $files = @(Get-FolderFiles)
    "Папка: $script:scanPath"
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
$tasks = @(
    @{ Title='Система и память'; Run={ Read-System } }
    @{ Title='Свободное место на дисках'; Run={ Read-Disks } }
    @{ Title='Топ процессов по памяти'; Run={ Read-Processes } }
    @{ Title='Сеть и маршруты'; Run={ Read-Network } }
    @{ Title='AmneziaWG / Zapret / WinDivert'; Run={ Read-Vpn } }
    @{ Title='Крупные файлы в папке'; Run={ Read-Folder } }
    @{ Title='План сортировки папки'; Run={ Read-SortPlan } }
)
$script:scanPath = Get-DownloadsPath
$script:busy = $false
$script:queue = @()
$script:position = 0
$script:failed = 0
$script:cancel = $false
$form = New-Object Windows.Forms.Form
$form.Text = 'FLOW. / Windows 0.1.0'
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
$title = New-Label 'FLOW.    /    ЛОКАЛЬНЫЕ СЦЕНАРИИ'
$title.Font = New-Object Drawing.Font('Segoe UI',18)
$title.ForeColor = $fg
$title.Anchor = 'Left'
$root.Controls.Add($title,0,0)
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
$bar.Controls.AddRange(@($run,$stop,$copy,$save,$clear))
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
[void]$preset.Items.AddRange(@('Снимок компьютера','Проблемы с VPN / сетью','Разбор загрузок','Полная диагностика','Свой набор'))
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
        0 { @(0,1,2) }
        1 { @(3,4) }
        2 { @(5,6) }
        3 { @(0,1,2,3,4,5,6) }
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
        try { $preset.SelectedIndex = 4 } finally { $script:settingPreset = $false }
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
            $pathLabel.Text = $script:scanPath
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
$timer = New-Object Windows.Forms.Timer
$timer.Interval = 100
function Set-Busy([bool]$value) {
    $script:busy = $value
    foreach ($c in @($run,$preset,$checks,$choose,$open,$clear,$copy,$save)) { $c.Enabled = -not $value }
    $stop.Enabled = $value
}
function Finish-Run {
    $timer.Stop()
    $done = if ($script:cancel) { 'Остановлено между шагами' } else { 'Выполнение завершено' }
    Add-Log ''
    Add-Log "[$done] Ошибок: $script:failed. Системные настройки не изменялись."
    $status.Text = "$done | ошибок: $script:failed"
    Set-Busy $false
}
$run.Add_Click({
    if ($script:busy) { return }
    $script:queue = @($checks.CheckedIndices | ForEach-Object { [int]$_ } | Sort-Object)
    if ($script:queue.Count -eq 0) { $status.Text='Выберите хотя бы один шаг.'; return }
    $script:position = 0
    $script:failed = 0
    $script:cancel = $false
    $output.Clear()
    Add-Log ('FLOW. / '+(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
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
    $deadline = [DateTime]::UtcNow.AddSeconds(90)
    $script:smokeError = $null
    $script:smokeRan = $false
    try {
        [IO.File]::WriteAllText((Join-Path $fixture 'example.txt'),'FLOW smoke fixture')
        [IO.File]::WriteAllBytes((Join-Path $fixture 'example.png'),[byte[]]@(1,2,3,4))
        $script:scanPath = $fixture
        $pathLabel.Text = $fixture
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
                    if ($output.Text -notmatch 'Документы' -or $output.Text -notmatch 'Изображения') { throw 'Incorrect file grouping.' }
                    if (@([IO.Directory]::GetFiles($fixture)).Count -ne 2) { throw 'Fixture files changed.' }
                } catch { $script:smokeError = $_.Exception.Message }
                $form.Close()
            }
        })
        [void]$form.ShowDialog()
        Write-Output $output.Text
        if (-not $script:smokeRan) { throw 'UI did not start the test.' }
        if ($script:smokeError) { throw $script:smokeError }
        Write-Output 'FLOW smoke test passed: UI + all 7 tasks.'
    } finally {
        $watch.Stop()
        $watch.Dispose()
        foreach ($name in @('example.txt','example.png')) {
            [IO.File]::Delete((Join-Path $fixture $name))
        }
        [IO.Directory]::Delete($fixture)
        $form.Dispose()
    }
    return
}
[void]$form.ShowDialog()
$form.Dispose()
 { return 'Код' }
        default { return 'Прочее' }
    }
}
function Read-System {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -OperationTimeoutSec 5
    $cpu = @(Get-CimInstance -ClassName Win32_Processor -OperationTimeoutSec 5 | Select-Object -ExpandProperty Name)
    $total = [double]$os.TotalVisibleMemorySize * 1024
    $free = [double]$os.FreePhysicalMemory * 1024
    @(
        "Windows: $($os.Caption) / $($os.Version)"
        "Процессор: $($cpu -join '; ')"
        "ОЗУ: $(Format-Size ($total-$free)) занято / $(Format-Size $total)"
        "Последний запуск: $($os.LastBootUpTime)"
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
function Read-Network {
    if (-not (Get-Command Get-NetAdapter -ErrorAction SilentlyContinue)) {
        throw 'Get-NetAdapter недоступен в этой системе.'
    }
    'Сетевые адаптеры (без внешних запросов):'
    Get-NetAdapter -ErrorAction Stop | Sort-Object Name | ForEach-Object {
        "  $($_.Name) | $($_.Status) | $($_.LinkSpeed)"
    }
    if (Get-Command Get-NetRoute -ErrorAction SilentlyContinue) {
        'Маршруты IPv4 по умолчанию:'
        $routes = @(Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue)
        if ($routes.Count -eq 0) { '  Не найдены или недоступны.' }
        $routes | Sort-Object RouteMetric | ForEach-Object {
            "  $($_.InterfaceAlias) | шлюз $($_.NextHop) | метрика маршрута $($_.RouteMetric)"
        }
    }
    'Это локальный снимок, не проверка доступности интернета.'
}
function Read-Vpn {
    $services = @(Get-Service -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -match 'amnezia|wireguard|zapret|windivert|hiddify'
    } | Sort-Object Name)
    if ($services.Count -eq 0) { 'Подходящие службы не обнаружены или недоступны.' }
    foreach ($s in $services) { "Служба: $($s.Name) | $($s.Status)" }
    try {
        $drivers = @(Get-CimInstance -ClassName Win32_SystemDriver -Filter "Name LIKE 'WinDivert%'" -OperationTimeoutSec 5)
        foreach ($d in $drivers) { "Драйвер: $($d.Name) | $($d.State) | запуск: $($d.StartMode)" }
        if ($drivers.Count -eq 0) { 'Драйверы WinDivert не обнаружены.' }
    } catch { "Сведения о драйверах недоступны: $($_.Exception.Message)" }
    'Состояние служб не гарантирует наличие или отсутствие VPN-трафика.'
    'Ни одна служба или драйвер не были изменены.'
}
function Read-Folder {
    $files = @(Get-FolderFiles)
    "Папка: $script:scanPath"
    if ($files.Count -gt 2000) {
        'Ограничение: показаны первые 2000 файлов, итог неполный.'
        $files = @($files | Select-Object -First 2000)
    }
    $sum = ($files | Measure-Object Length -Sum).Sum
    "Файлов: $($files.Count) | размер: $(Format-Size $sum)"
    'Крупнейшие файлы среди просмотренных:'
    $files | Sort-Object Length -Descending | Select-Object -First 15 | ForEach-Object {
        '  {0}  |  {1}' -f (Format-Size $_.Length),$_.Name
    }
}
function Read-SortPlan {
    $files = @(Get-FolderFiles)
    "Папка: $script:scanPath"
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
$tasks = @(
    @{ Title='Система и память'; Run={ Read-System } }
    @{ Title='Свободное место на дисках'; Run={ Read-Disks } }
    @{ Title='Топ процессов по памяти'; Run={ Read-Processes } }
    @{ Title='Сеть и маршруты'; Run={ Read-Network } }
    @{ Title='AmneziaWG / Zapret / WinDivert'; Run={ Read-Vpn } }
    @{ Title='Крупные файлы в папке'; Run={ Read-Folder } }
    @{ Title='План сортировки папки'; Run={ Read-SortPlan } }
)
$script:scanPath = Get-DownloadsPath
$script:busy = $false
$script:queue = @()
$script:position = 0
$script:failed = 0
$script:cancel = $false
$form = New-Object Windows.Forms.Form
$form.Text = 'FLOW. / Windows 0.1.0'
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
$title = New-Label 'FLOW.    /    ЛОКАЛЬНЫЕ СЦЕНАРИИ'
$title.Font = New-Object Drawing.Font('Segoe UI',18)
$title.ForeColor = $fg
$title.Anchor = 'Left'
$root.Controls.Add($title,0,0)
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
$bar.Controls.AddRange(@($run,$stop,$copy,$save,$clear))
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
[void]$preset.Items.AddRange(@('Снимок компьютера','Проблемы с VPN / сетью','Разбор загрузок','Полная диагностика','Свой набор'))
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
        0 { @(0,1,2) }
        1 { @(3,4) }
        2 { @(5,6) }
        3 { @(0,1,2,3,4,5,6) }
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
        try { $preset.SelectedIndex = 4 } finally { $script:settingPreset = $false }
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
            $pathLabel.Text = $script:scanPath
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
$timer = New-Object Windows.Forms.Timer
$timer.Interval = 100
function Set-Busy([bool]$value) {
    $script:busy = $value
    foreach ($c in @($run,$preset,$checks,$choose,$open,$clear,$copy,$save)) { $c.Enabled = -not $value }
    $stop.Enabled = $value
}
function Finish-Run {
    $timer.Stop()
    $done = if ($script:cancel) { 'Остановлено между шагами' } else { 'Выполнение завершено' }
    Add-Log ''
    Add-Log "[$done] Ошибок: $script:failed. Системные настройки не изменялись."
    $status.Text = "$done | ошибок: $script:failed"
    Set-Busy $false
}
$run.Add_Click({
    if ($script:busy) { return }
    $script:queue = @($checks.CheckedIndices | ForEach-Object { [int]$_ } | Sort-Object)
    if ($script:queue.Count -eq 0) { $status.Text='Выберите хотя бы один шаг.'; return }
    $script:position = 0
    $script:failed = 0
    $script:cancel = $false
    $output.Clear()
    Add-Log ('FLOW. / '+(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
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
    $deadline = [DateTime]::UtcNow.AddSeconds(90)
    $script:smokeError = $null
    $script:smokeRan = $false
    try {
        [IO.File]::WriteAllText((Join-Path $fixture 'example.txt'),'FLOW smoke fixture')
        [IO.File]::WriteAllBytes((Join-Path $fixture 'example.png'),[byte[]]@(1,2,3,4))
        $script:scanPath = $fixture
        $pathLabel.Text = $fixture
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
                    if ($output.Text -notmatch 'Документы' -or $output.Text -notmatch 'Изображения') { throw 'Incorrect file grouping.' }
                    if (@([IO.Directory]::GetFiles($fixture)).Count -ne 2) { throw 'Fixture files changed.' }
                } catch { $script:smokeError = $_.Exception.Message }
                $form.Close()
            }
        })
        [void]$form.ShowDialog()
        Write-Output $output.Text
        if (-not $script:smokeRan) { throw 'UI did not start the test.' }
        if ($script:smokeError) { throw $script:smokeError }
        Write-Output 'FLOW smoke test passed: UI + all 7 tasks.'
    } finally {
        $watch.Stop()
        $watch.Dispose()
        foreach ($name in @('example.txt','example.png')) {
            [IO.File]::Delete((Join-Path $fixture $name))
        }
        [IO.Directory]::Delete($fixture)
        $form.Dispose()
    }
    return
}
[void]$form.ShowDialog()
$form.Dispose()
