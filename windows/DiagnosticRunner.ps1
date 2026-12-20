# FLOW. DiagnosticRunner.ps1
$timer = New-Object Windows.Forms.Timer
$timer.Interval = 100
$runnerState=@{Worker=$null;Closing=$false;Folder=$null;ModuleRoot=$PSScriptRoot}
function Set-Busy([bool]$value) {
    $script:busy = $value
    foreach ($c in @($run,$preset,$checks,$choose,$open,$clear,$copy,$save,$history,$monitor,$processes,$snapshots,$storage,$fileOps,$background,$builder,$overview,$diagnostics,$automation,$dashboard.Refresh)) { $c.Enabled = -not $value }
    $stop.Enabled = $value
}
function Finish-Run {
    $timer.Stop()
    if ($runnerState.Worker) {
        Close-FlowDiagnosticWorker $runnerState.Worker
        $runnerState.Worker=$null
    }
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
    if ($runnerState.Closing) {$form.Close()}
}
function Start-FlowDiagnosticRun {
    param([object[]]$Steps,[string]$Scenario,[switch]$TestConsent)
    if ($script:busy) {return}
    if ($script:FlowBackground -and $script:FlowBackground.LiveWorker) {throw 'Фоновый сценарий выполняется. Дождись завершения или останови его в истории.'}
    if ($TestConsent -and -not $SmokeTest -and -not $ScenarioRunSmokeTest) {throw 'Test consent is available only in CI test mode.'}
    $req=Get-FlowExecutionRequirements -Catalog $tasks -Steps $Steps
    $needsConsent=$req.NeedsNetwork -or $req.NeedsContent -or $req.NeedsFolder
    if ($needsConsent -and -not $TestConsent) {
        $message=@("Сценарий: $Scenario | шагов: $($req.Steps.Count)")
        if ($req.NeedsNetwork) {$message+='DNS example.com и TCP 1.1.1.1:443: исходящие тестовые запросы.'}
        if ($req.NeedsContent) {$message+='Чтение содержимого файлов для хеширования и локальной проверки подписей. Файлы не отправляются.'}
        if ($req.NeedsFolder) {
            $message+="Папка анализа: $script:scanPath (только верхний уровень)."
            if (Test-IsRootPath $script:scanPath) {$message+='Выбран корень диска, а не весь диск рекурсивно.'}
        }
        $message+='Ничего не удаляется, не перемещается и не изменяется. Разрешить этот запуск?'
        $answer=[Windows.Forms.MessageBox]::Show($form,($message -join $NL),'FLOW. / подтверждение',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,[Windows.Forms.MessageBoxDefaultButton]::Button2)
        if ($answer -ne [Windows.Forms.DialogResult]::Yes) {$status.Text='Запуск отменён. Ни один шаг не выполнен.';return}
    }
    if ($script:FlowBackground -and $script:FlowBackground.LiveWorker) {throw 'Фоновый сценарий успел запуститься; повтори после завершения.'}
    # The complete plan is validated before touching queue or history.
    $plan=New-FlowExecutionPlan -Catalog $tasks -Steps $Steps -AllowNetwork:$req.NeedsNetwork -AllowFileContent:$req.NeedsContent -AllowFolder:$req.NeedsFolder
    $runnerState.Worker=New-FlowDiagnosticWorker
    $runnerState.Folder=[string]$script:scanPath
    Show-FlowPage 'Diagnostics'
    $script:queue=@($plan.Queue)
    $script:position = 0
    $script:failed = 0
    $script:cancel = $false
    $output.Clear()
    $selectedNames = @($script:queue | ForEach-Object { $tasks[$_].Title })
    if ($script:runHistory.Count -ge 100) {$script:runHistory.RemoveAt(0)}
    [void]$script:runHistory.Add([pscustomobject]@{
        Started=Get-Date; Finished=$null; Scenario=$scenario
        Steps=$script:queue.Count; Errors=0; Result='Выполняется'; TaskNames=$selectedNames
    })
    $script:currentHistory = $script:runHistory.Count - 1
    Add-Log ("FLOW. / Windows $script:FlowVersion / "+(Get-Date -Format 'dd.MM.yyyy HH:mm:ss'))
    Add-Log 'Режим чтения. Отчёт остаётся локально до явного сохранения или копирования.'
    Add-Log "Сценарий: $Scenario | шагов: $($script:queue.Count)"
    Add-Log 'При ошибке отдельного шага выполнение продолжается; остановка между шагами.'
    Set-Busy $true
    $timer.Start()
}
$run.Add_Click({
    if ($script:busy) {return}
    $selected=@($checks.CheckedIndices | ForEach-Object {$tasks[[int]$_].Id})
    if ($selected.Count -eq 0) {$status.Text='Выберите хотя бы один шаг.';return}
    $scenario=if ($preset.SelectedIndex -ge 0 -and $preset.SelectedIndex -lt $flowPresets.Count) {[string]$preset.SelectedItem} else {'Свой набор'}
    try {Start-FlowDiagnosticRun -Steps $selected -Scenario $scenario -TestConsent:$SmokeTest}
    catch {$status.Text=$_.Exception.Message}
})
$stop.Add_Click({ $script:cancel = $true; $status.Text='Остановка после текущего шага...' })
$timer.Add_Tick({
    $timer.Stop()
    try {
        $worker=$runnerState.Worker
        if ($worker.Pending) {
            if (-not $worker.Pending.IsCompleted) {return}
            try {
                $lines=@(Receive-FlowDiagnosticWorker $worker)
                if ($lines.Count -eq 0) {Add-Log 'Нет доступных данных.'}
                foreach ($line in $lines) {Add-Log ([string]$line)}
            } catch {
                $script:failed++
                Add-Log ('ОШИБКА: '+$_.Exception.Message)
            }
        }
        if ($script:cancel -or $script:position -ge $script:queue.Count) {Finish-Run;return}
        $item=$tasks[$script:queue[$script:position]]
        $script:position++
        $status.Text="Шаг $script:position / $($script:queue.Count): $($item.Title)"
        Add-Log ''
        Add-Log "[$script:position/$($script:queue.Count)] $($item.Title)"
        try {Start-FlowDiagnosticWorker $worker $runnerState.ModuleRoot $item.Id $runnerState.Folder}
        catch {$script:failed++;Add-Log ('ОШИБКА: '+$_.Exception.Message)}
    } finally {if ($script:busy -and -not $form.IsDisposed) {$timer.Start()}}
})
$form.Add_FormClosing({
    param($sender,$e)
    if ($script:busy) {
        $e.Cancel=$true
        $runnerState.Closing=$true
        $script:cancel=$true
        $status.Text='Остановка и закрытие после текущего шага...'
    } else {$timer.Stop()}
})
$form.Add_FormClosed({$timer.Dispose()})
Add-Log 'Выбери сценарий или отметь собственный набор шагов.'
Add-Log 'Нажми «Запустить». Внешние запросы и чтение содержимого требуют подтверждения.'
Add-Log 'FLOW не меняет файлы, службы, сетевые параметры или автозапуск.'
