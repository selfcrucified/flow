# Condition editor; explicitly evaluate a snapshot, then hand selected actions to the existing builder.
function Show-FlowConditionEditor {
    param([Windows.Forms.Form]$Owner,[switch]$Test)
    $win=New-Object Windows.Forms.Form
    $win.Text="FLOW. / Условия $script:FlowVersion"
    $win.StartPosition='CenterScreen';$win.Size=New-Object Drawing.Size(1120,730)
    $win.MinimumSize=New-Object Drawing.Size(850,560)
    $win.BackColor=$bg;$win.ForeColor=$fg;$win.Font=New-Object Drawing.Font('Segoe UI',10)
    $layout=New-Object Windows.Forms.TableLayoutPanel
    $layout.Dock='Fill';$layout.Padding=New-Object Windows.Forms.Padding(12);$layout.ColumnCount=2;$layout.RowCount=4
    foreach ($w in @(55,45)) {[void]$layout.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',$w)))}
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',60)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',82)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',48)))
    $win.Controls.Add($layout)
    $help=New-Label 'Сценарий JSON v2. Переменные: disk.c.free.percent, ram.used.percent, cpu.percent, vpn.state, zapret.state. Операторы eq/ne/lt/le/gt/ge. Ветви Then/Else содержат ID действий.'
    $help.AutoSize=$false;$help.Dock='Fill'
    $layout.Controls.Add($help,0,0);$layout.SetColumnSpan($help,2)
    $editor=New-Object Windows.Forms.TextBox
    $result=New-Object Windows.Forms.TextBox
    foreach ($control in @($editor,$result)) {
        $control.Dock='Fill';$control.Multiline=$true;$control.ScrollBars='Both';$control.WordWrap=$false
        $control.BackColor=$panel;$control.ForeColor=$fg;$control.Font=New-Object Drawing.Font('Consolas',10)
    }
    $editor.AcceptsReturn=$true;$editor.AcceptsTab=$true;$editor.MaxLength=16384
    $result.ReadOnly=$true
    $layout.Controls.Add($editor,0,1);$layout.Controls.Add($result,1,1)
    $bar=New-Object Windows.Forms.FlowLayoutPanel
    $bar.Dock='Fill';$bar.WrapContents=$true
    $sample=New-Button 'Пример' 90
    $evaluate=New-Button 'Проверить условие' 175
    $evaluate.BackColor=$accent
    $apply=New-Button 'В конструктор' 150;$apply.Enabled=$false
    $copy=New-Button 'Копировать JSON' 145
    $library=New-Button 'Библиотека' 115
    $automation=New-Button 'Автоматизация' 140
    $bar.Controls.AddRange(@($sample,$evaluate,$apply,$copy,$library,$automation))
    $layout.Controls.Add($bar,0,2);$layout.SetColumnSpan($bar,2)
    $foot=New-Label 'Один снимок по кнопке. Ничего не выполняется и не сохраняется. В конструктор передаются выбранные шаги, а не постоянно действующее условие.'
    $foot.AutoSize=$false;$foot.Dock='Fill'
    $layout.Controls.Add($foot,0,3);$layout.SetColumnSpan($foot,2)
    $state=@{Plan=$null;Request=$null;Error=$null;Passed=$false}
    $example=[ordered]@{
        Schema=2
        Variables=[ordered]@{'user.limit'=10}
        Steps=@(
            [ordered]@{Variable='disk.c.free.percent';Operator='lt';Value=[ordered]@{Variable='user.limit'};Then=@('files.overview');Else=@('system.disks')}
        )
    } | ConvertTo-Json -Depth 6
    function Reset-ConditionPreview {
        $state.Plan=$null;$apply.Enabled=$false
        $result.Text='Проверь условие по актуальному снимку. До этого ветвь не выбрана.'
    }
    function Show-ConditionEvaluation {
        Reset-ConditionPreview
        try {
            [void](Read-FlowConditionalDefinition -Catalog $tasks -Json $editor.Text)
            $data=if ($Test) {[pscustomobject]@{Utc='fixture';Facts=@{'disk.c.free.percent'=5}}} else {Get-FlowConditionFacts}
            $plan=Resolve-FlowConditionalScenario -Catalog $tasks -Json $editor.Text -Facts $data.Facts
            $lines=@("Снимок: $($data.Utc)",'','Условия:')+@($plan.Trace)+@('','Выбранные действия:')
            $i=0
            foreach ($id in $plan.Steps) {
                $i++
                $a=$tasks | Where-Object Id -ceq $id | Select-Object -First 1
                $lines+=("$i. $($a.Title) [$id]")
            }
            if ($plan.Steps.Count -eq 0) {$lines+='Ветвь пуста: выполнять нечего.'}
            $lines+=@('','Доступные ID действий:')+@($tasks | ForEach-Object {"$($_.Id) — $($_.Title)"})
            $result.Text=$lines -join $NL
            $state.Plan=$plan
            $apply.Enabled=($plan.Steps.Count -gt 0)
        } catch {$result.Text=$_.Exception.Message}
    }
    $editor.Add_TextChanged({Reset-ConditionPreview})
    $sample.Add_Click({$editor.Text=$example})
    $evaluate.Add_Click({Show-ConditionEvaluation})
    $apply.Add_Click({
        if ($state.Plan -and $state.Plan.Steps.Count -gt 0) {
            $state.Request=[pscustomobject]@{Steps=@($state.Plan.Steps)}
            $win.Close()
        }
    })
    $copy.Add_Click({try {[Windows.Forms.Clipboard]::SetText($editor.Text)}catch{$result.Text=$_.Exception.Message}})
    $library.Add_Click({
        try {
            $request=Show-FlowScenarioLibrary -Owner $win -Schema 2 -Draft $editor.Text
            if ($request) {
                if ([Windows.Forms.MessageBox]::Show($win,'Заменить текущий JSON выбранной записью?','FLOW.',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,[Windows.Forms.MessageBoxDefaultButton]::Button2) -eq 'Yes') {
                    [void](Read-FlowConditionalDefinition -Catalog $tasks -Json $request.Json)
                    $editor.Text=$request.Json
                }
            }
        } catch {$result.Text=$_.Exception.Message}
    })
    $automation.Add_Click({
        try {Show-FlowAutomation -Owner $win -ScenarioJson $editor.Text} catch {$result.Text=$_.Exception.Message}
    })
    $editor.Text=$example
    if ($Test) {
        $win.Add_Shown({
            try {
                $evaluate.PerformClick()
                if (-not $apply.Enabled -or $state.Plan.Steps[0] -ne 'files.overview') {throw 'Condition preview failed.'}
                $editor.AppendText(' ')
                if ($apply.Enabled -or $state.Plan) {throw 'Stale preview accepted.'}
                $evaluate.PerformClick()
                $apply.PerformClick()
                if (-not $state.Request -or $state.Request.Steps[0] -ne 'files.overview') {throw 'Conditional plan handoff failed.'}
                $state.Passed=$true
            } catch {$state.Error=$_.Exception.Message}
            $win.Close()
        })
    }
    try {
        Set-FlowFormTheme $win
        if ($Owner) {[void]$win.ShowDialog($Owner)} else {[void]$win.ShowDialog()}
        if ($Test) {if ($state.Error) {throw $state.Error};if (-not $state.Passed) {throw 'Condition editor test not completed.'};Write-Output 'FLOW condition editor passed: evaluation, stale-preview invalidation and branch handoff.'}
        elseif ($state.Request) {$state.Request}
    } finally {$win.Dispose()}
}
