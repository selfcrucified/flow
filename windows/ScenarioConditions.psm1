# FLOW. Bounded declarative condition engine; no UI, collectors, script execution or writes.
Import-Module (Join-Path $PSScriptRoot 'ScenarioCore.psm1') -Scope Local -ErrorAction Stop
$factTypes=@{'disk.c.free.percent'='Number';'ram.used.percent'='Number';'cpu.percent'='Number';'vpn.state'='String';'zapret.state'='String'}
function Assert-FlowFields($Object,[string[]]$Fields) {
    if ($Object -isnot [pscustomobject]) {throw 'Ожидается объект JSON.'}
    $names=@($Object.PSObject.Properties.Name)
    if ($names.Count -ne $Fields.Count -or @($names | Where-Object {$_ -cnotin $Fields}).Count -gt 0) {throw 'Неизвестные или отсутствующие поля JSON.'}
}
function Get-FlowValueType($Value) {
    if ($Value -is [bool]) {return 'Boolean'}
    if ($Value -is [string] -and $Value.Length -le 100) {return 'String'}
    if ($Value -is [int] -or $Value -is [long] -or $Value -is [double] -or $Value -is [decimal]) {
        $n=[double]$Value
        if (-not [double]::IsNaN($n) -and -not [double]::IsInfinity($n) -and [Math]::Abs($n) -le 1e12) {return 'Number'}
    }
    throw 'Значение должно быть числом, логическим значением или строкой до 100 символов.'
}
function Get-FlowVariableType([string]$Name,$Types) {
    if ($Name -cnotmatch '^[a-z][a-z0-9._]{1,63}$' -or -not $Types.ContainsKey($Name)) {throw "Неизвестная переменная: $Name"}
    return $Types[$Name]
}
function Read-FlowConditionalDefinition {
    param([object[]]$Catalog,[string]$Json)
    if ([string]::IsNullOrWhiteSpace($Json) -or $Json.Length -gt 16384) {throw 'Недопустимый размер JSON.'}
    $obj=ConvertFrom-Json -InputObject $Json -ErrorAction Stop
    Assert-FlowFields $obj @('Schema','Variables','Steps')
    if (($obj.Schema -isnot [int] -and $obj.Schema -isnot [long]) -or $obj.Schema -ne 2 -or $obj.Variables -isnot [pscustomobject] -or $obj.Steps -isnot [array] -or $obj.Steps.Count -lt 1 -or $obj.Steps.Count -gt 50) {throw 'Неподдерживаемая структура сценария с условиями.'}
    $types=@{}
    foreach ($key in $factTypes.Keys) {$types[$key]=$factTypes[$key]}
    $values=@{}
    $props=@($obj.Variables.PSObject.Properties)
    if ($props.Count -gt 20) {throw 'До 20 пользовательских переменных.'}
    foreach ($prop in $props) {
        if ($prop.Name -cnotmatch '^user\.[a-z][a-z0-9_]{0,31}$') {throw 'Пользовательские переменные должны иметь имена user.name.'}
        $types[$prop.Name]=Get-FlowValueType $prop.Value
        $values[$prop.Name]=$prop.Value
    }
    $nodes=New-Object 'System.Collections.Generic.List[object]'
    $count=0
    foreach ($item in $obj.Steps) {
        if ($item -is [string]) {
            $a=@(ScenarioCore\Resolve-FlowScenario -Catalog $Catalog -Steps @($item))
            $nodes.Add([pscustomobject]@{Kind='Action';Id=$a[0].Id})
            $count++
        } else {
            Assert-FlowFields $item @('Variable','Operator','Value','Then','Else')
            if ($item.Variable -isnot [string] -or $item.Operator -isnot [string] -or $item.Operator -cnotin @('eq','ne','lt','le','gt','ge') -or $item.Then -isnot [array] -or $item.Else -isnot [array]) {throw 'Некорректное условие или ветвь.'}
            $leftType=Get-FlowVariableType $item.Variable $types
            $rightName=$null
            $rightValue=$item.Value
            if ($item.Value -is [pscustomobject]) {
                Assert-FlowFields $item.Value @('Variable')
                if ($item.Value.Variable -isnot [string]) {throw 'Некорректная ссылка на переменную.'}
                $rightName=$item.Value.Variable
                $rightType=Get-FlowVariableType $rightName $types
                $rightValue=$null
            } else {$rightType=Get-FlowValueType $rightValue}
            if ($leftType -ne $rightType -or ($leftType -ne 'Number' -and $item.Operator -cnotin @('eq','ne'))) {throw 'Несовместимые типы или оператор сравнения.'}
            $then=@();$otherwise=@()
            if ($item.Then.Count -gt 0) {$then=@(ScenarioCore\Resolve-FlowScenario -Catalog $Catalog -Steps $item.Then | ForEach-Object Id)}
            if ($item.Else.Count -gt 0) {$otherwise=@(ScenarioCore\Resolve-FlowScenario -Catalog $Catalog -Steps $item.Else | ForEach-Object Id)}
            $count+=$then.Count+$otherwise.Count
            $nodes.Add([pscustomobject]@{Kind='Condition';Variable=$item.Variable;Operator=$item.Operator;Type=$leftType;RightName=$rightName;RightValue=$rightValue;Then=$then;Else=$otherwise})
        }
        if ($count -gt 50) {throw 'До 50 действий суммарно во всех ветвях.'}
    }
    if ($count -lt 1) {throw 'Добавь хотя бы одно действие.'}
    [pscustomobject]@{Nodes=$nodes.ToArray();Values=$values}
}
function Resolve-FlowConditionalScenario {
    param([object[]]$Catalog,[string]$Json,[hashtable]$Facts=@{})
    $def=Read-FlowConditionalDefinition -Catalog $Catalog -Json $Json
    $values=$def.Values
    foreach ($name in $factTypes.Keys) {
        if ($Facts.ContainsKey($name) -and $null -ne $Facts[$name]) {
            if ((Get-FlowValueType $Facts[$name]) -ne $factTypes[$name]) {throw "Некорректный тип измерения: $name"}
            $values[$name]=$Facts[$name]
        }
    }
    $steps=New-Object 'System.Collections.Generic.List[string]'
    $trace=New-Object 'System.Collections.Generic.List[string]'
    foreach ($node in $def.Nodes) {
        if ($node.Kind -eq 'Action') {$steps.Add($node.Id);continue}
        if (-not $values.ContainsKey($node.Variable) -or ($node.RightName -and -not $values.ContainsKey($node.RightName))) {throw "Нет данных для условия: $($node.Variable). Ветвь не выбрана."}
        $left=$values[$node.Variable]
        $right=if ($node.RightName) {$values[$node.RightName]} else {$node.RightValue}
        if ($node.Type -eq 'Number') {$left=[double]$left;$right=[double]$right}
        $matched=switch -CaseSensitive ($node.Operator) {
            'eq' {$left -ceq $right}
            'ne' {$left -cne $right}
            'lt' {$left -lt $right}
            'le' {$left -le $right}
            'gt' {$left -gt $right}
            'ge' {$left -ge $right}
        }
        $branch=if ($matched) {'Then'} else {'Else'}
        $trace.Add("$($node.Variable) ($left) $($node.Operator) $right -> $branch")
        foreach ($id in $node.$branch) {$steps.Add($id)}
    }
    [pscustomobject]@{Steps=$steps.ToArray();Trace=$trace.ToArray()}
}
Export-ModuleMember -Function Read-FlowConditionalDefinition,Resolve-FlowConditionalScenario
