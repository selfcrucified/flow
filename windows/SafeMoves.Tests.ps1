# Destructive-operation test only uses a uniquely created, disposable fixture.
if(-not ('Flow.SafeMoves' -as [type])){Add-Type -Path (Join-Path $PSScriptRoot 'SafeMoves.cs') -ErrorAction Stop}
$fixture=Join-Path ([Environment]::GetFolderPath('UserProfile')) ('FLOW-move-test-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($fixture)
try {
    $a=Join-Path $fixture 'a.txt';$b=Join-Path $fixture 'b.txt';$c=Join-Path $fixture 'c.txt'
    [IO.File]::WriteAllText($a,'same');[IO.File]::WriteAllText($b,'same');[IO.File]::WriteAllText($c,'different')
    $p=[Flow.SafeMoves]::Prepare($fixture,[string[]]@($a,$c),'Sort',$null)
    if([IO.Directory]::Exists((Join-Path $fixture '_FLOW_Operations'))){throw 'Preview wrote files.'}
    [IO.File]::WriteAllText($c,'changed')
    $rejected=$false;try{[void][Flow.SafeMoves]::Apply($p)}catch{$rejected=$true}
    if(-not $rejected -or -not [IO.File]::Exists($a)){throw 'Stale hash did not block all changes.'}
    $p=[Flow.SafeMoves]::Prepare($fixture,[string[]]@($a),'Duplicates',$b)
    $r=[Flow.SafeMoves]::Apply($p)
    if($r.Moved -ne 1 -or [IO.File]::Exists($a) -or -not [IO.File]::Exists($b) -or -not [IO.File]::Exists($p.Destination($p.Entries[0]))){throw 'Duplicate quarantine failed.'}
    [IO.File]::WriteAllText($a,'collision')
    $r=[Flow.SafeMoves]::Restore($fixture,$p.Id)
    if($r.Conflicts -ne 1 -or [IO.File]::ReadAllText($a) -ne 'collision'){throw 'Restore overwrote an unrelated file.'}
    [IO.File]::Delete($a)
    $r=[Flow.SafeMoves]::Restore($fixture,$p.Id)
    if($r.Moved -ne 1 -or [IO.File]::ReadAllText($a) -ne 'same'){throw 'Rollback failed.'}
    $r=[Flow.SafeMoves]::Restore($fixture,$p.Id)
    if($r.Conflicts -ne 0 -or $r.Moved -ne 0){throw 'Rollback not idempotent.'}
    $p=[Flow.SafeMoves]::Prepare($fixture,[string[]]@($c),'Sort',$null)
    if($p.Entries[0].Category -ne 'Documents'){throw 'Sort category incorrect.'}
    $r=[Flow.SafeMoves]::Apply($p)
    if($r.Moved -ne 1 -or [IO.File]::Exists($c)){throw 'Sorting failed.'}
    if([Flow.SafeMoves]::Restore($fixture,$p.Id).Moved -ne 1){throw 'Sorting rollback failed.'}
    $rejected=$false;try{[void][Flow.SafeMoves]::Prepare($fixture,[string[]]@($c),'Duplicates',$b)}catch{$rejected=$true}
    if(-not $rejected){throw 'Different hashes treated as duplicates.'}
    Write-Output 'FLOW file operation tests passed: read-only preview, content checks, quarantine, sorting, conflict-safe rollback, idempotency.'
} finally {
    # This GUID test folder was created by this invocation; no real user data is used.
    [IO.Directory]::Delete($fixture,$true)
}
