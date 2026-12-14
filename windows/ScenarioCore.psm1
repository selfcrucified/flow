# Pure scenario model. The registry is injected by the trusted application.
function Resolve-FlowScenario {
    param([Parameter(Mandatory=$true)] [object[]]$Catalog,
          [Parameter(Mandatory=$true)] [AllowEmptyCollection()] [object[]]$Steps)
    if ($Steps.Count -lt 1 -or $Steps.Count -gt 50) {throw 'Допустимо от 1 до 50 шагов.'}
    $map=@{}
    foreach ($action in $Catalog) {
        if ($action.Id -isnot [string] -or $action.Id -cnotmatch '^[a-z][a-z0-9.]{1,63}$' -or $map.ContainsKey($action.Id)) {throw 'Некорректный реестр действий.'}
        $map.Add($action.Id,$action)
    }
    # Validate the entire sequence before producing any result.
    $resolved=New-Object 'System.Collections.Generic.List[object]'
    foreach ($step in $Steps) {
        if ($step -isnot [string] -or $step -cnotmatch '^[a-z][a-z0-9.]{1,63}$' -or -not $map.ContainsKey($step)) {throw 'Неизвестный или недопустимый идентификатор действия.'}
        $a=$map[$step]
        $resolved.Add([pscustomobject]@{ Id=$a.Id; Title=$a.Title; Module=$a.Module; Capability=$a.Capability; RequiresFolder=[bool]$a.RequiresFolder })
    }
    $resolved.ToArray()
}
function New-FlowScenarioJson {
    param([object[]]$Catalog,[object[]]$Steps)
    $plan=@(Resolve-FlowScenario -Catalog $Catalog -Steps $Steps)
    [ordered]@{Schema=1;Steps=@($plan | ForEach-Object Id)} | ConvertTo-Json -Depth 3
}
function Read-FlowScenarioJson {
    param([object[]]$Catalog,[string]$Json)
    if ([string]::IsNullOrWhiteSpace($Json) -or $Json.Length -gt 16384) {throw 'Недопустимый размер JSON.'}
    $obj=ConvertFrom-Json -InputObject $Json -ErrorAction Stop
    if ($obj -isnot [pscustomobject] -or $obj.PSObject.Properties.Count -lt 1 -or @($obj.PSObject.Properties.Name).Count -ne 2 -or 'Schema' -cnotin @($obj.PSObject.Properties.Name) -or 'Steps' -cnotin @($obj.PSObject.Properties.Name) -or $obj.Schema -isnot [int] -and $obj.Schema -isnot [long] -or $obj.Schema -ne 1 -or $obj.Steps -isnot [array]) {throw 'Неподдерживаемая структура сценария.'}
    Resolve-FlowScenario -Catalog $Catalog -Steps @($obj.Steps)
}
Export-ModuleMember -Function Resolve-FlowScenario,New-FlowScenarioJson,Read-FlowScenarioJson
