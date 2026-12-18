# Library UI. Returns JSON to its caller; never runs a scenario.
function Show-FlowScenarioLibrary {
    param([Windows.Forms.Form]$Owner,[int]$Schema=1,[string]$Draft='', [switch]$Test)
    $dir=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'FLOW.Scenarios'
    if ($Test) {$dir=Join-Path ([IO.Path]::GetTempPath()) ('flow-library-ui-'+[guid]::NewGuid().ToString('N'))}
    $win=New-Object Windows.Forms.Form
    $win.Text="FLOW. / Библиотека $script:FlowVersion"
    $win.StartPosition='CenterScreen';$win.Size=New-Object Drawing.Size(1060,670);$win.MinimumSize=New-Object Drawing.Size(900,540)
    $win.BackColor=$bg;$win.ForeColor=$fg;$win.Font=New-Object Drawing.Font('Segoe UI',10)
    $layout=New-Object Windows.Forms.TableLayoutPanel
    $layout.Dock='Fill';$layout.Padding=New-Object Windows.Forms.Padding(12);$layout.ColumnCount=2;$layout.RowCount=5
    foreach ($w in @(40,60)) {[void]$layout.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',$w)))}
    foreach ($h in @(38,40)) {[void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$h)))}
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
    foreach ($h in @(82,48)) {[void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$h)))}
    $win.Controls.Add($layout)
    $heading=New-Label "FLOW. / БИБЛИОТЕКА · JSON v$Schema"
    $heading.Font=New-Object Drawing.Font('Segoe UI',16);$heading.ForeColor=$fg
    $layout.Controls.Add($heading,0,0);$layout.SetColumnSpan($heading,2)
    $filter=New-Object Windows.Forms.TextBox;$filter.Dock='Fill';$filter.BackColor=$panel;$filter.ForeColor=$fg
    $layout.Controls.Add($filter,0,1)
    $meta=New-Object Windows.Forms.TableLayoutPanel;$meta.Dock='Fill';$meta.ColumnCount=2;$meta.RowCount=2
    foreach ($w in @(65,35)) {[void]$meta.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',$w)))}
    $name=New-Object Windows.Forms.TextBox;$name.Dock='Fill';$name.MaxLength=80
    $category=New-Object Windows.Forms.TextBox;$category.Dock='Fill';$category.MaxLength=40
    $meta.Controls.Add((New-Label 'Название'),0,0);$meta.Controls.Add((New-Label 'Категория'),1,0)
    $meta.Controls.Add($name,0,1);$meta.Controls.Add($category,1,1)
    $layout.Controls.Add($meta,1,1)
    $list=New-Object Windows.Forms.ListBox;$list.Dock='Fill';$list.BackColor=$panel;$list.ForeColor=$fg;$list.HorizontalScrollbar=$true
    $layout.Controls.Add($list,0,2)
    $editor=New-Object Windows.Forms.TextBox;$editor.Dock='Fill';$editor.Multiline=$true;$editor.MaxLength=16384;$editor.WordWrap=$false;$editor.ScrollBars='Both'
    $editor.BackColor=$panel;$editor.ForeColor=$fg;$editor.Font=New-Object Drawing.Font('Consolas',10)
    $layout.Controls.Add($editor,1,2)
    $bar=New-Object Windows.Forms.FlowLayoutPanel;$bar.Dock='Fill';$bar.WrapContents=$true
    $load=New-Button 'Загрузить запись' 150
    $save=New-Button 'Сохранить копию' 155
    $use=New-Button 'В редактор' 125;$use.BackColor=$accent
    $paste=New-Button 'Вставить JSON' 135
    $copy=New-Button 'Копировать JSON' 145
    $reload=New-Button 'Обновить' 95
    $bar.Controls.AddRange(@($load,$save,$use,$paste,$copy,$reload))
    $layout.Controls.Add($bar,0,3);$layout.SetColumnSpan($bar,2)
    $status=New-Label ('Фильтр слева: название/категория. Сохранение только по кнопке. '+$dir)
    $status.AutoSize=$false;$status.Dock='Fill';$layout.Controls.Add($status,0,4);$layout.SetColumnSpan($status,2)
    $state=@{Rows=@();Visible=@();Request=$null;Error=$null;Passed=$false}
    function Update-LibraryFilter {
        $needle=$filter.Text.Trim()
        $state.Visible=@($state.Rows | Where-Object {-not $needle -or ($_.Name+' '+$_.Category).IndexOf($needle,[StringComparison]::OrdinalIgnoreCase) -ge 0})
        $list.Items.Clear()
        foreach ($row in $state.Visible) {[void]$list.Items.Add("[$($row.Category)] $($row.Name)$(if ($row.Utc) {' · '+$row.Utc.Substring(0,19)})")}
    }
    function Reload-Library {
        $templates=@()
        if ($Schema -eq 1) {
            foreach ($p in $flowPresets) {$templates+=[pscustomobject]@{Name=$p.Title;Category='Шаблон';Json=(New-FlowScenarioJson -Catalog $tasks -Steps $p.Steps);Utc=$null}}
        } else {
            $templates+= [pscustomobject]@{Name='Мало места на C:';Category='Шаблон';Utc=$null;Json='{"Schema":2,"Variables":{"user.limit":10},"Steps":[{"Variable":"disk.c.free.percent","Operator":"lt","Value":{"Variable":"user.limit"},"Then":["files.overview"],"Else":["system.disks"]}]}'}
        }
        $rows=@(Read-FlowLibrary -Catalog $tasks -Directory $dir | Where-Object ScenarioSchema -eq $Schema | Sort-Object Utc -Descending)
        $state.Rows=@($templates)+$rows
        Update-LibraryFilter
    }
    function Load-LibrarySelection {
        if ($list.SelectedIndex -lt 0) {return}
        $row=$state.Visible[$list.SelectedIndex]
        $name.Text=$row.Name;$category.Text=if ($row.Category -eq 'Шаблон') {'Мои сценарии'} else {$row.Category}
        $editor.Text=$row.Json
        $status.Text='Запись загружена в черновик. Изменения не сохраняются автоматически.'
    }
    function Assert-LibraryDraft {
        if ((Test-FlowLibraryDocument $tasks $editor.Text) -ne $Schema) {throw "Этот редактор принимает JSON v$Schema."}
    }
    $filter.Add_TextChanged({Update-LibraryFilter})
    $load.Add_Click({Load-LibrarySelection})
    $list.Add_DoubleClick({Load-LibrarySelection})
    $save.Add_Click({
        try {
            Assert-LibraryDraft
            $entry=Save-FlowLibraryEntry -Catalog $tasks -Directory $dir -Name $name.Text -Category $category.Text -Json $editor.Text
            Reload-Library
            $status.Text="Сохранена новая запись: $($entry.Name). Предыдущие записи не изменены."
        } catch {$status.Text=$_.Exception.Message}
    })
    $use.Add_Click({
        try {Assert-LibraryDraft;$state.Request=[pscustomobject]@{Json=$editor.Text;Schema=$Schema};$win.Close()}catch{$status.Text=$_.Exception.Message}
    })
    $paste.Add_Click({try {$json=[Windows.Forms.Clipboard]::GetText();if ((Test-FlowLibraryDocument $tasks $json) -ne $Schema) {throw 'Другой формат сценария.'};$editor.Text=$json}catch{$status.Text=$_.Exception.Message}})
    $copy.Add_Click({try {Assert-LibraryDraft;[Windows.Forms.Clipboard]::SetText($editor.Text);$status.Text='JSON скопирован.'}catch{$status.Text=$_.Exception.Message}})
    $reload.Add_Click({try {Reload-Library}catch{$status.Text=$_.Exception.Message}})
    $name.Text='Новый сценарий';$category.Text='Мои сценарии';$editor.Text=$Draft
    try {Reload-Library} catch {$status.Text=$_.Exception.Message}
    if ($Test) {
        $win.Add_Shown({
            try {
                if ([IO.Directory]::Exists($dir) -or $list.Items.Count -ne $flowPresets.Count) {throw 'Template initialization failed or wrote files.'}
                $list.SelectedIndex=0;$load.PerformClick()
                $name.Text='UI test';$category.Text='Test';$save.PerformClick()
                if (@(Read-FlowLibrary -Catalog $tasks -Directory $dir).Count -ne 1) {throw 'UI save failed.'}
                $filter.Text='UI test'
                if ($list.Items.Count -ne 1) {throw 'Library filter failed.'}
                $list.SelectedIndex=0;$load.PerformClick();$use.PerformClick()
                if (-not $state.Request -or $state.Request.Schema -ne 1) {throw 'Library handoff failed.'}
                $state.Passed=$true
            } catch {$state.Error=$_.Exception.Message}
            $win.Close()
        })
    }
    try {
        Set-FlowFormTheme $win
        if ($Owner) {[void]$win.ShowDialog($Owner)} else {[void]$win.ShowDialog()}
        if ($Test) {if ($state.Error) {throw $state.Error};if (-not $state.Passed) {throw 'Library test not completed.'};Write-Output 'FLOW library UI passed: templates, save, filter, load and editor handoff.'}
        elseif ($state.Request) {$state.Request}
    } finally {
        $win.Dispose()
        if ($Test -and [IO.Directory]::Exists($dir)) {foreach ($file in [IO.Directory]::GetFiles($dir)) {[IO.File]::Delete($file)};[IO.Directory]::Delete($dir)}
    }
}
