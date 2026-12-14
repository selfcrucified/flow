# FLOW. Pure execution planning; never invokes collectors.
Import-Module (Join-Path $PSScriptRoot 'ScenarioCore.psm1') -Scope Local -ErrorAction Stop
function Get-FlowExecutionRequirements {
    param([object[]]$Catalog,[object[]]$Steps)
    $plan=@(ScenarioCore\Resolve-FlowScenario -Catalog $Catalog -Steps $Steps)
    foreach ($a in $plan) {
        if ($a.Capability -cnotin @('LocalRead','Folder','FileContent','ExternalNetwork')) {throw 'Действие не разрешено в режиме чтения.'}
    }
    [pscustomobject]@{
        Steps=@($plan | ForEach-Object Id)
        NeedsNetwork=(@($plan | Where-Object Capability -ceq 'ExternalNetwork').Count -gt 0)
        NeedsContent=(@($plan | Where-Object Capability -ceq 'FileContent').Count -gt 0)
        NeedsFolder=(@($plan | Where-Object RequiresFolder).Count -gt 0)
    }
}
function New-FlowExecutionPlan {
    param([object[]]$Catalog,[object[]]$Steps,[switch]$AllowNetwork,[switch]$AllowFileContent,[switch]$AllowFolder)
    $requirements=Get-FlowExecutionRequirements -Catalog $Catalog -Steps $Steps
    if ($requirements.NeedsNetwork -and -not $AllowNetwork) {throw 'Нет согласия на внешние диагностические запросы.'}
    if ($requirements.NeedsContent -and -not $AllowFileContent) {throw 'Нет согласия на чтение содержимого файлов.'}
    if ($requirements.NeedsFolder -and -not $AllowFolder) {throw 'Не подтверждена папка анализа.'}
    $map=@{}
    for ($i=0;$i -lt $Catalog.Count;$i++) {$map.Add($Catalog[$i].Id,$i)}
    $queue=New-Object 'System.Collections.Generic.List[int]'
    foreach ($id in $requirements.Steps) {
        $index=$map[$id]
        if ($Catalog[$index].Run -isnot [scriptblock]) {throw 'Встроенное действие не имеет обработчика.'}
        $queue.Add([int]$index)
    }
    [pscustomobject]@{Queue=$queue.ToArray();Requirements=$requirements}
}
Export-ModuleMember -Function Get-FlowExecutionRequirements,New-FlowExecutionPlan
