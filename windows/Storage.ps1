# FLOW disk analysis UI. Scan metadata only, never file contents.
function Show-FlowDiskScan {
    param([Windows.Forms.Form]$Owner,[switch]$Test)
    if (-not ('Flow.DiskScan' -as [type])) { Add-Type -Path (Join-Path $PSScriptRoot 'DiskScan.cs') -ErrorAction Stop }
    $fixture=$null
    if ($Test) {
        $fixture=Join-Path ([IO.Path]::GetTempPath()) ('flow-disk-ci-'+[Guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory((Join-Path $fixture 'nested'))
        [IO.File]::WriteAllBytes((Join-Path $fixture 'a.txt'),[byte[]]@(1,2,3))
        [IO.File]::WriteAllBytes((Join-Path $fixture 'nested\b.bin'),[byte[]]@(4,5,6,7,8))
        [IO.File]::WriteAllBytes((Join-Path $fixture 'nested\pagefile.sys'),[byte[]]@(0,0))
    }
    $win=New-Object Windows.Forms.Form
    $win.Text='FLOW. / Диски и файлы'
    $win.StartPosition='CenterScreen'
    $win.Size=New-Object Drawing.Size(1100,740)
    $win.MinimumSize=New-Object Drawing.Size(790,560)
    $win.BackColor=$bg; $win.ForeColor=$fg
    $win.Font=New-Object Drawing.Font('Segoe UI',10)
    $layout=New-Object Windows.Forms.TableLayoutPanel
    $layout.Dock='Fill'; $layout.Padding=New-Object Windows.Forms.Padding(12)
    $layout.ColumnCount=1; $layout.RowCount=5
    [void]$layout.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    foreach ($h in @(42,44,44)) { [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$h))) }
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',44)))
    $win.Controls.Add($layout)
    $heading=New-Label 'FLOW. / STORAGE'
    $heading.Font=New-Object Drawing.Font('Segoe UI',18)
    $heading.ForeColor=$fg; $heading.Anchor='Left'
    $layout.Controls.Add($heading,0,0)
    $pathBar=New-Object Windows.Forms.TableLayoutPanel
    $pathBar.Dock='Fill'; $pathBar.ColumnCount=2; $pathBar.RowCount=1
    [void]$pathBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    [void]$pathBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',130)))
    $path=New-Object Windows.Forms.TextBox
    $path.Dock='Fill'; $path.ReadOnly=$true; $path.BackColor=$panel; $path.ForeColor=$fg
    $path.Text=if ($Test) {$fixture} else {Get-DownloadsPath}
    $choose=New-Button 'Выбрать' 120
    $pathBar.Controls.Add($path,0,0); $pathBar.Controls.Add($choose,1,0)
    $layout.Controls.Add($pathBar,0,1)
    $bar=New-Object Windows.Forms.FlowLayoutPanel
    $bar.Dock='Fill'; $bar.WrapContents=$false
    $start=New-Button 'Сканировать' 145
    $start.BackColor=$accent
    $stop=New-Button 'Остановить' 125; $stop.Enabled=$false
    $limit=New-Object Windows.Forms.ComboBox
    $limit.Width=165; $limit.DropDownStyle='DropDownList'; $limit.BackColor=$panel; $limit.ForeColor=$fg
    [void]$limit.Items.AddRange(@('100 000 записей','500 000 записей','2 000 000 записей'))
    $limit.SelectedIndex=1
    $copy=New-Button 'Копировать' 120
    $copy.Enabled=$false
    $bar.Controls.AddRange(@($start,$stop,$limit,$copy))
    $layout.Controls.Add($bar,0,2)
    $report=New-Object Windows.Forms.TextBox
    $report.Dock='Fill'; $report.Multiline=$true; $report.ReadOnly=$true
    $report.ScrollBars='Both'; $report.WordWrap=$false
    $report.BackColor=$bg; $report.ForeColor=$fg
    $report.Font=New-Object Drawing.Font('Consolas',10)
    $report.Text='Выбери папку или диск. FLOW читает только метаданные, не содержимое файлов.'
    $layout.Controls.Add($report,0,3)
    $status=New-Label 'Только чтение. Лимит времени 180 с; отмена между операциями файловой системы.'
    $status.AutoSize=$false; $status.Dock='Fill'
    $layout.Controls.Add($status,0,4)
    $state=@{Job=$null;Result=$null;Closing=$false;Error=$null;Deadline=[DateTime]::UtcNow.AddSeconds(90)}
    function Set-ScanBusy([bool]$busy) {
        foreach ($c in @($start,$choose,$limit)) {$c.Enabled=-not $busy}
        $stop.Enabled=$busy
        $copy.Enabled=(-not $busy -and $null -ne $state.Result)
    }
    function Show-ScanResult($r) {
        $lines=New-Object 'System.Collections.Generic.List[string]'
        $reason=switch ($r.StopReason) {
            'Complete' {'Обход завершён'}
            'Cancelled' {'Отменено'}
            'TimeLimit' {'Достигнут лимит времени'}
            'EntryLimit' {'Достигнут лимит записей'}
            default {'Ошибка обхода'}
        }
        [void]$lines.Add("$reason | $($r.Root)")
        [void]$lines.Add("Файлов: $($r.Files) | каталогов: $($r.Dirs) | записей: $($r.Entries)")
        [void]$lines.Add("Логический размер: $(Format-Size $r.Bytes) | пропущено: $($r.Skipped) | ошибок доступа/чтения: $($r.Errors)")
        [void]$lines.Add(('Время: {0:N2} с' -f $r.Seconds))
        if ($r.StopReason -ne 'Complete' -or $r.Skipped -gt 0 -or $r.Errors -gt 0) { [void]$lines.Add('ВНИМАНИЕ: результат неполный; объём относится только к учтённым файлам.') }
        [void]$lines.Add('Логический размер: жёсткие ссылки могут учитываться повторно. Не равно занятым кластерам.')
        [void]$lines.Add(''); [void]$lines.Add('ПАПКИ ВЕРХНЕГО УРОВНЯ (до 100)')
        foreach ($x in @($r.Folders | Select-Object -First 100)) {
            [void]$lines.Add(('{0,14} | {1,9} файлов | {2}' -f (Format-Size $x.Bytes),$x.Count,$x.Name))
        }
        [void]$lines.Add(''); [void]$lines.Add('РАСШИРЕНИЯ (до 100)')
        foreach ($x in @($r.Extensions | Select-Object -First 100)) {
            [void]$lines.Add(('{0,14} | {1,9} файлов | {2}' -f (Format-Size $x.Bytes),$x.Count,$x.Name))
        }
        [void]$lines.Add(''); [void]$lines.Add('КРУПНЕЙШИЕ ФАЙЛЫ (до 100)')
        foreach ($x in $r.Largest) { [void]$lines.Add(('{0,14} | {1}' -f (Format-Size $x.Bytes),$x.Name)) }
        $report.Text=$lines -join [Environment]::NewLine
        $status.Text="$reason. Ничего не изменено."
    }
    $choose.Add_Click({
        $dlg=New-Object Windows.Forms.FolderBrowserDialog
        $dlg.ShowNewFolderButton=$false
        $dlg.Description='Локальная папка или фиксированный диск'
        try {
            if ([IO.Directory]::Exists($path.Text)) {$dlg.SelectedPath=$path.Text}
            if ($dlg.ShowDialog($win) -eq 'OK') {$path.Text=$dlg.SelectedPath}
        } finally {$dlg.Dispose()}
    })
    $start.Add_Click({
        if ($state.Job) {return}
        try {
            $state.Result=$null
            $state.Error=$null
            $state.Job=[Flow.DiskScan]::Start($path.Text,@(100000,500000,2000000)[$limit.SelectedIndex],180)
            Set-ScanBusy $true
            $report.Text='Сканирование метаданных...'
            $status.Text='Сканирование...'
        } catch {$state.Error=$_.Exception.Message;$status.Text=$state.Error;Set-ScanBusy $false}
    })
    $stop.Add_Click({if ($state.Job) {$state.Job.Cancel();$stop.Enabled=$false;$status.Text='Запрошена остановка...'}})
    $copy.Add_Click({try {[Windows.Forms.Clipboard]::SetText($report.Text)} catch {$status.Text=$_.Exception.Message}})
    $tick=New-Object Windows.Forms.Timer
    $tick.Interval=250
    $tick.Add_Tick({
        try {
            if ($Test -and [DateTime]::UtcNow -gt $state.Deadline) {throw 'Disk scan UI timeout.'}
            if (-not $state.Job) {return}
            if (-not $state.Job.Work.IsCompleted) {
                if ($stop.Enabled) {$status.Text="Записей: $($state.Job.Entries) | файлов: $($state.Job.Files) | $(Format-Size $state.Job.Bytes)"}
                return
            }
            $job=$state.Job
            $state.Job=$null
            try {$state.Result=$job.Work.GetAwaiter().GetResult()} finally {$job.Dispose()}
            Show-ScanResult $state.Result
            Set-ScanBusy $false
            if ($Test) {
                $r=$state.Result
                if ($r.Files -ne 2 -or $r.Bytes -ne 8 -or $r.Skipped -ne 1 -or $r.Dirs -ne 1 -or $r.StopReason -ne 'Complete' -or $r.Errors -ne 0) {throw 'Nested fixture totals failed.'}
                if ($r.Folders.Count -ne 2 -or $r.Extensions.Count -ne 2 -or $r.Largest[0].Bytes -ne 5 -or $report.Text -notmatch 'КРУПНЕЙШИЕ ФАЙЛЫ') {throw 'Aggregation or report failed.'}
                $small=[Flow.DiskScan]::Start($fixture,1,30)
                try {
                    $v=$small.Work.GetAwaiter().GetResult()
                    if ($v.Entries -ne 1 -or $v.StopReason -ne 'EntryLimit') {throw 'Entry limit failed.'}
                } finally {$small.Dispose()}
                $invalid=$false
                try {[void][Flow.DiskScan]::Validate('\\example.invalid\share')} catch {$invalid=$true}
                if (-not $invalid) {throw 'UNC rejection failed.'}
                if ([IO.File]::ReadAllBytes((Join-Path $fixture 'nested\b.bin')).Length -ne 5) {throw 'Fixture modified.'}
                $win.Close()
            } elseif ($state.Closing) {$win.Close()}
        } catch {
            $state.Error=$_.Exception.Message
            $status.Text=$state.Error
            if ($state.Job) {$state.Job.Cancel()}
            Set-ScanBusy ($null -ne $state.Job)
            if (($Test -or $state.Closing) -and -not $state.Job) {$win.Close()}
        }
    })
    $win.Add_FormClosing({
        param($sender,$e)
        if ($state.Job) {
            $e.Cancel=$true; $state.Closing=$true
            $state.Job.Cancel();$stop.Enabled=$false
            $status.Text='Остановка перед закрытием...'
        }
    })
    $win.Add_Shown({
        $tick.Start()
        if ($Test) {$start.PerformClick();if (-not $state.Job) {$win.Close()}}
    })
    try {
        if ($Owner) {[void]$win.ShowDialog($Owner)} else {[void]$win.ShowDialog()}
        if ($Test) {
            if ($state.Error) {throw $state.Error}
            if ($null -eq $state.Result) {throw 'No scan result.'}
            Write-Output 'FLOW disk scan passed: nested metadata, exclusions, aggregation, bounds, UI and UNC rejection.'
        }
    } finally {
        $tick.Stop();$tick.Dispose();$win.Dispose()
        if ($state.Job) {$state.Job.Cancel()}
        if ($Test -and $fixture -and -not $state.Job) {
            [IO.File]::Delete((Join-Path $fixture 'a.txt'))
            [IO.File]::Delete((Join-Path $fixture 'nested\b.bin'))
            [IO.File]::Delete((Join-Path $fixture 'nested\pagefile.sys'))
            [IO.Directory]::Delete((Join-Path $fixture 'nested'))
            [IO.Directory]::Delete($fixture)
        }
    }
}
