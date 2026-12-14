# Tests of app-owned persistence; all writes confined to a unique temporary fixture.
$storeFixture=Join-Path ([IO.Path]::GetTempPath()) ('flow-store-ci-'+[guid]::NewGuid().ToString('N'))
$storeDir=Join-Path $storeFixture 'nested'
$recordName='snapshot-fixture.json'
function Assert-StoreRejected([scriptblock]$Operation) {
    $rejected=$false
    try {& $Operation | Out-Null} catch {$rejected=$true}
    if (-not $rejected) {throw 'Invalid local-store operation accepted.'}
}
try {
    [void](Assert-FlowLocalStore $storeDir)
    if ([IO.Directory]::Exists($storeFixture)) {throw 'Path validation wrote a directory.'}
    Assert-StoreRejected {Write-FlowRecordText -Directory $storeDir -Name '..\snapshot-fixture.json' -Text '{}' -MaxBytes 100}
    Assert-StoreRejected {Write-FlowRecordText -Directory $storeDir -Name $recordName -Text ('a'*101) -MaxBytes 100}
    Assert-StoreRejected {Assert-FlowLocalStore '\\example.invalid\share'}
    if ([IO.Directory]::Exists($storeFixture)) {throw 'Rejected operation created a directory.'}
    $original='{"test":"проверка"}'
    $saved=Write-FlowRecordText -Directory $storeDir -Name $recordName -Text $original -MaxBytes 100
    if ((Read-FlowRecordText -Directory $storeDir -Name $recordName -MaxBytes 100) -cne $original) {throw 'UTF-8 round trip failed.'}
    Assert-StoreRejected {Write-FlowRecordText -Directory $storeDir -Name $recordName -Text '{"test":"replace"}' -MaxBytes 100}
    if ((Read-FlowRecordText -Directory $storeDir -Name $recordName -MaxBytes 100) -cne $original -or @([IO.Directory]::GetFiles($storeDir)).Count -ne 1) {throw 'Collision changed original or left staging file.'}
    Assert-StoreRejected {Read-FlowRecordText -Directory $storeDir -Name $recordName -MaxBytes 3}
    Assert-StoreRejected {Assert-FlowLocalStore $saved}
    # A linked parent must not be followed. Junction creation is confined to the fixture.
    $targetDir=Join-Path $storeFixture 'target'
    $linkDir=Join-Path $storeFixture 'junction'
    [void][IO.Directory]::CreateDirectory($targetDir)
    try {
        $junctionAvailable=$false
        try {[void](New-Item -ItemType Junction -Path $linkDir -Target $targetDir -ErrorAction Stop);$junctionAvailable=$true} catch {}
        if ($junctionAvailable) {
            Assert-StoreRejected {Write-FlowRecordText -Directory (Join-Path $linkDir 'child') -Name $recordName -Text '{}' -MaxBytes 100}
            if ([IO.Directory]::Exists((Join-Path $targetDir 'child'))) {throw 'Linked parent was traversed.'}
        } else {Write-Output 'Junction fixture unavailable; parent link test skipped.'}
    } finally {
        if ([IO.Directory]::Exists($linkDir)) {[IO.Directory]::Delete($linkDir)}
        [IO.Directory]::Delete($targetDir)
    }
    Write-Output 'FLOW local store passed: UTF-8, bounds, no implicit writes, collision, original preservation and path rejection.'
} finally {
    if ([IO.Directory]::Exists($storeDir)) {foreach ($file in [IO.Directory]::GetFiles($storeDir)) {[IO.File]::Delete($file)};[IO.Directory]::Delete($storeDir)}
    if ([IO.Directory]::Exists($storeFixture)) {[IO.Directory]::Delete($storeFixture)}
}
