# No Windows Forms, no collectors. All tests are execution preflight only.
function Assert-FlowPlanRejected([object[]]$Steps,[hashtable]$Grants=@{},[object[]]$Catalog=$tasks) {
    $rejected=$false
    try {[void](New-FlowExecutionPlan -Catalog $Catalog -Steps $Steps @Grants)} catch {$rejected=$true}
    if (-not $rejected) {throw "Unsafe plan accepted: $($Steps -join ',')"}
}
$ordered=@('system.apps','system.overview','system.apps')
$plan=New-FlowExecutionPlan -Catalog $tasks -Steps $ordered
if (($plan.Queue -join ',') -ne '3,0,3') {throw 'Execution ordering/repeat failed.'}
$all=@('network.connectivity','files.duplicates','security.processes')
$req=Get-FlowExecutionRequirements -Catalog $tasks -Steps $all
if (-not $req.NeedsNetwork -or -not $req.NeedsContent -or -not $req.NeedsFolder) {throw 'Requirements failed.'}
Assert-FlowPlanRejected $all @{AllowNetwork=$true;AllowFileContent=$true}
Assert-FlowPlanRejected $all @{AllowNetwork=$true;AllowFolder=$true}
Assert-FlowPlanRejected $all @{AllowFileContent=$true;AllowFolder=$true}
Assert-FlowPlanRejected @('system.overview','unknown.id')
Assert-FlowPlanRejected @('files.overview')
Assert-FlowPlanRejected @('security.processes')
$allowed=New-FlowExecutionPlan -Catalog $tasks -Steps $all -AllowNetwork -AllowFileContent -AllowFolder
if (($allowed.Queue -join ',') -ne '6,9,13') {throw 'Granted plan failed.'}
$unsafe=@([pscustomobject]@{Id='test.write';Title='test';Module='test';Capability='SystemWrite';RequiresFolder=$false;Run={throw 'must not run'}})
Assert-FlowPlanRejected @('test.write') @{AllowNetwork=$true;AllowFileContent=$true;AllowFolder=$true} $unsafe
$invalid=@([pscustomobject]@{Id='test.missing';Title='test';Module='test';Capability='LocalRead';RequiresFolder=$false;Run='not a scriptblock'})
Assert-FlowPlanRejected @('test.missing') @{} $invalid
Write-Output 'FLOW execution preflight passed: order, repeats, grants, unknown actions, blocked capabilities and missing handler.'
