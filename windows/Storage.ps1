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
    $pathBar.Dock='Fill'; $pathBar.ColumnCount=3; $pathBar.RowCount=1
    [void]$pathBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    [void]$pathBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',130)))
    [void]$pathBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',85)))
    $path=New-Object Windows.Forms.TextBox
    $path.Dock='Fill'; $path.ReadOnly=$true; $path.BackColor=$panel; $path.ForeColor=$fg
    $path.Text=if ($Test) {$fixture} else {Get-DownloadsPath}
    $choose=New-Button 'Выбрать' 120
    $pathBar.Controls.Add($path,0,0); $pathBar.Controls.Add($choose,1,0)
    $up=New-Button 'Вверх' 75
    $pathBar.Controls.Add($up,2,0)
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
    $duplicates=New-Button 'Дубликаты' 125
    $bar.Controls.AddRange(@($start,$stop,$limit,$copy,$duplicates))
    $layout.Controls.Add($bar,0,2)
    $report=New-Object Windows.Forms.TextBox
    $report.Dock='Fill'; $report.Multiline=$true; $report.ReadOnly=$true
    $report.ScrollBars='Both'; $report.WordWrap=$false
    $report.BackColor=$bg; $report.ForeColor=$fg
    $report.Font=New-Object Drawing.Font('Consolas',10)
    $report.Text='Выбери папку или диск. FLOW читает только метаданные, не содержимое файлов.'
    $tabs=New-Object Windows.Forms.TabControl
    $tabs.Dock='Fill'
    $reportTab=New-Object Windows.Forms.TabPage
    $reportTab.Text='Отчёт'; $reportTab.BackColor=$bg
    $reportTab.Controls.Add($report)
    $mapTab=New-Object Windows.Forms.TabPage
    $mapTab.Text='Карта'; $mapTab.BackColor=$bg
    $mapLayout=New-Object Windows.Forms.TableLayoutPanel
    $mapLayout.Dock='Fill';$mapLayout.ColumnCount=1;$mapLayout.RowCount=3
    [void]$mapLayout.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    [void]$mapLayout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',42)))
    [void]$mapLayout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',60)))
    [void]$mapLayout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',40)))
    $mapBar=New-Object Windows.Forms.FlowLayoutPanel
    $mapBar.Dock='Fill';$mapBar.WrapContents=$false
    $mapMode=New-Object Windows.Forms.ComboBox
    $mapMode.Width=170;$mapMode.DropDownStyle='DropDownList'
    [void]$mapMode.Items.AddRange(@('Папки','Расширения'));$mapMode.SelectedIndex=0
    $search=New-Object Windows.Forms.TextBox
    $search.Width=200;$search.BackColor=$panel;$search.ForeColor=$fg
    $mapBar.Controls.AddRange(@($mapMode,(New-Label 'Фильтр списка'),$search))
    $mapLayout.Controls.Add($mapBar,0,0)
    $mapCanvas=New-Object Windows.Forms.Panel
    $mapCanvas.Dock='Fill';$mapCanvas.BackColor=$bg
    $mapLayout.Controls.Add($mapCanvas,0,1)
    $mapList=New-Object Windows.Forms.ListView
    $mapList.Dock='Fill';$mapList.View='Details';$mapList.FullRowSelect=$true;$mapList.MultiSelect=$false
    $mapList.BackColor=$panel;$mapList.ForeColor=$fg
    [void]$mapList.Columns.Add('Имя',260)
    [void]$mapList.Columns.Add('Размер',135)
    [void]$mapList.Columns.Add('Файлов',100)
    [void]$mapList.Columns.Add('Доля',90)
    $mapLayout.Controls.Add($mapList,0,2)
    $mapTab.Controls.Add($mapLayout)
    $planTab=New-Object Windows.Forms.TabPage
    $planTab.Text='План (симуляция)';$planTab.BackColor=$bg
    $planLayout=New-Object Windows.Forms.TableLayoutPanel
    $planLayout.Dock='Fill';$planLayout.ColumnCount=1;$planLayout.RowCount=4
    [void]$planLayout.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    foreach ($height in @(42,42,42)) {[void]$planLayout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$height)))}
    [void]$planLayout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
    $planBar=New-Object Windows.Forms.FlowLayoutPanel
    $planBar.Dock='Fill'
    $sortPreview=New-Button 'План сортировки' 170
    $dupPreview=New-Button 'План карантина' 170;$dupPreview.Enabled=$false
    $planBar.Controls.AddRange(@($sortPreview,$dupPreview))
    $planLayout.Controls.Add($planBar,0,0)
    $groupPick=New-Object Windows.Forms.ComboBox
    $groupPick.Dock='Fill';$groupPick.DropDownStyle='DropDownList'
    $planLayout.Controls.Add($groupPick,0,1)
    $keepPick=New-Object Windows.Forms.ComboBox
    $keepPick.Dock='Fill';$keepPick.DropDownStyle='DropDownList'
    $planLayout.Controls.Add($keepPick,0,2)
    $planText=New-Object Windows.Forms.TextBox
    $planText.Dock='Fill';$planText.Multiline=$true;$planText.ReadOnly=$true;$planText.ScrollBars='Both';$planText.WordWrap=$false
    $planText.BackColor=$bg;$planText.ForeColor=$fg;$planText.Font=New-Object Drawing.Font('Consolas',10)
    $planText.Text='Только симуляция. Для карантина сначала найди дубликаты, выбери группу и файл, который нужно оставить.'
    $planLayout.Controls.Add($planText,0,3)
    $planTab.Controls.Add($planLayout)
    $tabs.TabPages.AddRange(@($reportTab,$mapTab,$planTab))
    $layout.Controls.Add($tabs,0,3)
    $status=New-Label 'Только чтение. Лимит времени 180 с; отмена между операциями файловой системы.'
    $status.AutoSize=$false; $status.Dock='Fill'
    $layout.Controls.Add($status,0,4)
    $state=@{Job=$null;Result=$null;Closing=$false;Error=$null;Mode=$false;Deadline=[DateTime]::UtcNow.AddSeconds(90)}
    $tip=New-Object Windows.Forms.ToolTip
    function Clear-ScanMap {
        $tip.RemoveAll()
        foreach ($control in @($mapCanvas.Controls | ForEach-Object {$_})) { $mapCanvas.Controls.Remove($control);$control.Dispose() }
        $mapList.Items.Clear()
    }
    function Open-ScanFolder($item) {
        if ($state.Job -or -not $item -or -not $item.Path) {return}
        $path.Text=$item.Path
        $start.PerformClick()
    }
    function Update-ScanMap {
        Clear-ScanMap
        if (-not $state.Result) {return}
        $r=$state.Result
        $items=if ($mapMode.SelectedIndex -eq 0) {$r.Folders} else {$r.Extensions}
        $tiles=@([Flow.StorageMap]::Build($items))
        $palette=@('#DC646E','#9BBCF5','#80D5A2','#E0A075','#B79CE5','#D6B66C','#C4C4C4','#393939')
        $w=$mapCanvas.ClientSize.Width;$h=$mapCanvas.ClientSize.Height
        if ($w -gt 0 -and $h -gt 0) {
            $index=0
            foreach ($tile in $tiles) {
                $x=[int][Math]::Round($tile.X*$w);$y=[int][Math]::Round($tile.Y*$h)
                $tw=[int][Math]::Round(($tile.X+$tile.W)*$w)-$x
                $th=[int][Math]::Round(($tile.Y+$tile.H)*$h)-$y
                if ($tw -lt 2 -or $th -lt 2) {continue}
                $button=New-Object Windows.Forms.Button
                $button.FlatStyle='Flat';$button.FlatAppearance.BorderSize=0
                $button.BackColor=[Drawing.ColorTranslator]::FromHtml($palette[$index % $palette.Count]);$button.ForeColor=if (($index % $palette.Count) -eq 7) {[Drawing.Color]::White} else {[Drawing.Color]::FromArgb(17,17,17)}
                $button.Bounds=New-Object Drawing.Rectangle($x,$y,($tw-1),($th-1))
                $button.Tag=$tile.Item
                if ($tw -ge 60 -and $th -ge 32) {$button.Text="$($tile.Item.Name)$NL$(Format-Size $tile.Item.Bytes)"}
                $tip.SetToolTip($button,"$($tile.Item.Name) | $(Format-Size $tile.Item.Bytes)")
                $button.Add_Click({param($sender,$e) Open-ScanFolder $sender.Tag})
                $mapCanvas.Controls.Add($button)
                $index++
            }
        }
        $needle=$search.Text.Trim()
        $mapList.BeginUpdate()
        try {
            foreach ($item in @($items | Where-Object {-not $needle -or $_.Name.IndexOf($needle,[StringComparison]::OrdinalIgnoreCase) -ge 0} | Select-Object -First 500)) {
                $li=New-Object Windows.Forms.ListViewItem([string]$item.Name)
                $li.Tag=$item
                [void]$li.SubItems.Add((Format-Size $item.Bytes))
                [void]$li.SubItems.Add([string]$item.Count)
                [void]$li.SubItems.Add($(if ($r.Bytes -gt 0) {'{0:N1}%' -f (100*$item.Bytes/$r.Bytes)} else {'0%'}))
                [void]$mapList.Items.Add($li)
            }
        } finally {$mapList.EndUpdate()}
    }
    $mapMode.Add_SelectedIndexChanged({Update-ScanMap})
    $search.Add_TextChanged({Update-ScanMap})
    $mapCanvas.Add_Resize({Update-ScanMap})
    $mapList.Add_DoubleClick({if ($mapList.SelectedItems.Count -eq 1) {Open-ScanFolder $mapList.SelectedItems[0].Tag}})
    $up.Add_Click({
        if ($state.Job) {return}
        try {
            $parent=[IO.Directory]::GetParent($path.Text)
            if ($parent) {$path.Text=$parent.FullName;$start.PerformClick()}
        } catch {$status.Text=$_.Exception.Message}
    })
    function Reset-Plan {
        $groupPick.Items.Clear();$keepPick.Items.Clear();$dupPreview.Enabled=$false
        $planText.Text='Только симуляция. Для карантина сначала найди дубликаты, выбери группу и файл, который нужно оставить.'
    }
    function Load-PlanGroups {
        Reset-Plan
        if (-not $state.Result -or -not $state.Mode) {return}
        foreach ($g in $state.Result.Duplicates) {
            [void]$groupPick.Items.Add("$($g.Paths.Count) файлов | $(Format-Size $g.Size) | $($g.Hash.Substring(0,12))")
        }
    }
    $groupPick.Add_SelectedIndexChanged({
        $keepPick.Items.Clear();$dupPreview.Enabled=$false
        if ($state.Result -and $groupPick.SelectedIndex -ge 0) {
            foreach ($p in $state.Result.Duplicates[$groupPick.SelectedIndex].Paths) {[void]$keepPick.Items.Add($p)}
        }
    })
    $keepPick.Add_SelectedIndexChanged({$dupPreview.Enabled=(-not $state.Job -and $keepPick.SelectedIndex -ge 0 -and $groupPick.SelectedIndex -ge 0)})
    $sortPreview.Add_Click({
        if ($state.Job) {return}
        try {$planText.Text=@(Get-FlowSortPreview $path.Text) -join $NL} catch {$planText.Text=$_.Exception.Message}
    })
    $dupPreview.Add_Click({
        if ($state.Job -or -not $state.Result -or $groupPick.SelectedIndex -lt 0 -or $keepPick.SelectedIndex -lt 0) {return}
        try {
            if ($state.Result.Root -ine $path.Text) {throw 'Папка изменилась. Повтори поиск.'}
            $g=$state.Result.Duplicates[$groupPick.SelectedIndex]
            $planText.Text=@(Get-FlowDuplicatePreview $state.Result.Root $g ([string]$keepPick.SelectedItem)) -join $NL
        } catch {$planText.Text=$_.Exception.Message}
    })
    function Set-ScanBusy([bool]$busy) {
        foreach ($c in @($start,$choose,$limit,$duplicates,$up,$sortPreview)) {$c.Enabled=-not $busy}
        $stop.Enabled=$busy
        $copy.Enabled=(-not $busy -and $null -ne $state.Result)
        $dupPreview.Enabled=(-not $busy -and $groupPick.SelectedIndex -ge 0 -and $keepPick.SelectedIndex -ge 0)
    }
    function Show-ScanResult($r) {
        $lines=New-Object 'System.Collections.Generic.List[string]'
        $reason=switch ($r.StopReason) {
            'Complete' {'Обход завершён'}
            'Cancelled' {'Отменено'}
            'TimeLimit' {'Достигнут лимит времени'}
            'EntryLimit' {'Достигнут лимит записей'}
            'ReadLimit' {'Достигнут лимит чтения содержимого'}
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
        if ($state.Mode) {
            [void]$lines.Add('');[void]$lines.Add('ДУБЛИКАТЫ / размер + выборочный SHA-256 + полный SHA-256')
            [void]$lines.Add("Групп: $($r.Duplicates.Count) | кандидатов: $($r.DuplicateCandidates) | прочитано: $(Format-Size $r.HashBytes)")
            [void]$lines.Add("Пропущено: $($r.HashSkipped) | файлов с несколькими ссылками: $($r.HardlinkSkipped) | ошибок: $($r.HashErrors)")
            if ($r.DuplicateIncomplete) {[void]$lines.Add('ВНИМАНИЕ: поиск дубликатов неполный.')}
            foreach ($g in $r.Duplicates) {
                [void]$lines.Add("Совпадение SHA-256: $($g.Paths.Count) файлов | $(Format-Size $g.Size) каждый | $($g.Hash)")
                [void]$lines.Add("  Логический объём лишних копий: $(Format-Size ($g.Size*($g.Paths.Count-1))) (не прогноз освобождения места)")
                foreach ($p in $g.Paths) {[void]$lines.Add("  $p")}
            }
            [void]$lines.Add('Совпадение относится к моменту чтения. Никаких изменений файлов.')
        }
        $report.Text=$lines -join [Environment]::NewLine
        Update-ScanMap
        Load-PlanGroups
        $status.Text="$reason. Ничего не изменено."
    }
    $choose.Add_Click({
        $dlg=New-Object Windows.Forms.FolderBrowserDialog
        $dlg.ShowNewFolderButton=$false
        $dlg.Description='Локальная папка или фиксированный диск'
        try {
            if ([IO.Directory]::Exists($path.Text)) {$dlg.SelectedPath=$path.Text}
            if ($dlg.ShowDialog($win) -eq 'OK') {$path.Text=$dlg.SelectedPath;$state.Result=$null;Clear-ScanMap;Reset-Plan;$copy.Enabled=$false;$report.Text='Выбрана новая папка. Запусти сканирование.'}
        } finally {$dlg.Dispose()}
    })
    function Start-StorageScan([bool]$dupes) {
        if ($state.Job) {return}
        try {
            $state.Result=$null
            Clear-ScanMap
            Reset-Plan
            $state.Error=$null
            $state.Mode=$dupes
            $state.Job=[Flow.DiskScan]::Start($path.Text,@(100000,500000,2000000)[$limit.SelectedIndex],180,$dupes)
            Set-ScanBusy $true
            $report.Text=if ($dupes) {'Поиск дубликатов: метаданные и содержимое кандидатов...'} else {'Сканирование метаданных...'}
            $status.Text='Сканирование...'
        } catch {$state.Error=$_.Exception.Message;$status.Text=$state.Error;Set-ScanBusy $false}
    }
    $start.Add_Click({Start-StorageScan $false})
    $duplicates.Add_Click({
        if ($Test -or [Windows.Forms.MessageBox]::Show($win,'Поиск прочитает содержимое файлов одинакового размера. Лимит 4 ГиБ чтения, 180 секунд. Продолжить?','FLOW.',[Windows.Forms.MessageBoxButtons]::YesNo) -eq 'Yes') {Start-StorageScan $true}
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
                $tiles=@([Flow.StorageMap]::Build($r.Folders))
                $area=($tiles | ForEach-Object {$_.W*$_.H} | Measure-Object -Sum).Sum
                if ($tiles.Count -ne 2 -or [Math]::Abs($area-1) -gt 0.00001 -or $mapList.Items.Count -ne 2) {throw 'Map layout or list failed.'}
                $search.Text='nested'
                if ($mapList.Items.Count -ne 1 -or -not $mapList.Items[0].Tag.Path) {throw 'Map search/navigation path failed.'}
                $search.Text=''
                [IO.File]::WriteAllBytes((Join-Path $fixture 'nested\copy.txt'),[byte[]]@(1,2,3))
                [IO.File]::WriteAllBytes((Join-Path $fixture 'different.txt'),[byte[]]@(1,2,4))
                $dup=[Flow.DiskScan]::Start($fixture,100,30,$true)
                try {
                    $v=$dup.Work.GetAwaiter().GetResult()
                    if ($v.Duplicates.Count -ne 1 -or $v.Duplicates[0].Paths.Count -ne 2 -or $v.Duplicates[0].Size -ne 3 -or $v.HashErrors -ne 0) {throw 'Recursive duplicate test failed.'}
                    $state.Mode=$true;$state.Result=$v;Show-ScanResult $v
                    if ($report.Text -notmatch 'ДУБЛИКАТЫ' -or $report.Text -notmatch 'copy\.txt') {throw 'Duplicate report failed.'}
                    $tabs.SelectedTab=$planTab
                    $sortPreview.PerformClick()
                    if ($planText.Text -notmatch '_FLOW_Sorted' -or [IO.Directory]::Exists((Join-Path $fixture '_FLOW_Sorted'))) {throw 'Sort preview failed or wrote files.'}
                    if ($groupPick.Items.Count -ne 1) {throw 'Plan group selection failed.'}
                    $groupPick.SelectedIndex=0
                    $keepPick.SelectedIndex=0
                    $dupPreview.PerformClick()
                    if ($planText.Text -notmatch 'ОСТАВИТЬ:' -or $planText.Text -notmatch '_FLOW_Quarantine' -or [IO.Directory]::Exists((Join-Path $fixture '_FLOW_Quarantine'))) {throw 'Duplicate preview failed or wrote files.'}
                    $target=Join-Path $fixture 'a.txt'
                    if ((Get-FlowPlanTargetStatus $fixture $target) -notmatch 'Конфликт') {throw 'Existing destination was not detected.'}
                } finally {$dup.Dispose()}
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
            Write-Output 'FLOW storage passed: recursive scan, map, duplicate hashes, preview, collision and unchanged files.'
        }
    } finally {
        $tick.Stop();$tick.Dispose();$tip.Dispose();$win.Dispose()
        if ($state.Job) {$state.Job.Cancel()}
        if ($Test -and $fixture -and -not $state.Job) {
            [IO.File]::Delete((Join-Path $fixture 'a.txt'))
            [IO.File]::Delete((Join-Path $fixture 'different.txt'))
            [IO.File]::Delete((Join-Path $fixture 'nested\copy.txt'))
            [IO.File]::Delete((Join-Path $fixture 'nested\b.bin'))
            [IO.File]::Delete((Join-Path $fixture 'nested\pagefile.sys'))
            [IO.Directory]::Delete((Join-Path $fixture 'nested'))
            [IO.Directory]::Delete($fixture)
        }
    }
}
