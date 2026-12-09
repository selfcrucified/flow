# FLOW. Explicit local snapshots; no automatic persistence or cleanup.
function Get-FlowSnapshot {
    $s=[ordered]@{ Schema=1; Utc=[DateTime]::UtcNow.ToString('o'); Build=$null; BootUtc=$null; Cpu=$null; RamUsed=$null; RamTotal=$null; Disks=@(); Tunnel=$null; Zapret=$null }
    try {
        $os=Get-CimInstance Win32_OperatingSystem -OperationTimeoutSec 4 -ErrorAction Stop
        $s.Build=[string]$os.Version
        $s.BootUtc=([datetime]$os.LastBootUpTime).ToUniversalTime().ToString('o')
        $total=[double]$os.TotalVisibleMemorySize*1024
        $used=$total-([double]$os.FreePhysicalMemory*1024)
        if ($total -gt 0 -and $used -ge 0 -and $used -le $total) { $s.RamTotal=$total; $s.RamUsed=$used }
    } catch {}
    try {
        $cpu=Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -OperationTimeoutSec 3 -ErrorAction Stop
        if ($null -ne $cpu.PercentProcessorTime -and $cpu.PercentProcessorTime -le 100) { $s.Cpu=[double]$cpu.PercentProcessorTime }
    } catch {}
    foreach ($d in [IO.DriveInfo]::GetDrives()) {
        try {
            if ($d.DriveType -eq 'Fixed' -and $d.IsReady -and $d.TotalSize -gt 0) {
                $s.Disks+=@([pscustomobject]@{Drive=$d.Name;Total=[double]$d.TotalSize;Free=[double]$d.AvailableFreeSpace})
            }
        } catch {}
    }
    try {
        $services=@(Get-Service -ErrorAction Stop)
        $tunnels=@($services | Where-Object { $_.Name -match '^(AmneziaWG|WireGuard)Tunnel\$' })
        $zap=@($services | Where-Object Name -eq 'zapret')
        $s.Tunnel=if ($tunnels.Count -eq 0) {'NotDetected'} elseif (@($tunnels | Where-Object Status -eq 'Running').Count -gt 0) {'Running'} else {'NotRunning'}
        $s.Zapret=if ($zap.Count -eq 0) {'NotDetected'} else {[string]$zap[0].Status}
    } catch {}
    [pscustomobject]$s
}
function Test-FlowNumber($n,[double]$min,[double]$max) {
    if ($null -eq $n) { return $false }
    if ($n -isnot [ValueType] -or $n -is [bool] -or $n -is [datetime]) { return $false }
    try { $v=[double]$n; return (-not [double]::IsNaN($v) -and -not [double]::IsInfinity($v) -and $v -ge $min -and $v -le $max) } catch { return $false }
}
function Test-FlowSnapshot($s) {
    if ($null -eq $s -or $s.Schema -ne 1 -or $s.Utc -isnot [string]) { return $false }
    $date=[datetimeoffset]::MinValue
    if (-not [datetimeoffset]::TryParse($s.Utc,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$date)) { return $false }
    if ($null -ne $s.Build -and ($s.Build -isnot [string] -or $s.Build -notmatch '^\d+(\.\d+){1,4}$')) { return $false }
    if ($null -ne $s.BootUtc -and ($s.BootUtc -isnot [string] -or -not [datetimeoffset]::TryParse($s.BootUtc,[ref]$date))) { return $false }
    if ($null -ne $s.Cpu -and -not (Test-FlowNumber $s.Cpu 0 100)) { return $false }
    if ($null -ne $s.RamTotal -or $null -ne $s.RamUsed) {
        if (-not (Test-FlowNumber $s.RamTotal 1 1PB) -or -not (Test-FlowNumber $s.RamUsed 0 $s.RamTotal)) { return $false }
    }
    if (@($s.Disks).Count -gt 26) { return $false }
    $seen=@{}
    foreach ($d in @($s.Disks)) {
        if ($d.Drive -isnot [string] -or $d.Drive -notmatch '^[A-Za-z]:\\$' -or $seen.ContainsKey($d.Drive)) { return $false }
        if (-not (Test-FlowNumber $d.Total 1 1PB) -or -not (Test-FlowNumber $d.Free 0 $d.Total)) { return $false }
        $seen[$d.Drive]=$true
    }
    foreach ($v in @($s.Tunnel,$s.Zapret)) {
        if ($null -ne $v -and $v -notin @('NotDetected','Running','NotRunning','Stopped','StartPending','StopPending','ContinuePending','PausePending','Paused')) { return $false }
    }
    return $true
}
function Assert-FlowSnapshotDirectory([string]$dir,[switch]$Create) {
    if ($dir -notmatch '^[A-Za-z]:\\') { throw 'Хранилище должно находиться на локальном диске.' }
    if ($Create) { [void][IO.Directory]::CreateDirectory($dir) }
    if ([IO.Directory]::Exists($dir)) {
        $item=Get-Item -LiteralPath $dir -Force -ErrorAction Stop
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'Хранилище является ссылкой; доступ запрещён.' }
    }
}
function Save-FlowSnapshot([string]$dir,$snapshot) {
    if (-not (Test-FlowSnapshot $snapshot)) { throw 'Некорректный снимок.' }
    Assert-FlowSnapshotDirectory $dir -Create
    $files=@(Get-ChildItem -LiteralPath $dir -File -Filter 'snapshot-*.json' -ErrorAction Stop | Select-Object -First 500)
    if ($files.Count -ge 500) { throw 'Лимит 500 снимков. Автоматического удаления нет.' }
    $name='snapshot-'+[DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffffff')+'-'+[Guid]::NewGuid().ToString('N')+'.json'
    $path=Join-Path $dir $name
    $bytes=[Text.Encoding]::UTF8.GetBytes(($snapshot | ConvertTo-Json -Depth 5 -Compress))
    $stream=[IO.File]::Open($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $stream.Write($bytes,0,$bytes.Length); $stream.Flush() } finally { $stream.Dispose() }
    return $path
}
function Read-FlowSnapshots([string]$dir) {
    Assert-FlowSnapshotDirectory $dir
    if (-not [IO.Directory]::Exists($dir)) { return }
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -File -Filter 'snapshot-*.json' -ErrorAction Stop | Sort-Object Name -Descending | Select-Object -First 500)) {
        try {
            if ($f.Name -notmatch '^snapshot-\d{8}T\d{13}-[a-f0-9]{32}\.json$' -or $f.Length -gt 65536 -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
            $s=[IO.File]::ReadAllText($f.FullName,[Text.Encoding]::UTF8) | ConvertFrom-Json -ErrorAction Stop
            if (Test-FlowSnapshot $s) { $s }
        } catch { continue }
    }
}
function Compare-FlowSnapshots($old,$new) {
    'Сравнение двух моментальных снимков. Не доказательство причин или длительной нагрузки.'
    if ($old.Build -and $new.Build -and $old.Build -ne $new.Build) { "ИЗМЕНЕНИЕ: Windows $($old.Build) -> $($new.Build)" }
    if ($old.BootUtc -and $new.BootUtc -and $old.BootUtc -ne $new.BootUtc) { 'ИЗМЕНЕНИЕ: между снимками был новый запуск Windows.' }
    if ($null -ne $old.Cpu -and $null -ne $new.Cpu) { 'CPU: {0:N0}% -> {1:N0}% (моментальные значения)' -f $old.Cpu,$new.Cpu }
    else { 'CPU: данных для сравнения нет.' }
    if ($old.RamTotal -gt 0 -and $new.RamTotal -gt 0) {
        'ОЗУ занято: {0:N2} -> {1:N2} ГБ; изменение {2:+0.00;-0.00;0.00} ГБ' -f ($old.RamUsed/1GB),($new.RamUsed/1GB),(($new.RamUsed-$old.RamUsed)/1GB)
        if ($old.RamTotal -ne $new.RamTotal) { 'ИЗМЕНЕНИЕ: доступный Windows объём ОЗУ изменился.' }
    } else { 'ОЗУ: данных для сравнения нет.' }
    foreach ($d in @($new.Disks)) {
        $before=$old.Disks | Where-Object Drive -eq $d.Drive | Select-Object -First 1
        $pct=100*$d.Free/$d.Total
        if (-not $before) { "ИЗМЕНЕНИЕ: появился диск $($d.Drive) (буква тома)." }
        elseif ($before.Total -ne $d.Total) { "ИЗМЕНЕНИЕ: ёмкость $($d.Drive) изменилась; сравнение свободного места пропущено." }
        else {
            '{0} свободно: {1:N2} -> {2:N2} ГБ; изменение {3:+0.00;-0.00;0.00} ГБ' -f $d.Drive,($before.Free/1GB),($d.Free/1GB),(($d.Free-$before.Free)/1GB)
        }
        if ($pct -lt 10) { 'ВНИМАНИЕ: {0} свободно {1:N1}% (порог 10%).' -f $d.Drive,$pct }
    }
    foreach ($d in @($old.Disks)) { if ($d.Drive -notin @($new.Disks | ForEach-Object Drive)) { "ИЗМЕНЕНИЕ: $($d.Drive) не обнаружен в новом снимке." } }
    foreach ($key in @('Tunnel','Zapret')) {
        if ($null -ne $old.$key -and $null -ne $new.$key -and $old.$key -ne $new.$key) { "ИЗМЕНЕНИЕ: $key $($old.$key) -> $($new.$key)" }
    }
    if ($new.Tunnel -eq 'Running' -and $new.Zapret -eq 'Running') { 'ВНИМАНИЕ: туннель VPN и Zapret запущены одновременно. Возможен конфликт, но это не подтверждение сбоя.' }
    'Диски сопоставлены по буквам и ёмкости, не по серийным номерам. Службы не подтверждают прохождение трафика.'
}
function Show-FlowSnapshots {
    param([Windows.Forms.Form]$Owner,[switch]$Test)
    $dir=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'FLOW.Snapshots'
    if ($Test) { $dir=Join-Path ([IO.Path]::GetTempPath()) ('flow-snapshots-ci-'+[Guid]::NewGuid().ToString('N')) }
    $win=New-Object Windows.Forms.Form
    $win.Text='FLOW. / Снимки состояния'
    $win.Size=New-Object Drawing.Size(960,640)
    $win.MinimumSize=New-Object Drawing.Size(780,500)
    $win.StartPosition='CenterScreen'
    $win.BackColor=$bg; $win.ForeColor=$fg; $win.Font=New-Object Drawing.Font('Segoe UI',10)
    $layout=New-Object Windows.Forms.TableLayoutPanel
    $layout.Dock='Fill'; $layout.Padding=New-Object Windows.Forms.Padding(12)
    $layout.ColumnCount=1; $layout.RowCount=4
    [void]$layout.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    foreach ($h in @(44,44)) { [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$h))) }
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',52)))
    $win.Controls.Add($layout)
    $bar=New-Object Windows.Forms.FlowLayoutPanel
    $bar.Dock='Fill'
    $capture=New-Button 'Сохранить снимок' 175
    $capture.BackColor=$accent
    $reload=New-Button 'Обновить список' 165
    $bar.Controls.AddRange(@($capture,$reload))
    $layout.Controls.Add($bar,0,0)
    $select=New-Object Windows.Forms.FlowLayoutPanel
    $select.Dock='Fill'
    $a=New-Object Windows.Forms.ComboBox
    $b=New-Object Windows.Forms.ComboBox
    foreach ($c in @($a,$b)) { $c.Width=220; $c.DropDownStyle='DropDownList'; $c.BackColor=$panel; $c.ForeColor=$fg }
    $select.Controls.AddRange(@((New-Label 'Базовый'),$a,(New-Label 'Новый'),$b))
    $layout.Controls.Add($select,0,1)
    $report=New-Object Windows.Forms.TextBox
    $report.Dock='Fill'; $report.Multiline=$true; $report.ReadOnly=$true; $report.ScrollBars='Vertical'; $report.BackColor=$panel; $report.ForeColor=$fg
    $report.Font=New-Object Drawing.Font('Consolas',10)
    $layout.Controls.Add($report,0,2)
    $foot=New-Label ('Только явное сохранение · '+$dir)
    $foot.AutoSize=$false; $foot.Dock='Fill'
    $layout.Controls.Add($foot,0,3)
    $state=@{Rows=@(); Loading=$false; Error=$null; Captured=0}
    function Update-SnapshotComparison {
        if ($state.Loading) { return }
        if ($state.Rows.Count -eq 0) { $report.Text='Снимков пока нет. Нажми «Сохранить снимок». Никаких автоматических записей.'; return }
        if ($state.Rows.Count -eq 1) {
            $one=$state.Rows[0]
            $report.Text="Первый снимок сохранён. Для сравнения нужен второй.$NL$NL"+(@(Compare-FlowSnapshots $one $one) -join $NL)
            return
        }
        if ($a.SelectedIndex -lt 0 -or $b.SelectedIndex -lt 0) { return }
        $report.Text=(@(Compare-FlowSnapshots $state.Rows[$a.SelectedIndex] $state.Rows[$b.SelectedIndex]) -join [Environment]::NewLine)
    }
    function Reload-Snapshots {
        $state.Loading=$true
        try {
            $state.Rows=@(Read-FlowSnapshots $dir | Sort-Object { [datetimeoffset]::Parse($_.Utc).UtcDateTime } -Descending)
            $a.Items.Clear(); $b.Items.Clear()
            foreach ($s in $state.Rows) {
                $label=([datetimeoffset]::Parse($s.Utc)).ToLocalTime().ToString('dd.MM.yyyy HH:mm:ss.fff')
                [void]$a.Items.Add($label); [void]$b.Items.Add($label)
            }
            if ($state.Rows.Count -gt 0) { $b.SelectedIndex=0; $a.SelectedIndex=[Math]::Min(1,$state.Rows.Count-1) }
        } finally { $state.Loading=$false }
        Update-SnapshotComparison
    }
    $a.Add_SelectedIndexChanged({ Update-SnapshotComparison })
    $b.Add_SelectedIndexChanged({ Update-SnapshotComparison })
    $reload.Add_Click({ try { Reload-Snapshots } catch { $report.Text=$_.Exception.Message } })
    $capture.Add_Click({
        $capture.Enabled=$false
        try {
            $report.Text='Получение моментального снимка...'; $report.Refresh()
            $snapshot=Get-FlowSnapshot
            if ($null -eq $snapshot.RamTotal -and $null -eq $snapshot.Cpu -and @($snapshot.Disks).Count -eq 0) { throw 'Нет доступных показателей для сохранения.' }
            [void](Save-FlowSnapshot $dir $snapshot)
            $state.Captured++
            Reload-Snapshots
        } catch { $state.Error=$_.Exception.Message; $report.Text="Снимок не сохранён: $($state.Error)" }
        finally { $capture.Enabled=$true }
    })
    try {
        Reload-Snapshots
        if ($Test) {
            $win.Add_Shown({
                try {
                    if ([IO.Directory]::Exists($dir)) { throw 'Unexpected persistence on open.' }
                    $capture.PerformClick()
                    if ($state.Captured -ne 1 -or $state.Rows.Count -ne 1) { throw "Capture/read failed: $($state.Error)" }
                    $old=$state.Rows[0]
                    $new=Get-FlowSnapshot
                    $new.Utc=[DateTime]::UtcNow.AddSeconds(1).ToString('o')
                    [void](Save-FlowSnapshot $dir $new)
                    Reload-Snapshots
                    if ($state.Rows.Count -ne 2 -or $report.Text -notmatch 'Сравнение двух') { throw 'Comparison UI missing.' }
                    $fixture=[pscustomobject]@{Schema=1;Utc=[DateTime]::UtcNow.ToString('o');Build='10.0.1';BootUtc=$null;Cpu=0;RamTotal=16GB;RamUsed=4GB;Disks=@([pscustomobject]@{Drive='C:\';Total=100GB;Free=20GB});Tunnel='Stopped';Zapret='Running'}
                    $changed=$fixture | ConvertTo-Json -Depth 5 | ConvertFrom-Json
                    $changed.Disks[0].Free=5GB; $changed.Tunnel='Running'
                    $txt=@(Compare-FlowSnapshots $fixture $changed) -join ' '
                    if ($txt -notmatch 'порог 10%' -or $txt -notmatch 'одновременно') { throw 'Warning rules failed.' }
                    $changed.Cpu=101
                    if (Test-FlowSnapshot $changed) { throw 'Invalid snapshot accepted.' }
                } catch { $state.Error=$_.Exception.Message }
                $win.Close()
            })
        }
        if ($Owner) { [void]$win.ShowDialog($Owner) } else { [void]$win.ShowDialog() }
        if ($Test) { if ($state.Error) { throw $state.Error }; if ($state.Captured -ne 1) { throw 'Capture test did not run.' }; Write-Output 'FLOW snapshots passed: opt-in capture, persistence, comparison, warning rules, validation.' }
    } finally {
        $win.Dispose()
        if ($Test -and [IO.Directory]::Exists($dir)) {
            foreach ($f in [IO.Directory]::GetFiles($dir,'snapshot-*.json')) { [IO.File]::Delete($f) }
            [IO.Directory]::Delete($dir)
        }
    }
}
