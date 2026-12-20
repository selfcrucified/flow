# FLOW. Opt-in runtime policy and history helpers. No timers, commands or filesystem mutations here.
Import-Module (Join-Path $PSScriptRoot 'ScenarioCore.psm1') -Scope Local -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'ScenarioConditions.psm1') -Scope Local -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'AutomationCore.psm1') -Scope Local -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'ScenarioExecution.psm1') -Scope Local -ErrorAction Stop
function Assert-FlowUnattendedActions([object[]]$Catalog,[object[]]$Steps) {
    $req=ScenarioExecution\Get-FlowExecutionRequirements -Catalog $Catalog -Steps $Steps
    if($req.NeedsContent -or $req.NeedsNetwork -or $req.NeedsFolder){throw 'Фоновое выполнение допускает только встроенные LocalRead-действия, без сетевых запросов, папок и содержимого файлов.'}
    if($req.Steps.Count -gt 12){throw 'До 12 действий в одном фоновом запуске.'}
    $req.Steps
}
function New-FlowLiveRule {
    param([object[]]$Catalog,[string]$Json,[datetimeoffset]$Now=[datetimeoffset]::UtcNow)
    $rule=AutomationCore\Read-FlowAutomationRule -Catalog $Catalog -Json $Json
    $ids=@()
    if($rule.ScenarioSchema -eq 1){$ids=@(ScenarioCore\Read-FlowScenarioJson -Catalog $Catalog -Json $rule.ScenarioJson | ForEach-Object Id)}
    else {
        $definition=ScenarioConditions\Read-FlowConditionalDefinition -Catalog $Catalog -Json $rule.ScenarioJson
        foreach($node in $definition.Nodes){if($node.Kind -eq 'Action'){$ids+=@($node.Id)}else{$ids+=@($node.Then)+@($node.Else)}}
    }
    [void](Assert-FlowUnattendedActions $Catalog $ids)
    $slot=-1L
    if($rule.Anchor -and $Now -ge $rule.Anchor){$slot=[long][Math]::Floor(($Now-$rule.Anchor).TotalMinutes/$rule.Period)}
    [pscustomobject]@{Rule=$rule;LastUtc=$Now;Slot=$slot;Known=$false;WasTrue=$false;LastFire=$null}
}
function Invoke-FlowLiveTick {
    param([object[]]$Catalog,$State,[datetimeoffset]$Now,[hashtable]$Facts,[switch]$Busy)
    $result=[pscustomobject]@{Utc=$Now.ToString('o');Status='Waiting';Steps=@();Reason='Ожидание'}
    if($Now -le $State.LastUtc){$result.Status='Clock';return $result}
    $State.LastUtc=$Now;$r=$State.Rule
    if($r.Kind -ne 'Condition'){
        if($Now -lt $r.Anchor){return $result}
        $slot=[long][Math]::Floor(($Now-$r.Anchor).TotalMinutes/$r.Period)
        if($slot -le $State.Slot){return $result}
        $State.Slot=$slot
    }
    try {
        $steps=if($r.ScenarioSchema -eq 1){@(ScenarioCore\Read-FlowScenarioJson -Catalog $Catalog -Json $r.ScenarioJson | ForEach-Object Id)}
        else {@((ScenarioConditions\Resolve-FlowConditionalScenario -Catalog $Catalog -Json $r.ScenarioJson -Facts $Facts).Steps)}
        $steps=@($steps | Where-Object {$_})
        if($r.Kind -eq 'Condition'){
            $truth=$steps.Count -gt 0
            if(-not $State.Known){$State.Known=$true;$State.WasTrue=$truth;$result.Status='Baseline';return $result}
            if(-not $truth){$State.WasTrue=$false;return $result}
            if($State.WasTrue){return $result}
            $State.WasTrue=$true
            if($State.LastFire -and ($Now-$State.LastFire).TotalMinutes -lt $r.Cooldown){$result.Status='Cooldown';return $result}
        }
        if($steps.Count -eq 0){$result.Status='NoActions';return $result}
        $result.Steps=@(Assert-FlowUnattendedActions $Catalog $steps)
        if($Busy){$result.Status='SkippedBusy';$result.Steps=@();$result.Reason='Занято; без повторного запуска.';return $result}
        $State.LastFire=$Now;$result.Status='Fired';$result.Reason='Локальный сценарий разрешён.'
    } catch {$result.Status='Unavailable';$result.Steps=@();$result.Reason=$_.Exception.Message}
    $result
}
function New-FlowAlertState { @{Counts=@{};Latched=@{};Last=@{}} }
function Get-FlowMetricAlerts($State,[hashtable]$Facts,[datetimeoffset]$Now) {
    $rules=@(
        @{Key='cpu.percent';Threshold=90;Reset=80;High=$true;Title='CPU ≥ 90%'},
        @{Key='ram.used.percent';Threshold=90;Reset=85;High=$true;Title='ОЗУ ≥ 90%'},
        @{Key='disk.c.free.percent';Threshold=10;Reset=12;High=$false;Title='C: свободно ≤ 10%'}
    )
    foreach($r in $rules){
        $k=$r.Key
        if(-not $Facts.ContainsKey($k) -or $null -eq $Facts[$k]){$State.Counts[$k]=0;continue}
        $v=[double]$Facts[$k]
        $bad=if($r.High){$v -ge $r.Threshold}else{$v -le $r.Threshold}
        $clear=if($r.High){$v -lt $r.Reset}else{$v -gt $r.Reset}
        if($clear){$State.Latched[$k]=$false}
        if(-not $bad){$State.Counts[$k]=0;continue}
        $State.Counts[$k]=[Math]::Min(3,1+[int]$State.Counts[$k])
        if($State.Counts[$k] -ge 3 -and -not $State.Latched[$k]){
            $State.Latched[$k]=$true
            if(-not $State.Last.ContainsKey($k) -or ($Now-$State.Last[$k]).TotalMinutes -ge 15){
                $State.Last[$k]=$Now
                [pscustomobject]@{Key=$k;Text=$r.Title;Value=$v}
            }
        }
    }
}
function ConvertTo-FlowHistorySample([datetimeoffset]$Now,[hashtable]$Facts) {
    $v=[ordered]@{Utc=$Now.ToUniversalTime().ToString('o')}
    foreach($k in @('cpu.percent','ram.used.percent','disk.c.free.percent')){
        $name=switch($k){'cpu.percent'{'Cpu'};'ram.used.percent'{'Ram'};'disk.c.free.percent'{'FreeC'}}
        $v[$name]=$null
        if($Facts.ContainsKey($k) -and $null -ne $Facts[$k]){
            $n=[double]$Facts[$k]
            if(-not [double]::IsNaN($n) -and -not [double]::IsInfinity($n) -and $n -ge 0 -and $n -le 100){$v[$name]=[Math]::Round($n,2)}
        }
    }
    [pscustomobject]$v
}
function Test-FlowHistorySample($Row) {
    try {
        if($Row -isnot [pscustomobject] -or @($Row.PSObject.Properties.Name).Count -ne 4 -or @($Row.PSObject.Properties.Name | Where-Object {$_ -cnotin @('Utc','Cpu','Ram','FreeC')}).Count){return $false}
        $d=[datetimeoffset]::MinValue
        if($Row.Utc -isnot [string] -or -not [datetimeoffset]::TryParse($Row.Utc,[ref]$d)){return $false}
        foreach($k in @('Cpu','Ram','FreeC')){if($null -ne $Row.$k){if($Row.$k -isnot [ValueType] -or $Row.$k -is [bool] -or $Row.$k -is [datetime]){return $false};$n=[double]$Row.$k;if([double]::IsNaN($n) -or [double]::IsInfinity($n) -or $n -lt 0 -or $n -gt 100){return $false}}}
        return $true
    } catch {return $false}
}
function Get-FlowHistorySummary([object[]]$Rows,[datetimeoffset]$From,[datetimeoffset]$Until) {
    $selected=@($Rows | Where-Object {(Test-FlowHistorySample $_) -and [datetimeoffset]$_.Utc -ge $From -and [datetimeoffset]$_.Utc -lt $Until})
    foreach($k in @('Cpu','Ram','FreeC')){
        $values=@($selected | ForEach-Object {if($null -ne $_.$k){[double]$_.$k}})
        $stat=if($values.Count){$values | Measure-Object -Average -Minimum -Maximum}else{$null}
        [pscustomobject]@{Metric=$k;Count=$values.Count;Average=if($stat){[Math]::Round($stat.Average,2)}else{$null};Min=if($stat){$stat.Minimum}else{$null};Max=if($stat){$stat.Maximum}else{$null}}
    }
}
Export-ModuleMember -Function New-FlowLiveRule,Invoke-FlowLiveTick,New-FlowAlertState,Get-FlowMetricAlerts,ConvertTo-FlowHistorySample,Test-FlowHistorySample,Get-FlowHistorySummary
