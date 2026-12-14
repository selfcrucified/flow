# FLOW. Explicit local scenario library. No execution, no automatic writes or deletion.
Import-Module (Join-Path $PSScriptRoot 'LocalStore.psm1') -Scope Local -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'ScenarioCore.psm1') -Scope Local -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'ScenarioConditions.psm1') -Scope Local -ErrorAction Stop
function Test-FlowLibraryDocument([object[]]$Catalog,[string]$Json) {
    if ([string]::IsNullOrWhiteSpace($Json) -or $Json.Length -gt 16384) {throw 'Недопустимый размер сценария.'}
    $obj=ConvertFrom-Json -InputObject $Json -ErrorAction Stop
    if ($obj.Schema -eq 1) {[void](ScenarioCore\Read-FlowScenarioJson -Catalog $Catalog -Json $Json);return 1}
    if ($obj.Schema -eq 2) {[void](ScenarioConditions\Read-FlowConditionalDefinition -Catalog $Catalog -Json $Json);return 2}
    throw 'Неизвестный формат сценария.'
}
function New-FlowLibraryEntry([object[]]$Catalog,[string]$Name,[string]$Category,[string]$Json) {
    $Name=$Name.Trim();$Category=$Category.Trim()
    if (-not $Name -or $Name.Length -gt 80 -or -not $Category -or $Category.Length -gt 40 -or ($Name+$Category) -match '[\x00-\x1f\x7f]') {throw 'Название: 1–80 символов; категория: 1–40, без управляющих символов.'}
    $schema=Test-FlowLibraryDocument $Catalog $Json
    [pscustomobject]@{LibrarySchema=1;Id=[guid]::NewGuid().ToString('N');Utc=[datetime]::UtcNow.ToString('o');Name=$Name;Category=$Category;ScenarioSchema=$schema;Json=$Json}
}
function Save-FlowLibraryEntry {
    param([object[]]$Catalog,[string]$Directory,[string]$Name,[string]$Category,[string]$Json)
    $entry=New-FlowLibraryEntry $Catalog $Name $Category $Json
    $dir=LocalStore\Assert-FlowLocalStore $Directory
    if ([IO.Directory]::Exists($dir) -and @(Get-ChildItem -LiteralPath $dir -File -Filter 'scenario-*.json' -Force -ErrorAction Stop | Select-Object -First 500).Count -ge 500) {throw 'Лимит 500 записей. Архивируй старые вручную.'}
    $name='scenario-'+$entry.Id+'.json'
    [void](LocalStore\Write-FlowRecordText -Directory $dir -Name $name -Text ($entry | ConvertTo-Json -Depth 3 -Compress) -MaxBytes 131072)
    $entry
}
function Read-FlowLibrary {
    param([object[]]$Catalog,[string]$Directory)
    $dir=LocalStore\Assert-FlowLocalStore $Directory
    if (-not [IO.Directory]::Exists($dir)) {return}
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -File -Filter 'scenario-*.json' -Force -ErrorAction Stop | Select-Object -First 500)) {
        try {
            if ($f.Name -cnotmatch '^scenario-[a-f0-9]{32}\.json$' -or $f.Length -gt 131072 -or ([int]$f.Attributes -band 0x441400) -ne 0) {continue}
            $entry=(LocalStore\Read-FlowRecordText -Directory $dir -Name $f.Name -MaxBytes 131072) | ConvertFrom-Json -ErrorAction Stop
            $names=@($entry.PSObject.Properties.Name)
            if ($entry -isnot [pscustomobject] -or $names.Count -ne 7 -or @($names | Where-Object {$_ -cnotin @('LibrarySchema','Id','Utc','Name','Category','ScenarioSchema','Json')}).Count -gt 0 -or $entry.LibrarySchema -ne 1 -or $entry.Id -isnot [string] -or $f.Name -cne ('scenario-'+$entry.Id+'.json') -or $entry.Utc -isnot [string] -or $entry.Name -isnot [string] -or $entry.Category -isnot [string] -or $entry.Json -isnot [string]) {continue}
            $stamp=[datetimeoffset]::MinValue
            if (-not [datetimeoffset]::TryParse($entry.Utc,[ref]$stamp)) {continue}
            $checked=New-FlowLibraryEntry $Catalog $entry.Name $entry.Category $entry.Json
            if ($entry.ScenarioSchema -ne $checked.ScenarioSchema) {continue}
            $entry
        } catch {continue}
    }
}
Export-ModuleMember -Function Test-FlowLibraryDocument,Save-FlowLibraryEntry,Read-FlowLibrary
