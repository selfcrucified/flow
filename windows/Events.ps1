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
    if ($provider -eq 'Service Control Manager') { return 'Службы Windows' }
    if ($provider -match '^(disk|Ntfs|Microsoft-Windows-Ntfs|storahci|stornvme|storport|Microsoft-Windows-StorPort|volmgr)$') { return 'Диски / файловая система' }
    return 'Прочее'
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
    'Частые источники / ID (до 10):'
    $all | Group-Object -Property ProviderName,Id | Sort-Object Count -Descending | Select-Object -First 10 | ForEach-Object {
        "  $($_.Name) | $($_.Count) записей"
    }
    ''
    'Последние события (до 15, без содержимого сообщений):'
    $all | Sort-Object TimeCreated -Descending | Select-Object -First 15 | ForEach-Object {
        $date = if ($_.TimeCreated) { $_.TimeCreated.ToString('dd.MM.yyyy HH:mm:ss') } else { 'н/д' }
        "  $date | $($_.LogName) | $($_.ProviderName) | ID $($_.Id) | уровень $($_.Level)"
    }
    'Подробности доступны в штатном «Просмотре событий». Журнал не очищается.'
}
