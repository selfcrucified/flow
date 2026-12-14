# Tests of pure conditional evaluation; no actual collectors.
$json='{"Schema":2,"Variables":{"user.limit":10},"Steps":["system.overview",{"Variable":"disk.c.free.percent","Operator":"lt","Value":{"Variable":"user.limit"},"Then":["files.overview","files.overview"],"Else":["system.disks"]}]}'
$low=Resolve-FlowConditionalScenario -Catalog $tasks -Json $json -Facts @{'disk.c.free.percent'=5}
$high=Resolve-FlowConditionalScenario -Catalog $tasks -Json $json -Facts @{'disk.c.free.percent'=10}
if (($low.Steps -join ',') -cne 'system.overview,files.overview,files.overview' -or ($high.Steps -join ',') -cne 'system.overview,system.disks' -or $low.Trace[0] -notmatch 'Then$' -or $high.Trace[0] -notmatch 'Else$') {throw 'Conditional branch, order or repeat failed.'}
$bool='{"Schema":2,"Variables":{"user.enabled":false},"Steps":[{"Variable":"user.enabled","Operator":"eq","Value":false,"Then":["network.routes"],"Else":[]}]}'
if ((Resolve-FlowConditionalScenario -Catalog $tasks -Json $bool).Steps[0] -ne 'network.routes') {throw 'False boolean was lost.'}
$empty=$bool.Replace('"Value":false','"Value":true')
if (@((Resolve-FlowConditionalScenario -Catalog $tasks -Json $empty).Steps).Count -ne 0) {throw 'Empty branch was not preserved.'}
$vpn='{"Schema":2,"Variables":{},"Steps":[{"Variable":"vpn.state","Operator":"eq","Value":"Running","Then":["network.routes"],"Else":["network.vpn"]}]}'
if ((Resolve-FlowConditionalScenario -Catalog $tasks -Json $vpn -Facts @{'vpn.state'='Running'}).Steps[0] -ne 'network.routes') {throw 'String condition failed.'}
function Assert-FlowConditionRejected([string]$InputJson,[hashtable]$Facts=@{}) {
    $rejected=$false
    try {[void](Resolve-FlowConditionalScenario -Catalog $tasks -Json $InputJson -Facts $Facts)} catch {$rejected=$true}
    if (-not $rejected) {throw 'Invalid conditional scenario accepted.'}
}
Assert-FlowConditionRejected $json
Assert-FlowConditionRejected $json @{'disk.c.free.percent'='5'}
Assert-FlowConditionRejected ($json.Replace('system.disks','unknown.id')) @{'disk.c.free.percent'=5}
Assert-FlowConditionRejected ($json.Replace('"user.limit":10','"user.limit":"10"')) @{'disk.c.free.percent'=5}
Assert-FlowConditionRejected ($json.Replace('"user.limit":10','"disk.c.free.percent":10')) @{'disk.c.free.percent'=5}
Assert-FlowConditionRejected ($json.Replace('"Operator":"lt"','"Operator":"exec"')) @{'disk.c.free.percent'=5}
Assert-FlowConditionRejected ($json.Replace('"disk.c.free.percent"','"DISK.C.FREE.PERCENT"')) @{'disk.c.free.percent'=5}
Assert-FlowConditionRejected ($json.Replace('"Schema":2','"Schema":2,"Command":"x"')) @{'disk.c.free.percent'=5}
$tooMany=[ordered]@{Schema=2;Variables=[pscustomobject]@{};Steps=@([pscustomobject]@{Variable='cpu.percent';Operator='gt';Value=20;Then=@('system.overview')*30;Else=@('system.disks')*21})} | ConvertTo-Json -Depth 6
Assert-FlowConditionRejected $tooMany @{'cpu.percent'=30}
Write-Output 'FLOW conditions passed: typed comparisons, user variables, both branches, missing facts, no-op, invalid inactive branch and action limit.'
