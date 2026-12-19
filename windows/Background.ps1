# FLOW. Opt-in in-session sampler, tray, local history and real read-only rules.
$script:FlowBackground=@{
    Enabled=$false;Persist=$false;Closing=$false;Timer=$null;Tray=$null;Menu=$null;Next=[datetimeoffset]::MinValue
    SampleSpace=$null;SamplePipe=$null;SamplePending=$null;LiveWorker=$null;LiveIdleWorker=$null;Queue=@();Position=0;Errors=0;Cancel=$false
    Rule=$null;Alerts=(New-FlowAlertState);Rows=(New-Object 'System.Collections.Generic.List[object]')
    Buffer=(New-Object 'System.Collections.Generic.List[object]');Journal=(New-Object 'System.Collections.Generic.List[string]')
    Report=$null;LastReport='Отчётов пока нет.';Refresh=$null;LastFacts=@{}
    Store=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'FLOW.History';Root=$PSScriptRoot
}
function Add-FlowRuntimeLog([string]$Message) {
    $s=$script:FlowBackground
    $s.Journal.Add(('{0:HH:mm:ss} · {1}' -f (Get-Date),$Message))
    if($s.Journal.Count -gt 150){$s.Journal.RemoveAt(0)}
}
function Save-FlowHistoryBuffer {
    $s=$script:FlowBackground
    if(-not $s.Buffer.Count){return}
    try {
        $dir=Assert-FlowLocalStore $s.Store
        if([IO.Directory]::Exists($dir) -and @(Get-ChildItem -LiteralPath $dir -File -Filter 'history-*.json' | Select-Object -First 500).Count -ge 500){throw 'Лимит 500 журналов. Архивируй историю вручную; записи не удаляются.'}
        $name='history-'+[datetime]::UtcNow.ToString('yyyyMMddTHHmmssfffffff')+'-'+[guid]::NewGuid().ToString('N')+'.json'
        [void](Write-FlowRecordText -Directory $dir -Name $name -Text (ConvertTo-Json -InputObject ([pscustomobject]@{Schema=1;Samples=$s.Buffer.ToArray()}) -Depth 4 -Compress) -MaxBytes 65536)
        $s.Buffer.Clear()
    } catch {
        $s.Persist=$false;$s.Buffer.Clear();Add-FlowRuntimeLog ('История на диске отключена: '+$_.Exception.Message)
    }
}
function Read-FlowHistoryRows {
    $s=$script:FlowBackground
    $seen=@{}
    try {
        $dir=Assert-FlowLocalStore $s.Store
        if([IO.Directory]::Exists($dir)){
            foreach($f in @(Get-ChildItem -LiteralPath $dir -File -Filter 'history-*.json' | Sort-Object Name -Descending | Select-Object -First 500)){
                try {
                    $obj=(Read-FlowRecordText -Directory $dir -Name $f.Name -MaxBytes 65536) | ConvertFrom-Json -ErrorAction Stop
                    if($obj.Schema -ne 1 -or $obj.Samples.Count -gt 20){continue}
                    foreach($row in @($obj.Samples)){if(Test-FlowHistorySample $row){$seen[$row.Utc]=$row}}
                }catch{}
            }
        }
    } catch {Add-FlowRuntimeLog ('Хранилище истории недоступно: '+$_.Exception.Message)}
    foreach($row in $s.Rows){$seen[$row.Utc]=$row}
    @($seen.Values | Sort-Object {[datetimeoffset]$_.Utc})
}
function Close-FlowBackgroundSampler {
    $s=$script:FlowBackground
    if($s.SamplePending){return}
    if($s.SampleSpace){$space=$s.SampleSpace;$s.SampleSpace=$null;$space.Dispose()}
}
function Start-FlowBackgroundSample {
    $s=$script:FlowBackground
    $p=$null
    try {
        # A session owns one runspace. Creating a new default runspace for
        # every sample causes unnecessary native handle and memory churn.
        if(-not $s.SampleSpace){
            $s.SampleSpace=[runspacefactory]::CreateRunspace()
            $s.SampleSpace.ThreadOptions='ReuseThread'
            $s.SampleSpace.Open()
        }
        $p=[PowerShell]::Create();$p.Runspace=$s.SampleSpace
        [void]$p.AddScript(({
            param($root)
            $ErrorActionPreference='Stop'
            . (Join-Path $root 'Snapshots.ps1')
            . (Join-Path $root 'ConditionFacts.ps1')
            Get-FlowConditionFacts
        }).ToString()).AddArgument($s.Root)
        $s.SamplePipe=$p;$s.SamplePending=$p.BeginInvoke()
    }catch{$s.SamplePipe=$null;$s.SamplePending=$null;try{if($p){$p.Dispose()}}finally{Close-FlowBackgroundSampler};throw}
}
function Show-FlowMainWindow {
    if($form.IsDisposed){return}
    $form.WindowState='Normal';$form.ShowInTaskbar=$true;$form.Show();$form.Activate()
}
function Close-FlowIdleWorker {
    $s=$script:FlowBackground
    if($s.LiveIdleWorker){$worker=$s.LiveIdleWorker;$s.LiveIdleWorker=$null;Close-FlowDiagnosticWorker $worker}
}
function Stop-FlowBackground {
    $s=$script:FlowBackground
    $s.Enabled=$false;$s.Rule=$null;$s.Cancel=$true
    Close-FlowBackgroundSampler
    Close-FlowIdleWorker
    if($s.Buffer.Count){Save-FlowHistoryBuffer}
    $s.Persist=$false
    if($s.Tray){$s.Tray.Visible=$false}
    if(-not $s.Closing -and -not $form.Visible){Show-FlowMainWindow}
    Add-FlowRuntimeLog 'Фон выключен; выполняемый шаг заканчивается без запуска следующего.'
}
function Start-FlowBackground([bool]$Persist) {
    $s=$script:FlowBackground
    if($s.Closing){throw 'FLOW закрывается.'}
    if($s.Enabled){return}
    if($s.LiveWorker -or $s.SamplePending){throw 'Дождись завершения предыдущего шага.'}
    $s.Enabled=$true;$s.Persist=$Persist;$s.Cancel=$false;$s.Alerts=New-FlowAlertState
    $s.Next=[datetimeoffset]::UtcNow
    $s.Tray.Visible=$true;$s.Timer.Start()
    Add-FlowRuntimeLog ('Фон запущен · история на диск: '+$Persist)
}
function Complete-FlowLiveRun {
    $s=$script:FlowBackground
    $worker=$s.LiveWorker
    $s.LiveWorker=$null
    # Keep one read-only collector per active background session, not a
    # new runspace for each rule firing. Never retain a stopped/broken worker.
    if($s.Enabled -and -not $s.Closing -and $worker.Space.RunspaceStateInfo.State -eq 'Opened'){
        $s.LiveIdleWorker=$worker
    }else{Close-FlowDiagnosticWorker $worker}
    $s.LastReport=$s.Report.ToString();$s.Report=$null
    Add-FlowRuntimeLog ('Автосценарий '+$(if($s.Cancel){'остановлен'}else{'завершён'})+'; шагов '+$s.Position+'; ошибок '+$s.Errors)
    $s.Cancel=$false
}
function Add-FlowLiveReport([string]$Line) {
    $s=$script:FlowBackground
    $room=200000-$s.Report.Length
    if($room -le 0){return}
    if($Line.Length -gt ($room-2)){$Line=$Line.Substring(0,[Math]::Max(0,$room-2))}
    [void]$s.Report.AppendLine($Line)
}
function Start-FlowLiveRun([string[]]$Steps) {
    $s=$script:FlowBackground
    if($s.LiveWorker -or $script:busy -or -not $s.Enabled -or $s.Closing){return}
    # Recheck the exact selected branch at the last boundary; no grants are passed.
    $plan=New-FlowExecutionPlan -Catalog $tasks -Steps $Steps
    if($s.LiveIdleWorker){$s.LiveWorker=$s.LiveIdleWorker;$s.LiveIdleWorker=$null}
    else{$s.LiveWorker=New-FlowDiagnosticWorker}
    $s.Queue=@($plan.Queue);$s.Position=0;$s.Errors=0;$s.Cancel=$false
    $s.Report=New-Object Text.StringBuilder
    Add-FlowLiveReport ('FLOW / автоматизация / '+[datetimeoffset]::UtcNow.ToString('o'))
    Add-FlowRuntimeLog ('Автосценарий запущен: '+($Steps -join ', '))
}
function Invoke-FlowBackgroundTick {
    $s=$script:FlowBackground
    $now=[datetimeoffset]::UtcNow
    if($s.LiveWorker){
        $w=$s.LiveWorker
        if($w.Pending -and $w.Pending.IsCompleted){
            try {foreach($line in @(Receive-FlowDiagnosticWorker $w)){Add-FlowLiveReport ([string]$line)}}catch{$s.Errors++;Add-FlowLiveReport ('Ошибка: '+$_.Exception.Message)}
        }
        if(-not $w.Pending){
            if($s.Cancel -or $s.Closing -or -not $s.Enabled -or $s.Position -ge $s.Queue.Count){Complete-FlowLiveRun}
            else {
                $task=$tasks[$s.Queue[$s.Position]];$s.Position++
                Add-FlowLiveReport ('### '+$task.Title)
                try{Start-FlowDiagnosticWorker $w $s.Root $task.Id ''}catch{$s.Errors++;Add-FlowLiveReport $_.Exception.Message}
            }
        }
    }
    if($s.SamplePending -and $s.SamplePending.IsCompleted){
        $p=$s.SamplePipe
        try {
            $result=@($p.EndInvoke($s.SamplePending))
            if($p.HadErrors -or $result.Count -ne 1){throw 'Измерение недоступно.'}
            if($s.Enabled -and -not $s.Closing){
                $facts=$result[0].Facts
                if($facts -isnot [hashtable]){throw 'Некорректный снимок.'}
                $s.LastFacts=$facts
                $row=ConvertTo-FlowHistorySample $now $facts
                $s.Rows.Add($row);if($s.Rows.Count -gt 2880){$s.Rows.RemoveAt(0)}
                if($s.Persist){$s.Buffer.Add($row);if($s.Buffer.Count -ge 20){Save-FlowHistoryBuffer}}
                foreach($alert in @(Get-FlowMetricAlerts $s.Alerts $facts $now)){
                    Add-FlowRuntimeLog ('Порог: '+$alert.Text)
                    if($s.Tray.Visible){$s.Tray.ShowBalloonTip(5000,'FLOW · порог',$alert.Text,[Windows.Forms.ToolTipIcon]::Warning)}
                }
                if($s.Rule){
                    $busyNow=$script:busy -or [bool]$s.LiveWorker -or [Windows.Forms.Application]::OpenForms.Count -gt 1
                    $verdict=Invoke-FlowLiveTick $tasks $s.Rule $now $facts -Busy:$busyNow
                    if($verdict.Status -notin @('Waiting','Baseline')){Add-FlowRuntimeLog ('Правило: '+$verdict.Status+' · '+$verdict.Reason)}
                    if($verdict.Status -eq 'Fired'){Start-FlowLiveRun $verdict.Steps}
                }
            }
        } catch {Add-FlowRuntimeLog ('Ошибка измерения: '+$_.Exception.Message)}
        finally {$s.SamplePipe=$null;$s.SamplePending=$null;try{$p.Dispose()}finally{if(-not $s.Enabled -or $s.Closing){Close-FlowBackgroundSampler};$s.Next=$now.AddSeconds(30)}}
    }
    if($s.Enabled -and -not $s.Closing -and -not $s.SamplePending -and -not $s.LiveWorker -and -not $script:busy -and $now -ge $s.Next){
        try{Start-FlowBackgroundSample}catch{Add-FlowRuntimeLog $_.Exception.Message;$s.Next=$now.AddSeconds(30)}
    }
    if($s.Refresh){& $s.Refresh}
    if(-not $s.Enabled -and -not $s.LiveWorker -and -not $s.SamplePending){
        $s.Timer.Stop()
        if($s.Closing -and -not $form.IsDisposed){$form.Close()}
    }
}
function Initialize-FlowBackground {
    $s=$script:FlowBackground
    $s.Timer=New-Object Windows.Forms.Timer;$s.Timer.Interval=500
    $s.Timer.Add_Tick({try{Invoke-FlowBackgroundTick}catch{Add-FlowRuntimeLog ('Ошибка фона: '+$_.Exception.Message)}})
    $s.Tray=New-Object Windows.Forms.NotifyIcon;$s.Tray.Icon=if($script:FlowIcon){$script:FlowIcon}else{[Drawing.SystemIcons]::Application};$s.Tray.Text='FLOW · локальный мониторинг';$s.Tray.Visible=$false
    $s.Menu=New-Object Windows.Forms.ContextMenuStrip
    $openItem=$s.Menu.Items.Add('Открыть FLOW');$openItem.Add_Click({Show-FlowMainWindow})
    $stopItem=$s.Menu.Items.Add('Остановить фон');$stopItem.Add_Click({Stop-FlowBackground})
    $exitItem=$s.Menu.Items.Add('Выход');$exitItem.Add_Click({$form.Close()})
    [Flow.ThemeControls]::StyleMenu($s.Menu)
    $s.Tray.ContextMenuStrip=$s.Menu;$s.Tray.Add_DoubleClick({Show-FlowMainWindow})
    $form.Add_Resize({if($script:FlowBackground.Enabled -and $form.WindowState -eq 'Minimized'){$form.ShowInTaskbar=$false;$form.Hide()}})
    $form.Add_FormClosing({
        param($sender,$e)
        $s=$script:FlowBackground
        if(-not $s.Closing){$s.Closing=$true;Stop-FlowBackground}
        if($s.LiveWorker -or $s.SamplePending){$e.Cancel=$true;$s.Timer.Start()}
    })
    $form.Add_FormClosed({
        $s=$script:FlowBackground
        Close-FlowBackgroundSampler
        Close-FlowIdleWorker
        $s.Timer.Stop();$s.Timer.Dispose();$s.Tray.Visible=$false;$s.Tray.Dispose();$s.Menu.Dispose()
    })
}
function Show-FlowBackground {
    param([Windows.Forms.Form]$Owner)
    $s=$script:FlowBackground
    $w=New-Object Windows.Forms.Form;$w.Text='FLOW. / Фон, история, правила';$w.Size=New-Object Drawing.Size(1160,780);$w.MinimumSize=New-Object Drawing.Size(950,680);$w.StartPosition='CenterParent';$w.BackColor=$bg;$w.ForeColor=$fg;$w.Font=Get-FlowFont
    $layout=New-Object Windows.Forms.TableLayoutPanel;$layout.Dock='Fill';$layout.Padding=New-Object Windows.Forms.Padding(12);$layout.RowCount=3;$layout.ColumnCount=1
    [void]$layout.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',54)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',42)))
    $w.Controls.Add($layout)
    $bar=New-Object Windows.Forms.FlowLayoutPanel;$bar.Dock='Fill';$bar.WrapContents=$false
    $start=New-Button 'Включить фон' 150;$start.BackColor=$accent;$stop=New-Button 'Выключить' 125
    $persist=New-Object Windows.Forms.CheckBox;$persist.Text='Сохранять историю на диск';$persist.AutoSize=$true;$persist.Margin=New-Object Windows.Forms.Padding(10)
    $bar.Controls.AddRange(@($start,$stop,$persist));$layout.Controls.Add($bar,0,0)
    $tabs=New-Object Flow.FlowTabs;$tabs.Dock='Fill';$layout.Controls.Add($tabs,0,1)
    $historyTab=New-Object Windows.Forms.TabPage;$historyTab.Text='История';$historyTab.BackColor=$bg
    $ruleTab=New-Object Windows.Forms.TabPage;$ruleTab.Text='Правило';$ruleTab.BackColor=$bg
    $tabs.TabPages.AddRange(@($historyTab,$ruleTab))
    $h=New-Object Windows.Forms.TableLayoutPanel;$h.Dock='Fill';$h.RowCount=3;$h.ColumnCount=1
    [void]$h.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    [void]$h.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',44)));[void]$h.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',65)));[void]$h.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',35)))
    $historyTab.Controls.Add($h)
    $hbar=New-Object Windows.Forms.FlowLayoutPanel;$hbar.Dock='Fill'
    $period=New-Object Flow.FlowComboBox;$period.DropDownStyle='DropDownList';$period.Width=180;[void]$period.Items.AddRange(@('1 час','24 часа','7 дней'));$period.SelectedIndex=1
    $reload=New-Button 'Обновить' 120
    $hbar.Controls.AddRange(@($period,$reload));$h.Controls.Add($hbar,0,0)
    Add-Type -AssemblyName System.Windows.Forms.DataVisualization
    $chart=New-Object Windows.Forms.DataVisualization.Charting.Chart;$chart.Dock='Fill';$chart.BackColor=$panel
    $area=New-Object Windows.Forms.DataVisualization.Charting.ChartArea('history');$area.BackColor=$bg;$area.AxisY.Minimum=0;$area.AxisY.Maximum=100;$area.AxisY.Interval=25
    $area.AxisX.LabelStyle.Format='dd.MM HH:mm';$area.AxisX.LabelStyle.ForeColor=$muted;$area.AxisY.LabelStyle.ForeColor=$muted;$area.AxisX.MajorGrid.LineColor=$border;$area.AxisY.MajorGrid.LineColor=$border
    [void]$chart.ChartAreas.Add($area);$legend=New-Object Windows.Forms.DataVisualization.Charting.Legend;$legend.BackColor=$panel;$legend.ForeColor=$fg;[void]$chart.Legends.Add($legend)
    foreach($entry in @(@('CPU',$signature),@('RAM',$success),@('C: свободно',$warning))){
        $series=New-Object Windows.Forms.DataVisualization.Charting.Series([string]$entry[0]);$series.ChartType='Line';$series.XValueType='DateTime';$series.Color=$entry[1];$series.BorderWidth=2;[void]$chart.Series.Add($series)
    }
    $h.Controls.Add($chart,0,1)
    $summary=New-Object Windows.Forms.TextBox;$summary.Dock='Fill';$summary.Multiline=$true;$summary.ReadOnly=$true;$summary.ScrollBars='Vertical';$summary.BackColor=$panel;$summary.ForeColor=$fg;$summary.Font=New-Object Drawing.Font('Consolas',10);$h.Controls.Add($summary,0,2)
    function Render-FlowHistory {
        $rows=@(Read-FlowHistoryRows);$now=[datetimeoffset]::UtcNow;$hours=@(1,24,168)[$period.SelectedIndex];$from=$now.AddHours(-$hours);$prior=$from.AddHours(-$hours)
        $current=@(Get-FlowHistorySummary $rows $from $now);$previous=@(Get-FlowHistorySummary $rows $prior $from)
        $summary.Text=(@('Сравнение: выбранный период и предыдущий такой же; только реальные отсчёты, пропуски не заменяются нулём.')+@(for($i=0;$i -lt 3;$i++) {
            $a=$current[$i];$b=$previous[$i]
            $avg=if($a.Count){'{0:N1}% (мин {1:N1}, макс {2:N1}; n={3})' -f $a.Average,$a.Min,$a.Max,$a.Count}else{'н/д'}
            $old=if($b.Count){'{0:N1}% (n={1})' -f $b.Average,$b.Count}else{'н/д'}
            "$($a.Metric): $avg | прежде $old"
        })) -join $NL
        foreach($series in $chart.Series){$series.Points.Clear()}
        $display=@($rows | Where-Object {[datetimeoffset]$_.Utc -ge $from -and [datetimeoffset]$_.Utc -lt $now})
        $stride=[Math]::Max(1,[int][Math]::Ceiling($display.Count/2000.0))
        $previousTime=$null
        for($i=0;$i -lt $display.Count;$i+=$stride){
            $r=$display[$i];$stamp=[datetimeoffset]$r.Utc;$time=$stamp.LocalDateTime.ToOADate()
            if($previousTime -and ($stamp-$previousTime).TotalSeconds -gt (120*$stride)){foreach($series in $chart.Series){$j=$series.Points.AddXY($previousTime.AddSeconds(60).LocalDateTime.ToOADate(),0.0);$series.Points[$j].IsEmpty=$true}}
            $previousTime=$stamp
            for($k=0;$k -lt 3;$k++){
                $key=@('Cpu','Ram','FreeC')[$k];$v=$r.$key;$series=$chart.Series[$k];$j=$series.Points.AddXY($time,$(if($null -eq $v){0.0}else{[double]$v}))
                if($null -eq $v){$series.Points[$j].IsEmpty=$true}
            }
        }
    }
    $period.Add_SelectedIndexChanged({Render-FlowHistory});$reload.Add_Click({Render-FlowHistory})
    $r=New-Object Windows.Forms.TableLayoutPanel;$r.Dock='Fill';$r.RowCount=4;$r.ColumnCount=1
    [void]$r.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    [void]$r.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',44)));[void]$r.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',55)));[void]$r.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',44)));[void]$r.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',45)))
    $ruleTab.Controls.Add($r)
    $help=New-Label 'Реальный запуск только LocalRead-действий. Нет автозапуска Windows, сетевых запросов, файловых операций или пропущенных повторов.';$help.AutoSize=$false;$help.Dock='Fill';$r.Controls.Add($help,0,0)
    $editor=New-Object Windows.Forms.TextBox;$editor.Dock='Fill';$editor.Multiline=$true;$editor.ScrollBars='Both';$editor.MaxLength=20000;$editor.BackColor=$panel;$editor.ForeColor=$fg;$editor.Font=New-Object Drawing.Font('Consolas',10)
    $anchor=[datetime]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'")
    $editor.Text=ConvertTo-Json -InputObject @{Schema=1;Trigger=@{Kind='Interval';StartUtc=$anchor;Minutes=15};Scenario=@{Schema=1;Steps=@('system.overview','system.disks')}} -Depth 8
    $r.Controls.Add($editor,0,1)
    $buttons=New-Object Windows.Forms.FlowLayoutPanel;$buttons.Dock='Fill'
    $arm=New-Button 'Включить правило' 175;$disarm=New-Button 'Остановить правило' 185;$report=New-Button 'Последний отчёт' 150
    $buttons.Controls.AddRange(@($arm,$disarm,$report));$r.Controls.Add($buttons,0,2)
    $log=New-Object Windows.Forms.TextBox;$log.Dock='Fill';$log.Multiline=$true;$log.ReadOnly=$true;$log.ScrollBars='Vertical';$log.BackColor=$panel;$log.ForeColor=$fg;$r.Controls.Add($log,0,3)
    $foot=New-Label '';$foot.AutoSize=$false;$foot.Dock='Fill';$layout.Controls.Add($foot,0,2)
    $start.Add_Click({
        try{
            if([Windows.Forms.MessageBox]::Show($w,'Включить локальный мониторинг каждые ~30 секунд, уведомления и сворачивание в трей? При выборе сохранения данные нагрузки будут храниться только локально.','FLOW. / фон','YesNo','Question',[Windows.Forms.MessageBoxDefaultButton]::Button2) -eq 'Yes'){Start-FlowBackground $persist.Checked}
        }catch{$foot.Text=$_.Exception.Message}
    })
    $stop.Add_Click({Stop-FlowBackground})
    $arm.Add_Click({
        try{
            if(-not $s.Enabled){throw 'Сначала включи фон.'}
            if($s.Rule -or $s.LiveWorker){throw 'Останови предыдущее правило.'}
            $candidate=New-FlowLiveRule $tasks $editor.Text ([datetimeoffset]::UtcNow)
            if([Windows.Forms.MessageBox]::Show($w,'Разрешить реальное выполнение проверенного локального правила до выхода из FLOW? Первый уже наступивший интервал не воспроизводится.','FLOW. / автоматизация','YesNo','Question',[Windows.Forms.MessageBoxDefaultButton]::Button2) -eq 'Yes'){$s.Rule=$candidate;Add-FlowRuntimeLog 'Правило включено.'}
        }catch{$foot.Text=$_.Exception.Message;Add-FlowRuntimeLog $_.Exception.Message}
    })
    $disarm.Add_Click({$s.Rule=$null;$s.Cancel=$true;Add-FlowRuntimeLog 'Правило отключено.'})
    $report.Add_Click({
        $viewer=New-Object Windows.Forms.Form;$viewer.Text='FLOW. / последний автоотчёт';$viewer.Size=New-Object Drawing.Size(850,600);$viewer.Font=Get-FlowFont;$viewer.BackColor=$bg;$viewer.ForeColor=$fg
        $box=New-Object Windows.Forms.TextBox;$box.Dock='Fill';$box.Multiline=$true;$box.ReadOnly=$true;$box.ScrollBars='Both';$box.BackColor=$panel;$box.ForeColor=$fg;$box.Text=$s.LastReport;$viewer.Controls.Add($box)
        try{Set-FlowFormTheme $viewer;[void]$viewer.ShowDialog($w)}finally{$viewer.Dispose()}
    })
    $refreshUi=New-Object Windows.Forms.Timer;$refreshUi.Interval=1000
    $refreshUi.Add_Tick({
        $start.Enabled=-not $s.Enabled -and -not $s.SamplePending -and -not $s.LiveWorker;$stop.Enabled=$s.Enabled
        $persist.Enabled=$start.Enabled;$arm.Enabled=$s.Enabled -and -not $s.Rule -and -not $s.LiveWorker;$disarm.Enabled=[bool]$s.Rule -or [bool]$s.LiveWorker;$editor.ReadOnly=[bool]$s.Rule
        $log.Text=$s.Journal -join $NL
        $foot.Text=('Фон: '+$(if($s.Enabled){'включён'}else{'выключен'})+' · отсчётов в сеансе: '+$s.Rows.Count+' · правило: '+[bool]$s.Rule+' · свернуть главное окно для трея.')
    })
    Set-FlowFormTheme $w
    try{Render-FlowHistory;$refreshUi.Start();[void]$w.ShowDialog($Owner)}finally{$refreshUi.Stop();$refreshUi.Dispose();$w.Dispose()}
}
