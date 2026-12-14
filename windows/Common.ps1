# FLOW. Common.ps1
function Format-Size([double]$bytes) {
    if ($bytes -ge 1GB) { return ('{0:N2} ГБ' -f ($bytes / 1GB)) }
    if ($bytes -ge 1MB) { return ('{0:N1} МБ' -f ($bytes / 1MB)) }
    if ($bytes -ge 1KB) { return ('{0:N1} КБ' -f ($bytes / 1KB)) }
    return ('{0:N0} Б' -f $bytes)
}
function Get-DownloadsPath {
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    $guid = '{374DE290-123F-4565-9164-39C4925E467B}'
    try {
        $p = (Get-ItemProperty -LiteralPath $key -Name $guid -ErrorAction Stop).$guid
        if ($p) { return [Environment]::ExpandEnvironmentVariables($p) }
    } catch {}
    return (Join-Path $env:USERPROFILE 'Downloads')
}
function Test-IsRootPath([string]$Path) {
    try {
        $full = [IO.Path]::GetFullPath($Path)
        return ($full -match '^[A-Za-z]:\\?$' -or $full -match '^\\\\[^\\]+\\[^\\]+\\?$')
    } catch { return $false }
}
function Get-GroupName($ext) {
    switch -Regex ($ext.ToLowerInvariant()) {
        '^\.(jpg|jpeg|png|webp|gif|heic|bmp|tiff|svg)$' { return 'Изображения' }
        '^\.(mp4|mkv|avi|mov|webm|wmv)$' { return 'Видео' }
        '^\.(mp3|wav|flac|m4a|ogg)$' { return 'Аудио' }
        '^\.(pdf|docx?|xlsx?|pptx?|txt|rtf|odt|csv)$' { return 'Документы' }
        '^\.(zip|rar|7z|gz|tar)$' { return 'Архивы' }
        '^\.(exe|msi|msix)$' { return 'Установщики' }
        '^\.(html|htm|mhtml|mht)$' { return 'Веб' }
        '^\.(url|webloc)$' { return 'Ссылки' }
        '^\.(ps1|bat|cmd|js|py|css|json)$' { return 'Код' }
        default { return 'Прочее' }
    }
}
