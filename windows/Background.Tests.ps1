# Exercise the real read-only worker, sampler, persistence, hide/restore and shutdown.
$s=$script:FlowBackground
$s.Store=Join-Path ([IO.Path]::GetTempPath()) ('flow-history-test-'+[guid]::NewGuid().ToString('N'))
$testState=@{Error=$null;Phase=0;Passed=$false;Deadline=[datetimeoffset]::UtcNow.AddSeconds(90)}
$testTimer=New-Object Windows.Forms.Timer;$testTimer.Interval=250
$testTimer.Add_Tick({
    try{
        if([datetimeoffset]::UtcNow -gt $testState.Deadline){throw 'Background test timeout.'}
        if($testState.Phase -eq 0){
            if($s.Enabled -or $s.Tray.Visible -or [IO.Directory]::Exists($s.Store)){throw 'Background started without consent.'}
            Start-FlowBackground $true
            Start-FlowLiveRun @('system.disks')
            $form.WindowState='Minimized'
            $testState.Phase=1
        }elseif($testState.Phase -eq 1 -and -not $s.LiveWorker -and $s.Rows.Count -ge 1){
            if($s.LastReport -notmatch '###' -or ($s.Journal -join $NL) -notmatch 'завершён'){throw 'Real worker did not report.'}
            if($form.Visible){throw 'Minimize did not hide the main form.'}
            Show-FlowMainWindow
            Stop-FlowBackground
            $testState.Phase=2
        }elseif($testState.Phase -eq 2 -and -not $s.SamplePending -and -not $s.LiveWorker){
            if(-not $form.Visible -or $s.Tray.Visible -or -not [IO.Directory]::Exists($s.Store)){throw 'Tray restore or persistence failed.'}
            $s.Rows.Clear()
            if(@(Read-FlowHistoryRows).Count -lt 1){throw 'Persisted sample cannot be read.'}
            $testState.Passed=$true;$testTimer.Stop();$form.Close()
        }
    }catch{$testState.Error=$_.Exception.Message;$testTimer.Stop();$form.Close()}
})
$form.Add_Shown({$testTimer.Start()})
try {
    [Windows.Forms.Application]::Run($form)
    if($testState.Error){throw $testState.Error}
    if(-not $testState.Passed){throw 'Background test incomplete.'}
    Write-Output 'FLOW background tests passed: opt-in, real local worker, sampled history, persistence, tray, close.'
}finally{
    $testTimer.Stop();$testTimer.Dispose();$form.Dispose()
    if([IO.Directory]::Exists($s.Store)){foreach($f in [IO.Directory]::GetFiles($s.Store,'history-*.json')){[IO.File]::Delete($f)};[IO.Directory]::Delete($s.Store)}
}
