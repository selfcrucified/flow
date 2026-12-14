# FLOW. FolderReports.ps1
function Get-FolderFiles {
    $full=[IO.Path]::GetFullPath($script:scanPath)
    if ($script:scanPath -notmatch '^[A-Za-z]:\\' -or $full.Substring(2).Contains(':')) {throw 'Только локальные папки фиксированных дисков.'}
    if ((New-Object IO.DriveInfo([IO.Path]::GetPathRoot($full))).DriveType -ne 'Fixed') {throw 'Только фиксированные диски.'}
    $root=[IO.Path]::GetPathRoot($full)
    $current=$root
    $parts=@($full.Substring($root.Length).Split('\') | Where-Object {$_})
    foreach ($part in @('')+$parts) {
        if ($part) {$current=Join-Path $current $part}
        $entry=Get-Item -LiteralPath $current -Force -ErrorAction Stop
        if (-not $entry.PSIsContainer -or (([int]$entry.Attributes -band 0x441400) -ne 0)) {throw 'Ссылочные и облачные папки исключены.'}
    }
    # Read-only, non-recursive and bounded. Skip system and offline files.
    $all = @(Get-ChildItem -LiteralPath $script:scanPath -File -Force -ErrorAction Stop | Select-Object -First 2001)
    $script:folderLimitReached = ($all.Count -gt 2000)
    if ($script:folderLimitReached) { $all = @($all | Select-Object -First 2000) }
    $script:folderSkippedSystem = @($all | Where-Object {
        (($_.Attributes -band [IO.FileAttributes]::System) -ne 0) -or
        ($_.Name -match '^(?i:pagefile|swapfile|hiberfil)\.sys$|^(?i:DumpStack).*\.log(?:\.tmp)?$|^\.GamingRoot$')
    })
    $script:folderSkippedLinks=@($all | Where-Object {([int]$_.Attributes -band 0x441400) -ne 0})
    $files = @($all | Where-Object {
        (([int]$_.Attributes -band 0x441404) -eq 0) -and
        ($_.Name -notmatch '^(?i:pagefile|swapfile|hiberfil)\.sys$|^(?i:DumpStack).*\.log(?:\.tmp)?$|^\.GamingRoot$')
    })
    return @($files)
}
function Get-FolderScanNotes {
    $notes = New-Object System.Collections.Generic.List[string]
    if (Test-IsRootPath $script:scanPath) {
        [void]$notes.Add('Предупреждение: выбран корень диска. Анализируются только файлы в корне, без вложенных папок.')
    }
    if ($script:folderSkippedSystem.Count -gt 0) {
        $names = @($script:folderSkippedSystem | Select-Object -ExpandProperty Name)
        [void]$notes.Add("Пропущено системных/служебных файлов: $($names.Count) ($($names -join ', ')).")
    }
    if ($script:folderSkippedLinks.Count -gt 0) {
        [void]$notes.Add("Пропущено ссылочных/облачных файлов: $($script:folderSkippedLinks.Count).")
    }
    if ($script:folderLimitReached) {
        [void]$notes.Add('Ограничение: просмотрены первые 2000 файлов; результат неполный.')
    }
    return $notes.ToArray()
}
function Read-Folder {
    $files = @(Get-FolderFiles)
    "Папка: $script:scanPath"
    foreach ($note in (Get-FolderScanNotes)) { $note }
    $sum = ($files | Measure-Object Length -Sum).Sum
    "Файлов: $($files.Count) | размер: $(Format-Size $sum)"
    'Крупнейшие файлы среди просмотренных:'
    $files | Sort-Object Length -Descending | Select-Object -First 15 | ForEach-Object {
        '  {0} ({1:N0} Б) | {2}' -f (Format-Size $_.Length),$_.Length,$_.Name
    }
}
function Read-Duplicates {
    $files = @(Get-FolderFiles)
    "Папка: $script:scanPath"
    foreach ($note in (Get-FolderScanNotes)) { $note }
    'Сравнение SHA-256 по точному размеру в байтах. Файлы не изменяются.'
    $incomplete=[bool]($script:folderLimitReached -or $script:folderSkippedLinks.Count -gt 0)
    $rounded = @($files | Group-Object -Property { Format-Size $_.Length } | Where-Object {
        $_.Count -gt 1 -and @($_.Group | Select-Object -ExpandProperty Length -Unique).Count -gt 1
    })
    if ($rounded.Count -gt 0) {
        'Одинаково округляются, но различаются по числу байт:'
        foreach ($g in $rounded) {
            "  Отображаемый размер: $($g.Name)"
            foreach ($item in @($g.Group | Sort-Object Length,Name)) {
                "    $($item.Length) Б | $($item.Name)"
            }
        }
    }
    $sameSize = @($files | Group-Object -Property Length | Where-Object { $_.Count -gt 1 })
    if ($sameSize.Count -eq 0) {
        "Проверено файлов: $($files.Count) | групп одинакового точного размера: 0"
        'Равенство проверяется по числу байт, а не по округлённому размеру в МБ.'
        if ($incomplete) { 'Дубликаты не обнаружены в доступной части; выборка неполная из-за ограничений или пропусков.' }
        else { 'Кандидатов для хеширования нет. Дубликаты не найдены.' }
        return
    }
    $candidates = @($sameSize | ForEach-Object { $_.Group })
    $tooLarge = @($candidates | Where-Object { $_.Length -gt 536870912 })
    $eligible = @($candidates | Where-Object { $_.Length -le 536870912 })
    if ($tooLarge.Count -gt 0) {
        $incomplete=$true
        "Пропущено файлов больше 512 МБ: $($tooLarge.Count)"
    }
    $candidates = @($eligible | Select-Object -First 500)
    if ($eligible.Count -gt 500) {
        $incomplete=$true
        'ВНИМАНИЕ: ограничение 500 кандидатов, выборка неполная.'
    }
    "Файлов-кандидатов для хеширования: $($candidates.Count)"
    $hashes = @{}
    $failed = 0
    $hashed = 0
    $totalRead = 0L
    $clock = [Diagnostics.Stopwatch]::StartNew()
    foreach ($file in $candidates) {
        try {
            if ($clock.Elapsed.TotalSeconds -ge 180 -or $totalRead+$file.Length -gt 4GB) {
                $incomplete=$true
                'ВНИМАНИЕ: достигнут лимит 180 секунд или 4 ГиБ чтения; выборка неполная.'
                break
            }
            $fresh = Get-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
            if (([int]$fresh.Attributes -band 0x441404) -ne 0 -or $fresh.Length -ne $file.Length) {
                $failed++;$incomplete=$true
                continue
            }
            $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256 -ErrorAction Stop).Hash
            $totalRead += $file.Length
            $hashed++
            if (-not $hashes.ContainsKey($hash)) { $hashes[$hash] = New-Object System.Collections.ArrayList }
            [void]$hashes[$hash].Add($file)
        } catch {
            $failed++;$incomplete=$true
            "Не удалось прочитать: $($file.Name) | $($_.Exception.Message)"
        }
    }
    $dupes = @($hashes.GetEnumerator() | Where-Object { $_.Value.Count -gt 1 } | Sort-Object { $_.Value[0].Name })
    if ($dupes.Count -eq 0) {
        if ($incomplete) { 'Полные дубликаты не обнаружены в проверенной части; поиск неполный.' }
        else { 'Полных дубликатов по SHA-256 не найдено.' }
    }
    foreach ($group in $dupes) {
        $items = @($group.Value)
        $bytes = [long]$items[0].Length
        "Одинаковое содержимое: $($items.Count) файла(ов) | $(Format-Size $bytes) ($bytes Б) | SHA-256 $($group.Key.Substring(0,12))…"
        foreach ($item in $items) { "  $($item.Name)" }
    }
    "Групп дубликатов: $($dupes.Count) | хешировано файлов: $hashed | прочитано: $(Format-Size $totalRead) | ошибок чтения: $failed"
    if ($incomplete) { 'ВНИМАНИЕ: поиск неполный. Отсутствие найденных совпадений не доказывает отсутствие дубликатов во всей папке.' }
    'Это только отчёт. Жёсткие ссылки и изменения между проверкой метаданных и чтением полностью не исключаются; для расширенного поиска используй «Файлы / Дубликаты».'
    'Удаление и перемещение не выполняются.'
}
function Read-SortPlan {
    $files = @(Get-FolderFiles)
    "Папка: $script:scanPath"
    foreach ($note in (Get-FolderScanNotes)) { $note }
    'Предложение по сортировке. Файлы НЕ перемещаются.'
    if ($files.Count -gt 2000) {
        'Ограничение: план только для первых 2000 файлов.'
        $files = @($files | Select-Object -First 2000)
    }
    if ($files.Count -eq 0) { 'Нет файлов.'; return }
    $files | Group-Object -Property { Get-GroupName $_.Extension } |
        Sort-Object Name | ForEach-Object {
            $size = ($_.Group | Measure-Object Length -Sum).Sum
            "  $($_.Name): $($_.Count) файлов / $(Format-Size $size)"
            $_.Group | Select-Object -First 4 | ForEach-Object { "    $($_.Name)" }
            if ($_.Count -gt 4) { "    ... ещё $($_.Count-4)" }
        }
}
