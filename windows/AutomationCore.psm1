# FLOW. Pure automation simulator. No clocks, timers, collectors, commands or filesystem writes.
Import-Module (Join-Path $PSScriptRoot 'ScenarioCore.psm1') -Scope Local -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'ScenarioConditions.psm1') -Scope Local -ErrorAction Stop
function Assert-FlowTriggerFields($Object,[string[]]$Fields) {
    if ($Object -isnot [pscustomobject]) {throw 'Ожидается объект JSON.'}
    $names=@($Object.PSObject.Properties.Name)
    if ($names.Count -ne $Fields.Count -or @($names | Where-Object {$_ -cnotin $Fields}).Count -gt 0) {throw 'Неизвестные или отсутствующие поля автоматизации.'}
}
function Read-FlowUtc([string]$Text) {
    $value=[datetimeoffset]::MinValue
    if ($Text -cnotmatch '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$' -or -not [datetimeoffset]::TryParseExact($Text,"yyyy-MM-dd'T'HH:mm:ss'Z'",[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::AssumeUniversal,[ref]$value)) {throw 'Время: YYYY-MM-DDTHH:mm:ssZ (UTC).'}
    return $value.ToUniversalTime()
}
function Test-FlowTriggerInteger($Value,[int]$Min,[int]$Max) {
    return (($Value -is [int] -or $Value -is [long]) -and $Value -ge $Min -and $Value -le $Max)
}
function Read-FlowAutomationRule {
    param([object[]]$Catalog,[string]$Json)
    if ([string]::IsNullOrWhiteSpace($Json) -or $Json.Length -gt 20000) {throw 'Недопустимый размер правила.'}
    $obj=ConvertFrom-Json -InputObject $Json -ErrorAction Stop
    Assert-FlowTriggerFields $obj @('Schema','Trigger','Scenario')
    if (-not (Test-FlowTriggerInteger $obj.Schema 1 1) -or $obj.Scenario -isnot [pscustomobject] -or $obj.Trigger -isnot [pscustomobject]) {throw 'Неподдерживаемый формат автоматизации.'}
    $t=$obj.Trigger
    if ($t.Kind -isnot [string]) {throw 'Некорректный вид триггера.'}
    $scenarioJson=ConvertTo-Json -InputObject $obj.Scenario -Depth 10 -Compress
    $schema=$obj.Scenario.Schema
    if ($schema -eq 1) {[void](ScenarioCore\Read-FlowScenarioJson -Catalog $Catalog -Json $scenarioJson)}
    elseif ($schema -eq 2) {[void](ScenarioConditions\Read-FlowConditionalDefinition -Catalog $Catalog -Json $scenarioJson)}
    else {throw 'Неизвестный формат сценария.'}
    $anchor=$null;$period=0;$cooldown=0
    switch -CaseSensitive ($t.Kind) {
        'Interval' {
            Assert-FlowTriggerFields $t @('Kind','StartUtc','Minutes')
            if ($t.StartUtc -isnot [string] -or -not (Test-FlowTriggerInteger $t.Minutes 1 1440)) {throw 'Интервал: 1–1440 минут.'}
            $anchor=Read-FlowUtc $t.StartUtc;$period=[int]$t.Minutes
        }
        'Daily' {
            Assert-FlowTriggerFields $t @('Kind','StartUtc')
            if ($t.StartUtc -isnot [string]) {throw 'Укажи начало расписания в UTC.'}
            $anchor=Read-FlowUtc $t.StartUtc;$period=1440
        }
        'Condition' {
            Assert-FlowTriggerFields $t @('Kind','CooldownMinutes')
            if (-not (Test-FlowTriggerInteger $t.CooldownMinutes 0 1440)) {throw 'Пауза: 0–1440 минут.'}
            if ($schema -ne 2 -or $obj.Scenario.Steps.Count -ne 1 -or $obj.Scenario.Steps[0] -isnot [pscustomobject] -or @($obj.Scenario.Steps[0].Else).Count -ne 0 -or @($obj.Scenario.Steps[0].Then).Count -lt 1) {throw 'Триггер состояния: одно условие, непустая Then, пустая Else.'}
            $cooldown=[int]$t.CooldownMinutes
        }
        default {throw 'Неизвестный вид триггера.'}
    }
    [pscustomobject]@{Kind=$t.Kind;Anchor=$anchor;Period=$period;Cooldown=$cooldown;ScenarioJson=$scenarioJson;ScenarioSchema=$schema}
}
function Read-FlowSimulationFacts([string]$Json) {
    if ([string]::IsNullOrWhiteSpace($Json) -or $Json.Length -gt 4096) {throw 'Некорректный размер показателей.'}
    $obj=ConvertFrom-Json -InputObject $Json -ErrorAction Stop
    if ($obj -isnot [pscustomobject]) {throw 'Показатели должны быть объектом JSON.'}
    $facts=@{}
    foreach ($p in $obj.PSObject.Properties) {
        if ($p.Name -cnotin @('disk.c.free.percent','ram.used.percent','cpu.percent','vpn.state','zapret.state')) {throw 'Неизвестный показатель.'}
        if ($null -eq $p.Value) {continue}
        if ($p.Name.EndsWith('.percent')) {
            if ($p.Value -isnot [int] -and $p.Value -isnot [long] -and $p.Value -isnot [double] -and $p.Value -isnot [decimal]) {throw 'Процент должен быть числом.'}
            $n=[double]$p.Value
            if ([double]::IsNaN($n) -or [double]::IsInfinity($n) -or $n -lt 0 -or $n -gt 100) {throw 'Процент: 0–100.'}
            $facts[$p.Name]=$n
        } else {
            if ($p.Value -isnot [string] -or $p.Value -cnotin @('Running','NotRunning','NotDetected','Stopped','StartPending','StopPending','ContinuePending','PausePending','Paused')) {throw 'Неизвестное состояние службы.'}
            $facts[$p.Name]=$p.Value
        }
    }
    return $facts
}
function Invoke-FlowAutomationSimulation {
    param([object[]]$Catalog,[string]$RuleJson,[object[]]$Samples)
    $rule=Read-FlowAutomationRule -Catalog $Catalog -Json $RuleJson
    if ($Samples.Count -gt 288) {throw 'До 288 отсчётов за симуляцию.'}
    $previous=$null;$slot=-1L;$wasTrue=$false;$lastFire=$null
    $journal=New-Object 'System.Collections.Generic.List[object]'
    foreach ($sample in $Samples) {
        Assert-FlowTriggerFields $sample @('Utc','FactsJson')
        if ($sample.Utc -isnot [string] -or $sample.FactsJson -isnot [string]) {throw 'Некорректный отсчёт.'}
        $now=Read-FlowUtc $sample.Utc
        if ($null -ne $previous -and $now -le $previous) {throw 'Время отсчётов должно строго возрастать.'}
        $previous=$now
        $facts=Read-FlowSimulationFacts $sample.FactsJson
        $status='Waiting';$reason='Ожидание расписания.';$selected=@()
        $evaluate=$false
        if ($rule.Kind -eq 'Condition') {$evaluate=$true}
        elseif ($now -ge $rule.Anchor) {
            $current=[long][Math]::Floor(($now-$rule.Anchor).TotalMinutes/$rule.Period)
            if ($current -gt $slot) {
                $slot=$current
                $evaluate=$true
                $reason='Последний наступивший интервал; пропущенные интервалы не воспроизводятся.'
            } else {$reason='Этот интервал уже обработан.'}
        }
        if ($evaluate) {
            try {
                if ($rule.ScenarioSchema -eq 1) {
                    $selected=@(ScenarioCore\Read-FlowScenarioJson -Catalog $Catalog -Json $rule.ScenarioJson | ForEach-Object Id)
                } else {
                    $selected=@((ScenarioConditions\Resolve-FlowConditionalScenario -Catalog $Catalog -Json $rule.ScenarioJson -Facts $facts).Steps)
                }
                if ($rule.Kind -eq 'Condition') {
                    if ($selected.Count -eq 0) {$wasTrue=$false;$reason='Условие ложно; триггер снова готов.'}
                    elseif ($wasTrue) {$reason='Условие остаётся истинным; повтор подавлен.';$selected=@()}
                    else {
                        $wasTrue=$true
                        if ($null -ne $lastFire -and ($now-$lastFire).TotalMinutes -lt $rule.Cooldown) {
                            $status='Suppressed';$reason='Пауза между срабатываниями; переход пропущен.';$selected=@()
                        } else {$status='Fired';$reason='Переход в истинное состояние.';$lastFire=$now}
                    }
                } elseif ($selected.Count -gt 0) {$status='Fired';$lastFire=$now}
                else {$status='NoActions';$reason='Выбранная ветвь пуста.'}
            } catch {
                $status='Unavailable';$reason=$_.Exception.Message;$selected=@()
                # Missing measurements do not rearm the edge and do not replay a time slot.
            }
        }
        $journal.Add([pscustomobject]@{Utc=$sample.Utc;Status=$status;Reason=$reason;Steps=$selected})
    }
    $journal.ToArray()
}
Export-ModuleMember -Function Read-FlowAutomationRule,Read-FlowSimulationFacts,Invoke-FlowAutomationSimulation
