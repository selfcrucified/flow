# FLOW. Manual virtual-clock simulator, no collectors, execution or background timers.
function Show-FlowAutomation {
    param([Windows.Forms.Form]$Owner,[string]$ScenarioJson='', [switch]$Test)
    $draft=if ($ScenarioJson) {
        [void](Test-FlowLibraryDocument $tasks $ScenarioJson)
        ConvertFrom-Json -InputObject $ScenarioJson -ErrorAction Stop
    } else {[pscustomobject]@{Schema=1;Steps=@('system.overview','system.disks')}}
    $win=New-Object Windows.Forms.Form
    $win.Text="FLOW. / Автоматизация · симуляция $script:FlowVersion"
    $win.StartPosition='CenterScreen';$win.Size=New-Object Drawing.Size(1160,780);$win.MinimumSize=New-Object Drawing.Size(850,620)
    $win.BackColor=$bg;$win.ForeColor=$fg;$win.Font=New-Object Drawing.Font('Segoe UI',10)
    $layout=New-Object Windows.Forms.TableLayoutPanel
    $layout.Dock='Fill';$layout.Padding=New-Object Windows.Forms.Padding(12);$layout.ColumnCount=2;$layout.RowCount=7
    foreach ($w in @(48,52)) {[void]$layout.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',$w)))}
    foreach ($h in @(48,40,25)) {[void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$h)))}
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',65)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',40)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',35)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',48)))
    $win.Controls.Add($layout)
    $help=New-Label 'СИМУЛЯЦИЯ. Время UTC и показатели задаются вручную; действия не выполняются, задачи Windows не регистрируются. До 288 отсчётов.'
    $help.AutoSize=$false;$help.Dock='Fill'
    $layout.Controls.Add($help,0,0);$layout.SetColumnSpan($help,2)
    $templates=New-Object Windows.Forms.FlowLayoutPanel;$templates.Dock='Fill';$templates.WrapContents=$false
    $interval=New-Button 'Интервал' 100
    $daily=New-Button 'Ежедневно' 110
    $condition=New-Button 'Состояние' 115
    $templates.Controls.AddRange(@($interval,$daily,$condition))
    $layout.Controls.Add($templates,0,1)
    $timeBar=New-Object Windows.Forms.FlowLayoutPanel;$timeBar.Dock='Fill';$timeBar.WrapContents=$false
    $utc=New-Object Windows.Forms.TextBox;$utc.Width=185;$utc.MaxLength=20
    $advance=New-Object Windows.Forms.NumericUpDown;$advance.Minimum=1;$advance.Maximum=1440;$advance.Value=1;$advance.Width=68
    $timeBar.Controls.AddRange(@((New-Label 'UTC'),$utc,(New-Label '+ минут'),$advance))
    $layout.Controls.Add($timeBar,1,1)
    $layout.Controls.Add((New-Label 'ПРАВИЛО JSON'),0,2)
    $layout.Controls.Add((New-Label 'ЖУРНАЛ ВИРТУАЛЬНЫХ СОБЫТИЙ'),1,2)
    $rule=New-Object Windows.Forms.TextBox
    $facts=New-Object Windows.Forms.TextBox
    $log=New-Object Windows.Forms.TextBox
    foreach ($box in @($rule,$facts,$log)) {
        $box.Dock='Fill';$box.Multiline=$true;$box.ScrollBars='Both';$box.WordWrap=$false
        $box.BackColor=$panel;$box.ForeColor=$fg;$box.Font=New-Object Drawing.Font('Consolas',10)
    }
    $rule.MaxLength=20000;$facts.MaxLength=4096;$log.ReadOnly=$true
    $layout.Controls.Add($rule,0,3)
    $layout.Controls.Add($log,1,3);$layout.SetRowSpan($log,3)
    $layout.Controls.Add((New-Label 'ПОКАЗАТЕЛИ ДЛЯ СЛЕДУЮЩЕГО ОТСЧЁТА (JSON)'),0,4)
    $layout.Controls.Add($facts,0,5)
    $bar=New-Object Windows.Forms.FlowLayoutPanel;$bar.Dock='Fill';$bar.WrapContents=$false
    $tick=New-Button 'Сделать отсчёт' 150;$tick.BackColor=$accent
    $reset=New-Button 'Сброс' 85
    $copyRule=New-Button 'Копировать правило' 175
    $copyLog=New-Button 'Копировать журнал' 175
    $paste=New-Button 'Вставить правило' 155
    $bar.Controls.AddRange(@($tick,$reset,$copyRule,$copyLog,$paste))
    $layout.Controls.Add($bar,0,6);$layout.SetColumnSpan($bar,2)
    $state=@{Samples=(New-Object 'System.Collections.Generic.List[object]');Rows=@();Error=$null;Passed=$false}
    $initial='2026-01-01T10:00:00Z'
    function Clear-AutomationSimulation {
        $state.Samples.Clear();$state.Rows=@()
        $log.Text='Журнал пуст. Сделай первый отсчёт.'
    }
    function Set-AutomationTemplate([string]$kind) {
        $scenario=$draft
        if ($kind -eq 'Interval') {$trigger=[ordered]@{Kind='Interval';StartUtc=$initial;Minutes=5}}
        elseif ($kind -eq 'Daily') {$trigger=[ordered]@{Kind='Daily';StartUtc=$initial}}
        else {
            $trigger=[ordered]@{Kind='Condition';CooldownMinutes=10}
            $scenario=[ordered]@{Schema=2;Variables=[pscustomobject]@{};Steps=@([ordered]@{Variable='cpu.percent';Operator='gt';Value=80;Then=@('security.processes');Else=@()})}
            # Reuse the supplied condition only if it meets the edge-trigger contract.
            if ($draft.Schema -eq 2) {
                $candidate=[ordered]@{Schema=1;Trigger=$trigger;Scenario=$draft}|ConvertTo-Json -Depth 10
                try {[void](Read-FlowAutomationRule -Catalog $tasks -Json $candidate);$scenario=$draft}catch{}
            }
        }
        $rule.Text=([ordered]@{Schema=1;Trigger=$trigger;Scenario=$scenario}|ConvertTo-Json -Depth 10)
        $utc.Text=$initial
        $facts.Text='{"cpu.percent": 20, "disk.c.free.percent": 25, "ram.used.percent": 40, "vpn.state": "Running", "zapret.state": "Stopped"}'
        Clear-AutomationSimulation
    }
    function Format-AutomationJournal {
        $lines=@("СИМУЛЯЦИЯ | отсчётов: $($state.Rows.Count) | срабатываний: $(@($state.Rows | Where-Object Status -eq 'Fired').Count)",'Ни одно действие не выполнялось.','')
        foreach ($row in $state.Rows) {
            $lines+=("$($row.Utc) | $($row.Status) | $($row.Reason)")
            foreach ($id in $row.Steps) {
                $a=$tasks|Where-Object Id -ceq $id|Select-Object -First 1
                $lines+=("    $id | $($a.Title)")
            }
        }
        return ($lines -join $NL)
    }
    $rule.Add_TextChanged({Clear-AutomationSimulation})
    $interval.Add_Click({Set-AutomationTemplate 'Interval'})
    $daily.Add_Click({Set-AutomationTemplate 'Daily'})
    $condition.Add_Click({Set-AutomationTemplate 'Condition'})
    $reset.Add_Click({Clear-AutomationSimulation;$utc.Text=$initial})
    $tick.Add_Click({
        try {
            $sample=[pscustomobject]@{Utc=$utc.Text;FactsJson=$facts.Text}
            $candidate=@($state.Samples.ToArray())+@($sample)
            $rows=@(Invoke-FlowAutomationSimulation -Catalog $tasks -RuleJson $rule.Text -Samples $candidate)
            $now=[datetimeoffset]::ParseExact($sample.Utc,"yyyy-MM-dd'T'HH:mm:ss'Z'",[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::AssumeUniversal)
            $next=$now.AddMinutes([double]$advance.Value).ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss'Z'",[Globalization.CultureInfo]::InvariantCulture)
            $state.Samples.Add($sample);$state.Rows=$rows
            $log.Text=Format-AutomationJournal
            $utc.Text=$next
        } catch {$log.Text=(Format-AutomationJournal)+$NL+$NL+'ОТСЧЁТ ОТКЛОНЁН: '+$_.Exception.Message}
    })
    $copyRule.Add_Click({try {[void](Read-FlowAutomationRule -Catalog $tasks -Json $rule.Text);[Windows.Forms.Clipboard]::SetText($rule.Text)}catch{$log.Text=(Format-AutomationJournal)+$NL+$_.Exception.Message}})
    $copyLog.Add_Click({try {[Windows.Forms.Clipboard]::SetText((Format-AutomationJournal))}catch{$log.Text=(Format-AutomationJournal)+$NL+$_.Exception.Message}})
    $paste.Add_Click({try {$json=[Windows.Forms.Clipboard]::GetText();[void](Read-FlowAutomationRule -Catalog $tasks -Json $json);$rule.Text=$json;Clear-AutomationSimulation}catch{$log.Text=(Format-AutomationJournal)+$NL+$_.Exception.Message}})
    Set-AutomationTemplate 'Interval'
    if ($Test) {
        $win.Add_Shown({
            try {
                $tick.PerformClick();$tick.PerformClick()
                if (($state.Rows.Status -join ',') -ne 'Fired,Waiting' -or $state.Samples.Count -ne 2) {throw 'Interval UI failed.'}
                $utc.Text=$initial;$tick.PerformClick()
                if ($state.Samples.Count -ne 2 -or $log.Text -notmatch 'ОТСЧЁТ ОТКЛОНЁН') {throw 'Duplicate time changed journal.'}
                $condition.PerformClick()
                if ($state.Samples.Count -ne 0) {throw 'Template did not clear samples.'}
                $facts.Text='{"cpu.percent":20}';$tick.PerformClick()
                $facts.Text='{"cpu.percent":90}';$tick.PerformClick();$tick.PerformClick()
                if (($state.Rows.Status -join ',') -ne 'Waiting,Fired,Waiting' -or $log.Text -notmatch 'security.processes') {throw 'Condition UI failed.'}
                $rule.AppendText(' ')
                if ($state.Samples.Count -ne 0 -or $state.Rows.Count -ne 0) {throw 'Stale journal retained after rule edit.'}
                $daily.PerformClick();$tick.PerformClick();$advance.Value=1440;$tick.PerformClick();$tick.PerformClick()
                if (($state.Rows.Status -join ',') -ne 'Fired,Waiting,Fired') {throw 'Daily UI failed.'}
                $reset.PerformClick()
                if ($state.Samples.Count -ne 0 -or $utc.Text -ne $initial) {throw 'Reset failed.'}
                $state.Passed=$true
            } catch {$state.Error=$_.Exception.Message}
            $win.Close()
        })
    }
    try {
        Set-FlowFormTheme $win
        if ($Owner) {[void]$win.ShowDialog($Owner)} else {[void]$win.ShowDialog()}
        if ($Test) {if ($state.Error) {throw $state.Error};if (-not $state.Passed) {throw 'Automation UI test not completed.'};Write-Output 'FLOW automation UI passed: manual clock, interval, daily, condition, invalid sample, reset and stale journal.'}
    } finally {$win.Dispose()}
}
