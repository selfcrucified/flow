# Integration test for the shared runner: actual local diagnostics, order, repeat and cancellation.
$testState=@{Phase=0;SawWorker=$false;Error=$null;Passed=$false;Deadline=[DateTime]::UtcNow.AddSeconds(60)}
$watch=New-Object Windows.Forms.Timer
$watch.Interval=100
$form.Add_Shown({
    try {
        $rejected=$false
        try {Start-FlowDiagnosticRun -Steps @('system.overview','unknown.id') -Scenario 'Rejected'} catch {$rejected=$true}
        if (-not $rejected -or $script:busy -or $script:runHistory.Count -ne 0) {throw 'Invalid sequence changed execution state.'}
        Start-FlowDiagnosticRun -Steps @('system.apps','system.overview','system.apps') -Scenario 'Ordered test'
        if (-not $script:busy -or ($script:queue -join ',') -ne '3,0,3') {throw 'Ordered execution did not start.'}
        $watch.Start()
    } catch {$testState.Error=$_.Exception.Message;$form.Close()}
})
$watch.Add_Tick({
    try {
        if ([DateTime]::UtcNow -gt $testState.Deadline) {throw 'Scenario execution timed out.'}
        if ($script:busy) {
            if ($runnerState.Worker -and $runnerState.Worker.Pending) {
                $testState.SawWorker=$true
                if ($testState.Phase -eq 2) {
                    $stop.PerformClick()
                    $testState.Phase=3
                }
            }
            return
        }
        if ($testState.Phase -eq 0) {
            if (-not $testState.SawWorker -or $runnerState.Worker) {throw 'Worker polling or disposal failed.'}
            if ($script:failed -ne 0 -or $script:position -ne 3 -or $script:runHistory.Count -ne 1) {throw 'Ordered execution failed.'}
            if ($output.Text -notmatch '(?s)\[1/3\] Память по приложениям.*\[2/3\] Система и память.*\[3/3\] Память по приложениям') {throw 'Report ordering failed.'}
            if ($script:runHistory[0].Scenario -ne 'Ordered test' -or $script:runHistory[0].Steps -ne 3) {throw 'Scenario history missing.'}
            $testState.Phase=1
            Start-FlowDiagnosticRun -Steps @('system.overview','system.disks') -Scenario 'Cancel test'
            $stop.PerformClick()
            return
        }
        if ($testState.Phase -eq 1) {
            if ($script:position -ne 0 -or $script:runHistory.Count -ne 2 -or $script:runHistory[1].Result -ne 'Остановлено между шагами') {throw 'Cancellation before first step failed.'}
            $testState.Phase=2
            Start-FlowDiagnosticRun -Steps @('system.overview','system.disks') -Scenario 'Cancel during step'
            return
        }
        if ($testState.Phase -ne 3 -or $script:position -ne 1 -or $script:runHistory.Count -ne 3 -or $script:runHistory[2].Result -ne 'Остановлено между шагами' -or $runnerState.Worker) {throw 'Cancellation during background step failed.'}
        $testState.Passed=$true
        $form.Close()
    } catch {$testState.Error=$_.Exception.Message;$form.Close()}
})
try {
    [void]$form.ShowDialog()
    if ($testState.Error) {throw $testState.Error}
    if (-not $testState.Passed) {throw 'Scenario runner test did not complete.'}
    Write-Output 'FLOW scenario execution passed: background collectors, order, repeats, history, rejection, cancellation before and during steps.'
} finally {$watch.Stop();$watch.Dispose();$form.Dispose()}
