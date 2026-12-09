# FLOW. Windows event diagnostics, read-only
# Bound the query before reading event details. Never clear/export system logs.
function Get-FlowEventCategory($event) {
    $provider = [string]$event.ProviderName
    $id = [int]$event.Id
    if ($provider -eq 'Microsoft-Windows-Kernel-Power' -and $id -eq 41) { return 'Некорректное завершение работы' }
    if ($provider -eq 'EventLog' -and $id -eq 6008) { return 'Некорректное завершение работы' }
    if ($provider -eq 'Microsoft-Windows-WHEA-Logger') { return 'Аппаратное событие WHEA' }
    if ($provider -eq 'Application Error' -and $id -eq 1000) { return 'Сбой приложения' }
    if ($provider -eq 'Application Hang' -and $id -eq 1002) { return 'Зависание приложения' }
    if ($provider -eq 'Windows Error Reporting' -and $id -eq 1001) { return 'Отчёт Windows об ошибке' }
    if ($provider -match 'WindowsUpdateClient') { return 'Обновления Windows' }
    if ($provider -match 'Windows Firewall With Advanced Security') { return 'Брандмауэр Windows' }
    if ($provider -eq 'Microsoft-Windows-DistributedCOM') { return 'DCOM' }
    if ($provider -eq '.NET Runtime') { return '.NET Runtime' }
    if ($provider -eq 'Microsoft-Windows-HAL') { return 'HAL / оборудование' }
    if ($provider -eq 'Service Control Manager') { return 'Службы Windows' }
    if ($provider -match '^(disk|Ntfs|Microsoft-Windows-Ntfs|storahci|stornvme|storport|Microsoft-Windows-StorPort|volmgr)$') { return 'Диски / файловая система' }
    return 'Прочее'
}
function Get-FlowEventMessagePreview($Event) {
    $message=$null
    try { $message=[string]$Event.Message } catch {}
    if ([string]::IsNullOrWhiteSpace($message)) {return 'Сообщение недоступно.'}
    try {
        $profile=[Environment]::GetFolderPath('UserProfile')
        if ($profile) {$message=$message -replace [regex]::Escape($profile),'%USERPROFILE%'}
    } catch {}
    $message=$message -replace '[\r\n\t]+',' '
    $message=$message -replace '\s{2,}',' '
    $message=$message.Trim()
    if ($message.Length -gt 300) {$message=$message.Substring(0,297)+'...'}
    return $message
}
function Read-FlowEvents {
    $since = (Get-Date).AddDays(-7)
    'События Windows за последние 7 дней: критические, ошибки и выбранные предупреждения.'
    'Событие не обязательно означает актуальную неисправность. Повторные записи могут относиться к одному сбою.'
    $all = New-Object 'System.Collections.Generic.List[object]'
    $incomplete=$false
    foreach ($log in @('System','Application')) {
        try {
            $records = @(Get-WinEvent -FilterHashtable @{LogName=$log; StartTime=$since; Level=@(1,2)} -MaxEvents 201 -ErrorAction Stop)
            if ($records.Count -gt 200) { $incomplete=$true; "$log : показаны последние 200 ошибок/критических событий." }
            foreach ($e in @($records | Select-Object -First 200)) { [void]$all.Add($e) }
        } catch {
            if ($_.FullyQualifiedErrorId -notmatch '^NoMatchingEventsFound') {
                $incomplete=$true
                "$log : запрос недоступен ($($_.Exception.Message))."
            }
        }
    }
    # WHEA warnings are useful even when they are corrected hardware errors.
    try {
        $warnings = @(Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='Microsoft-Windows-WHEA-Logger'; StartTime=$since; Level=3} -MaxEvents 51 -ErrorAction Stop)
        if ($warnings.Count -gt 50) { $incomplete=$true; 'WHEA: показаны последние 50 предупреждений.' }
        foreach ($e in @($warnings | Select-Object -First 50)) { [void]$all.Add($e) }
    } catch {
        if ($_.FullyQualifiedErrorId -notmatch '^NoMatchingEventsFound') {
            $incomplete=$true
            "WHEA: запрос недоступен ($($_.Exception.Message))."
        }
    }
    "Записей в выборке: $($all.Count)"
    if ($all.Count -eq 0) {
        if ($incomplete) { 'Нет доступных записей; выборка неполная.' }
        else { 'В выбранных журналах и фильтрах событий не найдено.' }
        return
    }
    if ($incomplete) { 'Выборка неполная: ограничение количества или ошибка доступа.' }
    'Группы событий:'
    $groups = @($all | Group-Object -Property { Get-FlowEventCategory $_ } | Sort-Object Count -Descending)
    foreach ($g in $groups) { "  $($g.Name): $($g.Count) записей" }
    ''
    $sourceGroups = @($all | Group-Object -Property { "$($_.ProviderName) | ID $($_.Id)" } | Sort-Object Count -Descending | Select-Object -First 10)
    'Частые источники / ID (до 10):'
    foreach ($g in $sourceGroups) { "  $($g.Name) | $($g.Count) записей" }
    ''
    'Краткие детали частых событий (до 2 примеров на группу, до 6 групп):'
    foreach ($g in @($sourceGroups | Select-Object -First 6)) {
        "  $($g.Name) | $($g.Count) записей"
        foreach ($e in @($g.Group | Sort-Object TimeCreated -Descending | Select-Object -First 2)) {
            $date = if ($e.TimeCreated) { $e.TimeCreated.ToString('dd.MM.yyyy HH:mm:ss') } else { 'н/д' }
            $record = if ($null -ne $e.RecordId) { [string]$e.RecordId } else { 'н/д' }
            "    $date | RecordID $record | $(Get-FlowEventMessagePreview $e)"
        }
    }
    ''
    'Последние события (до 15):'
    $all | Sort-Object TimeCreated -Descending | Select-Object -First 15 | ForEach-Object {
        $date = if ($_.TimeCreated) { $_.TimeCreated.ToString('dd.MM.yyyy HH:mm:ss') } else { 'н/д' }
        "  $date | $($_.LogName) | $($_.ProviderName) | ID $($_.Id) | уровень $($_.Level)"
    }
    'Сообщения обрезаны до 300 символов; путь профиля пользователя заменяется на %USERPROFILE%. Остальные данные событий могут содержать локальные сведения.'
    'Журнал не очищается и не экспортируется отдельно.'
}
