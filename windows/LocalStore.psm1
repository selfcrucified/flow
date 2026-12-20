# FLOW. Shared persistence primitives for app-owned JSON records only.
# No user file operations, automatic cleanup or overwriting existing records.
function Assert-FlowLocalStore([string]$Directory) {
    if ($Directory -notmatch '^[A-Za-z]:\\' -or $Directory.Substring(2).Contains(':')) {throw 'Хранилище должно быть локальной папкой.'}
    $full=[IO.Path]::GetFullPath($Directory).TrimEnd('\')
    $root=[IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Directory))
    if ($full -eq $root.TrimEnd('\') -or (New-Object IO.DriveInfo($root)).DriveType -ne 'Fixed') {throw 'Нужна папка фиксированного диска, не его корень.'}
    $current=$root
    $parts=@($full.Substring($root.Length).Split('\') | Where-Object {$_})
    foreach ($part in @('')+$parts) {
        if ($part) {$current=[IO.Path]::Combine($current,$part)}
        try {$attr=[int][IO.File]::GetAttributes($current)}
        catch [IO.FileNotFoundException] {continue}
        catch [IO.DirectoryNotFoundException] {continue}
        if (($attr -band 0x441400) -ne 0 -or ($attr -band 16) -eq 0) {throw 'Хранилище: обнаружен ссылочный, облачный или не являющийся каталогом путь.'}
    }
    $full
}
function Assert-FlowRecordName([string]$Name) {
    if ($Name -cnotmatch '^(snapshot|scenario|history)-[A-Za-z0-9-]{1,110}\.json$') {throw 'Недопустимое имя записи FLOW.'}
}
function Read-FlowRecordText {
    param([string]$Directory,[string]$Name,[int]$MaxBytes)
    if ($MaxBytes -lt 1 -or $MaxBytes -gt 131072) {throw 'Недопустимый лимит записи.'}
    Assert-FlowRecordName $Name
    $dir=Assert-FlowLocalStore $Directory
    $path=Join-Path $dir $Name
    $attr=[int][IO.File]::GetAttributes($path)
    if (($attr -band 0x441410) -ne 0) {throw 'Запись не является обычным локальным файлом.'}
    $stream=[IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try {
        $length=$stream.Length
        if ($length -lt 1 -or $length -gt $MaxBytes) {throw 'Недопустимый размер записи.'}
        $bytes=New-Object byte[] ([int]$length)
        $offset=0
        while ($offset -lt $length) {
            $count=$stream.Read($bytes,$offset,([int]$length-$offset))
            if ($count -le 0) {throw 'Неполная запись.'}
            $offset+=$count
        }
        if ($stream.ReadByte() -ne -1) {throw 'Размер записи изменился.'}
        $encoding=New-Object Text.UTF8Encoding($false,$true)
        return $encoding.GetString($bytes).TrimStart([char]0xFEFF)
    } finally {$stream.Dispose()}
}
function Write-FlowRecordText {
    param([string]$Directory,[string]$Name,[string]$Text,[int]$MaxBytes)
    Assert-FlowRecordName $Name
    $encoding=New-Object Text.UTF8Encoding($false,$true)
    $bytes=$encoding.GetBytes($Text)
    if ($MaxBytes -lt 1 -or $MaxBytes -gt 131072 -or $bytes.Length -lt 1 -or $bytes.Length -gt $MaxBytes) {throw 'Недопустимый размер записи.'}
    $dir=Assert-FlowLocalStore $Directory
    [void][IO.Directory]::CreateDirectory($dir)
    $dir=Assert-FlowLocalStore $dir
    $target=Join-Path $dir $Name
    $temp=Join-Path $dir ('.flow-'+[guid]::NewGuid().ToString('N')+'.tmp')
    $owned=$false
    try {
        $stream=[IO.File]::Open($temp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        $owned=$true
        try {$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)} finally {$stream.Dispose()}
        [void](Assert-FlowLocalStore $dir)
        # Two-argument Move never overwrites a destination. Same-directory staging.
        [IO.File]::Move($temp,$target)
        $owned=$false
        $target
    } finally {
        if ($owned) {
            # Only the unique staging file created by this invocation, never an existing record.
            try {
                [void](Assert-FlowLocalStore $dir)
                $attr=[int][IO.File]::GetAttributes($temp)
                if (($attr -band 0x441410) -eq 0) {[IO.File]::Delete($temp)}
            } catch {}
        }
    }
}
Export-ModuleMember -Function Assert-FlowLocalStore,Read-FlowRecordText,Write-FlowRecordText
