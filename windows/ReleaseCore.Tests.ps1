# Pure runtime tests: baseline, skip-busy, all branches, alerts and missing values.
$at=[datetimeoffset]'2026-01-01T10:00:00Z'
$rule='{"Schema":1,"Trigger":{"Kind":"Interval","StartUtc":"2026-01-01T10:00:00Z","Minutes":5},"Scenario":{"Schema":1,"Steps":["system.overview","system.disks"]}}'
$r=New-FlowLiveRule -Catalog $tasks -Json $rule -Now $at
if((Invoke-FlowLiveTick $tasks $r ($at.AddMinutes(1)) @{}).Status -ne 'Waiting'){throw 'Current slot replayed.'}
if((Invoke-FlowLiveTick $tasks $r ($at.AddMinutes(5)) @{} -Busy).Status -ne 'SkippedBusy'){throw 'Busy slot not skipped.'}
if((Invoke-FlowLiveTick $tasks $r ($at.AddMinutes(6)) @{}).Status -ne 'Waiting'){throw 'Busy slot replayed.'}
if((Invoke-FlowLiveTick $tasks $r ($at.AddMinutes(30)) @{}).Status -ne 'Fired'){throw 'Latest slot failed.'}
$condition='{"Schema":1,"Trigger":{"Kind":"Condition","CooldownMinutes":10},"Scenario":{"Schema":2,"Variables":{},"Steps":[{"Variable":"cpu.percent","Operator":"gt","Value":80,"Then":["system.overview"],"Else":[]}]}}'
$r=New-FlowLiveRule $tasks $condition $at
if((Invoke-FlowLiveTick $tasks $r ($at.AddMinutes(1)) @{'cpu.percent'=90}).Status -ne 'Baseline'){throw 'Condition initial baseline failed.'}
if((Invoke-FlowLiveTick $tasks $r ($at.AddMinutes(2)) @{}).Status -ne 'Unavailable'){throw 'Missing fact accepted.'}
if((Invoke-FlowLiveTick $tasks $r ($at.AddMinutes(3)) @{'cpu.percent'=90}).Status -ne 'Waiting'){throw 'Missing fact rearmed edge.'}
[void](Invoke-FlowLiveTick $tasks $r ($at.AddMinutes(4)) @{'cpu.percent'=10})
if((Invoke-FlowLiveTick $tasks $r ($at.AddMinutes(5)) @{'cpu.percent'=90}).Status -ne 'Fired'){throw 'Rising edge failed.'}
foreach($bad in @($rule.Replace('system.disks','network.connectivity'),$condition.Replace('system.overview','files.duplicates'))){
    $rejected=$false;try{[void](New-FlowLiveRule $tasks $bad $at)}catch{$rejected=$true}
    if(-not $rejected){throw 'Unsafe unattended action accepted.'}
}
$alerts=New-FlowAlertState
foreach($i in 1..3){$a=@(Get-FlowMetricAlerts $alerts @{'cpu.percent'=95} ($at.AddMinutes($i)));if($a.Count -ne [int]($i -eq 3)){throw 'Alert streak failed.'}}
if(@(Get-FlowMetricAlerts $alerts @{'cpu.percent'=95} ($at.AddMinutes(5))).Count){throw 'Duplicate alert.'}
$sample=ConvertTo-FlowHistorySample $at @{'cpu.percent'=0;'ram.used.percent'=55}
if(-not (Test-FlowHistorySample $sample) -or $null -ne $sample.FreeC){throw 'Missing values not retained.'}
$summary=@(Get-FlowHistorySummary @($sample) ($at.AddMinutes(-1)) ($at.AddMinutes(1)))
if($summary[0].Average -ne 0 -or $summary[2].Count -ne 0 -or $null -ne $summary[2].Average){throw 'History summary failed.'}
Write-Output 'FLOW live runtime policy, history and alert tests passed.'

# Accelerated long-running rule simulation with bounded state and monotonic clock.
$long=New-FlowLiveRule $tasks $rule $at
$fired=0
foreach($i in 1..10000){
    $v=Invoke-FlowLiveTick $tasks $long ($at.AddMinutes($i)) @{}
    if($v.Status -eq 'Fired'){$fired++}
}
if($fired -ne 2000){throw 'Accelerated 10,000-tick schedule test failed.'}
Write-Output 'FLOW 10,000 virtual schedule ticks passed.'
