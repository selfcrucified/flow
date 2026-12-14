# Tests of virtual time, duplicate suppression and no side effects.
function New-SimSample([string]$Utc,[string]$FactsJson='{}') {[pscustomobject]@{Utc=$Utc;FactsJson=$FactsJson}}
$interval='{"Schema":1,"Trigger":{"Kind":"Interval","StartUtc":"2026-01-01T10:00:00Z","Minutes":5},"Scenario":{"Schema":1,"Steps":["system.overview","system.disks","system.overview"]}}'
$samples=@(
    (New-SimSample '2026-01-01T09:59:00Z'),
    (New-SimSample '2026-01-01T10:00:00Z'),
    (New-SimSample '2026-01-01T10:01:00Z'),
    (New-SimSample '2026-01-01T10:05:00Z'),
    (New-SimSample '2026-01-01T10:35:00Z')
)
$rows=@(Invoke-FlowAutomationSimulation -Catalog $tasks -RuleJson $interval -Samples $samples)
if (($rows.Status -join ',') -ne 'Waiting,Fired,Waiting,Fired,Fired' -or ($rows[1].Steps -join ',') -ne 'system.overview,system.disks,system.overview') {throw 'Interval, order or missed slots failed.'}
$daily='{"Schema":1,"Trigger":{"Kind":"Daily","StartUtc":"2026-01-01T10:00:00Z"},"Scenario":{"Schema":1,"Steps":["system.overview"]}}'
$rows=@(Invoke-FlowAutomationSimulation -Catalog $tasks -RuleJson $daily -Samples @((New-SimSample '2026-01-01T10:00:00Z'),(New-SimSample '2026-01-02T09:59:00Z'),(New-SimSample '2026-01-02T10:00:00Z')))
if (($rows.Status -join ',') -ne 'Fired,Waiting,Fired') {throw 'Daily UTC schedule failed.'}
$condition='{"Schema":1,"Trigger":{"Kind":"Condition","CooldownMinutes":10},"Scenario":{"Schema":2,"Variables":{},"Steps":[{"Variable":"cpu.percent","Operator":"gt","Value":80,"Then":["security.processes"],"Else":[]}]}}'
$samples=@(
    (New-SimSample '2026-01-01T10:00:00Z' '{"cpu.percent":90}'),
    (New-SimSample '2026-01-01T10:01:00Z' '{}'),
    (New-SimSample '2026-01-01T10:02:00Z' '{"cpu.percent":90}'),
    (New-SimSample '2026-01-01T10:03:00Z' '{"cpu.percent":0}'),
    (New-SimSample '2026-01-01T10:04:00Z' '{"cpu.percent":90}'),
    (New-SimSample '2026-01-01T10:15:00Z' '{"cpu.percent":90}'),
    (New-SimSample '2026-01-01T10:16:00Z' '{"cpu.percent":20}'),
    (New-SimSample '2026-01-01T10:17:00Z' '{"cpu.percent":90}')
)
$rows=@(Invoke-FlowAutomationSimulation -Catalog $tasks -RuleJson $condition -Samples $samples)
if (($rows.Status -join ',') -ne 'Fired,Unavailable,Waiting,Waiting,Suppressed,Waiting,Waiting,Fired' -or $rows[4].Steps.Count -ne 0 -or $rows[7].Steps[0] -ne 'security.processes') {throw 'Condition edge, missing facts or cooldown failed.'}
function Assert-BadSimulation([string]$Rule,[object[]]$Samples) {
    $rejected=$false
    try {[void](Invoke-FlowAutomationSimulation -Catalog $tasks -RuleJson $Rule -Samples $Samples)}catch{$rejected=$true}
    if (-not $rejected) {throw 'Unsafe or malformed simulation accepted.'}
}
Assert-BadSimulation ($interval.Replace('"Minutes":5','"Minutes":0')) @((New-SimSample '2026-01-01T10:00:00Z'))
Assert-BadSimulation ($interval.Replace('system.disks','unknown.id')) @((New-SimSample '2026-01-01T10:00:00Z'))
Assert-BadSimulation ($interval.Replace('"Schema":1','"Schema":1,"Command":"test"')) @((New-SimSample '2026-01-01T10:00:00Z'))
Assert-BadSimulation $interval @((New-SimSample '2026-01-01T10:00:00Z'),(New-SimSample '2026-01-01T10:00:00Z'))
Assert-BadSimulation $interval @((New-SimSample '2026-01-01T10:00:00Z' '{"cpu.percent":101}'))
Assert-BadSimulation $interval @((New-SimSample '2026-01-01T10:00:00+02:00'))
Assert-BadSimulation ($condition.Replace('"Else":[]','"Else":["system.disks"]')) @((New-SimSample '2026-01-01T10:00:00Z'))
# Test a scheduled conditional scenario; unavailable measurements consume the slot.
$conditionalSchedule=$condition.Replace('"Kind":"Condition","CooldownMinutes":10','"Kind":"Interval","StartUtc":"2026-01-01T10:00:00Z","Minutes":5')
$rows=@(Invoke-FlowAutomationSimulation -Catalog $tasks -RuleJson $conditionalSchedule -Samples @((New-SimSample '2026-01-01T10:00:00Z'),(New-SimSample '2026-01-01T10:01:00Z' '{"cpu.percent":99}'),(New-SimSample '2026-01-01T10:05:00Z' '{"cpu.percent":0}')))
if (($rows.Status -join ',') -ne 'Unavailable,Waiting,NoActions') {throw 'Scheduled conditional slot consumption failed.'}
Write-Output 'FLOW automation core passed: interval, daily UTC, no catch-up, edge, cooldown, missing facts, scheduled branches and input validation.'
