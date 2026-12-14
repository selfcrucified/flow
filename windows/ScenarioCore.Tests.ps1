# Runs independently of Windows Forms and diagnostic collectors.
$expected=@('system.overview','system.disks','system.processes','system.apps','network.routes','network.vpn','network.connectivity','files.overview','files.sort','files.duplicates','system.events','hardware.inventory','security.startup','security.processes','network.sockets')
if (($tasks.Id -join ',') -cne ($expected -join ',')) {throw 'Catalog order or stable IDs changed.'}
foreach ($p in $flowPresets) {if (@(Resolve-FlowScenario -Catalog $tasks -Steps $p.Steps).Count -ne $p.Steps.Count) {throw 'Preset validation failed.'}}
$steps=@('files.duplicates','system.overview','files.duplicates')
$json=New-FlowScenarioJson -Catalog $tasks -Steps $steps
$roundtrip=@(Read-FlowScenarioJson -Catalog $tasks -Json $json)
if (($roundtrip.Id -join ',') -cne ($steps -join ',') -or -not $roundtrip[0].RequiresFolder -or $roundtrip[0].Capability -ne 'FileContent' -or $roundtrip[0].PSObject.Properties.Name -contains 'Run') {throw 'Scenario roundtrip failed.'}
foreach ($bad in @('{"Schema":1,"Steps":["not.registered"]}','{"Schema":1,"Steps":["system.overview"],"Command":"test"}','{"Schema":1,"Steps":[]}','{"Schema":2,"Steps":["system.overview"]}','{"Schema":1,"Steps":[42]}','{"Schema":1,"Steps":"system.overview"}','{"Schema":1,"Steps":["SYSTEM.OVERVIEW"]}')) {
    $rejected=$false
    try { [void](Read-FlowScenarioJson -Catalog $tasks -Json $bad) } catch {$rejected=$true}
    if (-not $rejected) {throw "Invalid scenario accepted: $bad"}
}
$rejected=$false
try {[void](Resolve-FlowScenario -Catalog $tasks -Steps (@('system.overview')*51))}catch{$rejected=$true}
if (-not $rejected) {throw 'Scenario length limit failed.'}
Write-Output 'FLOW core tests passed: stable IDs, presets, ordering, JSON roundtrip, metadata-only plans, rejection of unknown actions and invalid input.'
