# FLOW. DiagnosticRunner.ps1
$timer = New-Object Windows.Forms.Timer
$timer.Interval = 100
function Set-Busy([bool]$value) {
    $script:busy = $value
    foreach ($c in @($run,$preset,$checks,$choose,$open,$clear,$copy,$save,$history,$monitor,$processes,$snapshots,$storage,$builder)) { $c.Enabled = -not $value }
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
    $folderTasksSelected = @($script:queue | Where-Object { $tasks[$_].RequiresFolder }).Count -gt 0
    if ($folderTasksSelected -and (Test-IsRootPath $script:scanPath)) {
        $answer = [Windows.Forms.MessageBox]::Show(
            $form,
            'Выбран корень диска. FLOW проверит только файлы непосредственно в корне, без вложенных папок. Системные и служебные файлы будут пропущены. Продолжить?',
            'FLOW. / предупреждение',
            [Windows.Forms.MessageBoxButtons]::YesNo,
            [Windows.Forms.MessageBoxIcon]::Warning
        )
        if ($answer -ne [Windows.Forms.DialogResult]::Yes) {
            $status.Text = 'Запуск анализа папки отменён.'
            return
        }
    }
    $script:position = 0
    $script:failed = 0
    $script:cancel = $false
    $output.Clear()
    $selectedNames = @($script:queue | ForEach-Object { $tasks[$_].Title })
    $scenario = if ($preset.SelectedIndex -ge 0 -and $preset.SelectedIndex -lt $flowPresets.Count) { [string]$preset.SelectedItem } else { 'Свой набор' }
    [void]$script:runHistory.Add([pscustomobject]@{
        Started=Get-Date; Finished=$null; Scenario=$scenario
        Steps=$script:queue.Count; Errors=0; Result='Выполняется'; TaskNames=$selectedNames
    })
    $script:currentHistory = $script:runHistory.Count - 1
    Add-Log ("FLOW. / Windows $script:FlowVersion / "+(Get-Date -Format 'dd.MM.yyyy HH:mm:ss'))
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
