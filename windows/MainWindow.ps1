# FLOW. MainWindow.ps1
$script:scanPath = Get-DownloadsPath
$script:busy = $false
$script:queue = @()
$script:position = 0
$script:failed = 0
$script:cancel = $false
$script:runHistory = New-Object System.Collections.ArrayList
$script:currentHistory = -1
$form = New-Object Windows.Forms.Form
$form.Text = "FLOW. / Windows $script:FlowVersion"
$form.StartPosition = 'CenterScreen'
$form.Size = New-Object Drawing.Size(1060,690)
$form.MinimumSize = New-Object Drawing.Size(960,590)
$form.BackColor = $bg
$form.ForeColor = $fg
$form.Font = New-Object Drawing.Font('Segoe UI',10)
$form.AutoScaleMode = 'Dpi'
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
$title = New-Label 'FLOW.'
$title.Font = New-Object Drawing.Font('Segoe UI',18)
$title.ForeColor = $fg
$title.Anchor = 'Left'
$titleBar = New-Object Windows.Forms.TableLayoutPanel
$titleBar.Dock = 'Fill'
$titleBar.ColumnCount = 6
$titleBar.RowCount = 1
[void]$titleBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
[void]$titleBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',160)))
[void]$titleBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',140)))
[void]$titleBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',130)))
[void]$titleBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',115)))
[void]$titleBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',150)))
$titleBar.Controls.Add($title,0,0)
$monitor = New-Button 'Мониторинг' 150
$monitor.BackColor = $accent
$monitor.Anchor = 'Right'
$titleBar.Controls.Add($monitor,1,0)
$processes = New-Button 'Процессы' 130
$processes.Anchor = 'Right'
$titleBar.Controls.Add($processes,2,0)
$snapshots = New-Button 'Снимки' 120
$snapshots.Anchor = 'Right'
$titleBar.Controls.Add($snapshots,3,0)
$storage = New-Button 'Файлы' 105
$storage.Anchor = 'Right'
$titleBar.Controls.Add($storage,4,0)
$builder=New-Button 'Конструктор' 140
$builder.Anchor='Right'
$titleBar.Controls.Add($builder,5,0)
$builder.Add_Click({
    try {
        $request=Show-FlowScenarioBuilder -Owner $form
        if ($request) {Start-FlowDiagnosticRun -Steps $request.Steps -Scenario 'Пользовательская цепочка'}
    }
    catch { [void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'FLOW. / Конструктор') }
})
$storage.Add_Click({
    try { Show-FlowDiskScan -Owner $form }
    catch { [void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'FLOW. / Файлы') }
})
$snapshots.Add_Click({
    try { Show-FlowSnapshots -Owner $form }
    catch { [void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'FLOW. / Снимки') }
})
$processes.Add_Click({
    try { Show-FlowProcesses -Owner $form }
    catch { [void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'FLOW. / Процессы') }
})
$root.Controls.Add($titleBar,0,0)
$monitor.Add_Click({
    try { Show-FlowMonitor -Owner $form }
    catch { [void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'FLOW. / Мониторинг') }
})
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
[void]$preset.Items.AddRange([object[]](@($flowPresets | ForEach-Object Title)+@('Свой набор')))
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
    if ($preset.SelectedIndex -lt 0 -or $preset.SelectedIndex -ge $flowPresets.Count) {return}
    $ids=@($flowPresets[$preset.SelectedIndex].Steps)
    $script:settingPreset = $true
    try {
        for ($i=0;$i -lt $tasks.Count;$i++) { $checks.SetItemChecked($i,($ids -ccontains $tasks[$i].Id)) }
    } finally { $script:settingPreset = $false }
})
$checks.Add_ItemCheck({
    if (-not $script:settingPreset -and -not $script:busy) {
        $script:settingPreset = $true
        try { $preset.SelectedIndex = $flowPresets.Count } finally { $script:settingPreset = $false }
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
            $pathLabel.Text = if (Test-IsRootPath $script:scanPath) { "$($script:scanPath)  [корень диска]" } else { $script:scanPath }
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
