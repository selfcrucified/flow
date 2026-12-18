# FLOW. Scenario editor. Returns validated IDs to the main runner; never invokes collectors itself.
function Show-FlowScenarioBuilder {
    param([Windows.Forms.Form]$Owner,[switch]$Test)
    $win=New-Object Windows.Forms.Form
    $win.Text="FLOW. / Конструктор $script:FlowVersion"
    $win.StartPosition='CenterScreen';$win.Size=New-Object Drawing.Size(1050,680)
    $win.MinimumSize=New-Object Drawing.Size(900,540)
    $win.BackColor=$bg;$win.ForeColor=$fg;$win.Font=New-Object Drawing.Font('Segoe UI',10)
    $layout=New-Object Windows.Forms.TableLayoutPanel
    $layout.Dock='Fill';$layout.Padding=New-Object Windows.Forms.Padding(12);$layout.ColumnCount=2;$layout.RowCount=5
    foreach ($w in @(45,55)) {[void]$layout.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',$w)))}
    foreach ($h in @(34,28)) {[void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$h)))}
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',65)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',80)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',35)))
    $win.Controls.Add($layout)
    $head=New-Label 'FLOW. / SCENARIOS'
    $head.Font=New-Object Drawing.Font('Segoe UI',16);$head.ForeColor=$fg
    $layout.Controls.Add($head,0,0);$layout.SetColumnSpan($head,2)
    $layout.Controls.Add((New-Label 'ДОСТУПНЫЕ ДЕЙСТВИЯ'),0,1)
    $layout.Controls.Add((New-Label 'ПОСЛЕДОВАТЕЛЬНОСТЬ (сверху вниз)'),1,1)
    $catalog=New-Object Windows.Forms.ListBox
    $sequence=New-Object Windows.Forms.ListBox
    foreach ($list in @($catalog,$sequence)) {$list.Dock='Fill';$list.BackColor=$panel;$list.ForeColor=$fg;$list.IntegralHeight=$false;$list.HorizontalScrollbar=$true}
    foreach ($a in $tasks) {[void]$catalog.Items.Add($a.Title)}
    $layout.Controls.Add($catalog,0,2);$layout.Controls.Add($sequence,1,2)
    $buttons=New-Object Windows.Forms.FlowLayoutPanel
    $buttons.Dock='Fill';$buttons.WrapContents=$true
    $add=New-Button 'Добавить' 95
    $remove=New-Button 'Убрать' 80
    $up=New-Button 'Вверх' 72
    $down=New-Button 'Вниз' 72
    $preview=New-Button 'Симуляция' 105;$preview.BackColor=$panel
    $export=New-Button 'Копировать JSON' 145
    $import=New-Button 'Вставить JSON' 135
    $execute=New-Button 'Запустить' 115
    $execute.BackColor=$accent
    $conditions=New-Button 'Условия' 100
    $library=New-Button 'Библиотека' 115
    $automation=New-Button 'Автоматизация' 140
    $buttons.Controls.AddRange(@($add,$remove,$up,$down,$preview,$execute,$conditions,$export,$import,$library,$automation))
    $layout.Controls.Add($buttons,0,3);$layout.SetColumnSpan($buttons,2)
    $report=New-Object Windows.Forms.TextBox
    $report.Dock='Fill';$report.Multiline=$true;$report.ReadOnly=$true;$report.ScrollBars='Vertical';$report.BackColor=$panel;$report.ForeColor=$fg
    $report.Text='Добавь действия и задай порядок. Симуляция только показывает план. Никаких запросов, чтения файлов или изменений системы.'
    $layout.Controls.Add($report,0,4);$layout.SetColumnSpan($report,2)
    $ids=New-Object 'System.Collections.Generic.List[string]'
    $state=@{Error=$null;Passed=$false;Request=$null}
    function Refresh-ScenarioList([int]$index=-1) {
        $sequence.Items.Clear()
        foreach ($id in $ids) {
            $a=$tasks | Where-Object Id -ceq $id | Select-Object -First 1
            [void]$sequence.Items.Add(("{0:00}. {1}" -f ($sequence.Items.Count+1),$a.Title))
        }
        if ($index -ge 0 -and $index -lt $sequence.Items.Count) {$sequence.SelectedIndex=$index}
        $report.Text='План изменён. Нажми «Симуляция».'
    }
    function Add-ScenarioItem {
        if ($catalog.SelectedIndex -lt 0 -or $ids.Count -ge 50) {return}
        $ids.Add([string]$tasks[$catalog.SelectedIndex].Id)
        Refresh-ScenarioList ($ids.Count-1)
    }
    function Move-ScenarioItem([int]$delta) {
        $i=$sequence.SelectedIndex;$j=$i+$delta
        if ($i -lt 0 -or $j -lt 0 -or $j -ge $ids.Count) {return}
        $v=$ids[$i];$ids.RemoveAt($i);$ids.Insert($j,$v)
        Refresh-ScenarioList $j
    }
    function Show-ScenarioPreview {
        try {
            $plan=@(Resolve-FlowScenario -Catalog $tasks -Steps $ids.ToArray())
            $lines=@('СИМУЛЯЦИЯ / ни один шаг не выполнен.')
            $n=0
            foreach ($a in $plan) {
                $n++
                $risk=switch ($a.Capability) {'ExternalNetwork' {'внешние диагностические запросы'} 'FileContent' {'чтение содержимого файлов'} 'Folder' {'чтение метаданных выбранной папки'} default {'локальные сведения'}}
                $lines+=("$n. $($a.Title) | $risk")
            }
            if (@($plan | Where-Object RequiresFolder).Count -gt 0) {$lines+='Потребуется выбранная пользователем папка.'}
            $lines+='«Запустить» передаст цепочку основному исполнителю; необходимые разрешения будут запрошены отдельно.'
            $report.Text=$lines -join $NL
        } catch {$report.Text=$_.Exception.Message}
    }
    function Import-ScenarioText([string]$json) {
        # Only mutate the editor after validation of all IDs.
        $plan=@(Read-FlowScenarioJson -Catalog $tasks -Json $json)
        $ids.Clear()
        foreach ($a in $plan) {$ids.Add([string]$a.Id)}
        Refresh-ScenarioList 0
    }
    $add.Add_Click({Add-ScenarioItem})
    $catalog.Add_DoubleClick({Add-ScenarioItem})
    $remove.Add_Click({$i=$sequence.SelectedIndex;if ($i -ge 0) {$ids.RemoveAt($i);Refresh-ScenarioList ([Math]::Min($i,$ids.Count-1))}})
    $up.Add_Click({Move-ScenarioItem -1})
    $down.Add_Click({Move-ScenarioItem 1})
    $conditions.Add_Click({
        try {
            $request=Show-FlowConditionEditor -Owner $win
            if ($request) {
                if ($ids.Count -gt 0 -and [Windows.Forms.MessageBox]::Show($win,'Заменить текущую цепочку выбранной ветвью?','FLOW.',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,[Windows.Forms.MessageBoxDefaultButton]::Button2) -ne 'Yes') {return}
                $ids.Clear()
                foreach ($id in $request.Steps) {$ids.Add([string]$id)}
                Refresh-ScenarioList 0
                $report.Text='Ветка выбрана по снимку. Теперь можно проверить порядок и запустить цепочку с обычным подтверждением. Условия повторно не вычисляются.'
            }
        } catch {$report.Text=$_.Exception.Message}
    })
    $library.Add_Click({
        try {
            $draft=if ($ids.Count -gt 0) {New-FlowScenarioJson -Catalog $tasks -Steps $ids.ToArray()} else {''}
            $request=Show-FlowScenarioLibrary -Owner $win -Schema 1 -Draft $draft
            if ($request) {
                if ($ids.Count -gt 0 -and [Windows.Forms.MessageBox]::Show($win,'Заменить текущую цепочку выбранной записью?','FLOW.',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,[Windows.Forms.MessageBoxDefaultButton]::Button2) -ne 'Yes') {return}
                Import-ScenarioText $request.Json
            }
        } catch {$report.Text=$_.Exception.Message}
    })
    $automation.Add_Click({
        try {
            $draft=if ($ids.Count -gt 0) {New-FlowScenarioJson -Catalog $tasks -Steps $ids.ToArray()} else {''}
            Show-FlowAutomation -Owner $win -ScenarioJson $draft
        } catch {$report.Text=$_.Exception.Message}
    })
    $preview.Add_Click({Show-ScenarioPreview})
    $execute.Add_Click({
        try {
            $plan=@(Resolve-FlowScenario -Catalog $tasks -Steps $ids.ToArray())
            $state.Request=[pscustomobject]@{Steps=@($plan | ForEach-Object Id)}
            $win.Close()
        } catch {$report.Text=$_.Exception.Message}
    })
    $export.Add_Click({try {[Windows.Forms.Clipboard]::SetText((New-FlowScenarioJson -Catalog $tasks -Steps $ids.ToArray()));$report.Text='JSON скопирован. Это только данные, не скрипт.'}catch{$report.Text=$_.Exception.Message}})
    $import.Add_Click({try {Import-ScenarioText ([Windows.Forms.Clipboard]::GetText())}catch{$report.Text=$_.Exception.Message}})
    if ($Test) {
        $win.Add_Shown({
            try {
                $catalog.SelectedIndex=0;$add.PerformClick()
                $catalog.SelectedIndex=6;$add.PerformClick()
                $up.PerformClick()
                if ($ids.Count -ne 2 -or $ids[0] -ne 'network.connectivity') {throw 'Builder reorder failed.'}
                $preview.PerformClick()
                if ($report.Text -notmatch 'ни один шаг не выполнен' -or $report.Text -notmatch 'внешние диагностические запросы') {throw 'Builder preview failed.'}
                $json=New-FlowScenarioJson -Catalog $tasks -Steps $ids.ToArray()
                Import-ScenarioText $json
                if ($ids.Count -ne 2 -or $sequence.Items.Count -ne 2) {throw 'Builder import failed.'}
                $remove.PerformClick()
                if ($ids.Count -ne 1 -or $ids[0] -ne 'system.overview') {throw 'Builder removal failed.'}
                $catalog.SelectedIndex=0;$add.PerformClick()
                $catalog.SelectedIndex=3;$add.PerformClick()
                $up.PerformClick()
                $state.Passed=$true
                $execute.PerformClick()
                if (-not $state.Request -or ($state.Request.Steps -join ',') -ne 'system.overview,system.apps,system.overview') {throw 'Execution handoff lost ordering or repetition.'}
            } catch {$state.Error=$_.Exception.Message}
            $win.Close()
        })
    }
    try {
        Set-FlowFormTheme $win
        if ($Owner) {[void]$win.ShowDialog($Owner)} else {[void]$win.ShowDialog()}
        if ($Test) {if ($state.Error) {throw $state.Error};if (-not $state.Passed) {throw 'Builder test not executed.'};Write-Output 'FLOW scenario builder passed: add, reorder, preview, import, removal and ordered execution handoff.'} else {if ($state.Request) {$state.Request}}
    } finally {$win.Dispose()}
}
