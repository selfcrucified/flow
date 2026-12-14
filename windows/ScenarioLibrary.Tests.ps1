# FLOW. Library tests use a unique temporary directory; no actual user library access.
$dir=Join-Path ([IO.Path]::GetTempPath()) ('flow-library-ci-'+[guid]::NewGuid().ToString('N'))
$linear=New-FlowScenarioJson -Catalog $tasks -Steps @('system.disks','system.overview','system.disks')
$conditional='{"Schema":2,"Variables":{"user.limit":10},"Steps":[{"Variable":"disk.c.free.percent","Operator":"lt","Value":{"Variable":"user.limit"},"Then":["files.overview"],"Else":["system.disks"]}]}'
try {
    if (@(Read-FlowLibrary -Catalog $tasks -Directory $dir).Count -ne 0 -or [IO.Directory]::Exists($dir)) {throw 'Reading created a directory.'}
    $a=Save-FlowLibraryEntry -Catalog $tasks -Directory $dir -Name 'Test' -Category 'System' -Json $linear
    $b=Save-FlowLibraryEntry -Catalog $tasks -Directory $dir -Name 'Test' -Category 'System' -Json $conditional
    if ($a.Id -eq $b.Id -or $a.ScenarioSchema -ne 1 -or $b.ScenarioSchema -ne 2) {throw 'Separate revision or schema failed.'}
    $rows=@(Read-FlowLibrary -Catalog $tasks -Directory $dir)
    if ($rows.Count -ne 2 -or ($rows | Where-Object Id -eq $a.Id).Json -cne $linear -or ($rows | Where-Object Id -eq $b.Id).Json -cne $conditional) {throw 'Library round trip failed.'}
    $invalid='{"Schema":1,"Steps":["unknown.id"]}'
    $failed=$false
    try {[void](Save-FlowLibraryEntry -Catalog $tasks -Directory $dir -Name 'Bad' -Category 'Test' -Json $invalid)}catch{$failed=$true}
    if (-not $failed -or @([IO.Directory]::GetFiles($dir)).Count -ne 2) {throw 'Invalid entry modified library.'}
    $badPath=Join-Path $dir ('scenario-'+[guid]::NewGuid().ToString('N')+'.json')
    [IO.File]::WriteAllText($badPath,'broken')
    if (@(Read-FlowLibrary -Catalog $tasks -Directory $dir).Count -ne 2) {throw 'Malformed entry was not skipped.'}
    $failed=$false
    try {[void](Read-FlowLibrary -Catalog $tasks -Directory '\\example.invalid\share')}catch{$failed=$true}
    if (-not $failed) {throw 'UNC was accepted.'}
    Write-Output 'FLOW library tests passed: no implicit writes, both schemas, append-only revision, malformed entries and path validation.'
} finally {
    if ([IO.Directory]::Exists($dir)) {
        foreach ($file in [IO.Directory]::GetFiles($dir)) {[IO.File]::Delete($file)}
        [IO.Directory]::Delete($dir)
    }
}
