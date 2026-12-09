# FLOW. Preview only. No filesystem writes or execution.
function Test-FlowPlanDirectory([string]$Path) {
    try {
        $full=[Flow.DiskScan]::Validate($Path)
        if (Test-IsRootPath $full) {return $false}
        $reserved=@($env:SystemRoot,$env:ProgramFiles,([Environment]::GetEnvironmentVariable('ProgramFiles(x86)')),$env:ProgramData)
        foreach ($dir in $reserved) {
            if ($dir) {
                $prefix=[IO.Path]::GetFullPath($dir).TrimEnd('\')
                if ($full -ieq $prefix -or $full.StartsWith($prefix+'\',[StringComparison]::OrdinalIgnoreCase)) {return $false}
            }
        }
        return $true
    } catch {return $false}
}
function Get-FlowPlanTargetStatus([string]$Root,[string]$Target) {
    try {
        $rootFull=[IO.Path]::GetFullPath($Root).TrimEnd('\')+'\'
        $full=[IO.Path]::GetFullPath($Target)
        if (-not $full.StartsWith($rootFull,[StringComparison]::OrdinalIgnoreCase)) {return 'Вне выбранной папки'}
        if ([IO.File]::Exists($full) -or [IO.Directory]::Exists($full)) {return 'Конфликт: назначение существует'}
        $current=[IO.Path]::GetDirectoryName($full)
        while ($current -and ($current+'\').StartsWith($rootFull,[StringComparison]::OrdinalIgnoreCase)) {
            if ([IO.File]::Exists($current)) {return 'Конфликт: родительский путь является файлом'}
            if ([IO.Directory]::Exists($current)) {
                $attr=[int][IO.File]::GetAttributes($current)
                if (($attr -band 0x441400) -ne 0) {return 'Конфликт: ссылка или облачный каталог'}
            }
            if (($current+'\') -ieq $rootFull) {break}
            $current=[IO.Path]::GetDirectoryName($current)
        }
        return 'Предложение'
    } catch {return 'Путь недоступен'}
}
function Test-FlowPlanFile([string]$Root,[string]$File) {
    try {
        $prefix=[IO.Path]::GetFullPath($Root).TrimEnd('\')+'\'
        $full=[IO.Path]::GetFullPath($File)
        if (-not $full.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -or $full.Substring(2).Contains(':')) {return $false}
        if (-not (Test-FlowPlanDirectory ([IO.Path]::GetDirectoryName($full)))) {return $false}
        $item=Get-Item -LiteralPath $full -Force -ErrorAction Stop
        return ($item -is [IO.FileInfo] -and (([int]$item.Attributes -band 0x441406) -eq 0) -and $item.Name -notmatch '^(?i:pagefile|swapfile|hiberfil)\.sys$|^(?i:DumpStack).*\.log(?:\.tmp)?$|^\.GamingRoot$')
    } catch {return $false}
}
function Get-FlowSortPreview([string]$Root) {
    if (-not (Test-FlowPlanDirectory $Root)) {throw 'Для плана выбери обычную локальную папку, не корень диска или системный каталог.'}
    $files=@(Get-ChildItem -LiteralPath $Root -File -Force -ErrorAction Stop | Select-Object -First 501)
    if ($files.Count -gt 500) {'ВНИМАНИЕ: план ограничен первыми 500 файлами.'}
    'СИМУЛЯЦИЯ / только верхний уровень папки; ничего не создаётся.'
    foreach ($file in @($files | Select-Object -First 500)) {
        if (-not (Test-FlowPlanFile $Root $file.FullName)) {"ПРОПУСК: $($file.Name)";continue}
        $category=Get-GroupName $file.Extension
        $target=Join-Path (Join-Path (Join-Path $Root '_FLOW_Sorted') $category) $file.Name
        $status=Get-FlowPlanTargetStatus $Root $target
        "$status | $(Format-Size $file.Length)"
        "  $($file.FullName)"
        "  -> $target"
    }
    'Фактический перенос не реализован. Перед будущим выполнением потребуется повторная проверка.'
}
function Get-FlowDuplicatePreview([string]$Root,$Group,[string]$Keep) {
    if (-not (Test-FlowPlanDirectory $Root)) {throw 'План недоступен для корня диска или системной папки.'}
    if (-not $Group -or $Group.Hash -notmatch '^[0-9A-Fa-f]{64}$' -or @($Group.Paths).Count -lt 2 -or $Keep -notin $Group.Paths) {throw 'Выбери группу и сохраняемый файл.'}
    if (-not (Test-FlowPlanFile $Root $Keep)) {throw 'Сохраняемый файл недоступен. Повтори поиск.'}
    $prefix=[IO.Path]::GetFullPath($Root).TrimEnd('\')+'\'
    'СИМУЛЯЦИЯ / карантин дубликатов; не удаление.'
    "ОСТАВИТЬ: $Keep"
    "SHA-256 из снимка: $($Group.Hash)"
    foreach ($source in $Group.Paths) {
        if ($source -ieq $Keep) {continue}
        if (-not (Test-FlowPlanFile $Root $source)) {"ПРОПУСК: $source";continue}
        $relative=([IO.Path]::GetFullPath($source)).Substring($prefix.Length)
        $target=Join-Path (Join-Path (Join-Path $Root '_FLOW_Quarantine') $Group.Hash) $relative
        $status=Get-FlowPlanTargetStatus $Root $target
        "$status | $source"
        "  -> $target"
    }
    'Карантин пока не создаётся. Сходство содержимого не перепроверено; план не разрешает выполнение.'
}
