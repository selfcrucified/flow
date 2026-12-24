# FLOW. MainWindow.Tests.ps1
if ($SmokeTest) {
    # CI exercises the real UI initialization, controls, timer and all read-only tasks.
    # Only a temporary fixture directory is used for the file diagnostics.
    $fixture = Join-Path ([IO.Path]::GetTempPath()) ('flow-ci-' + [Guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($fixture)
    $watch = New-Object Windows.Forms.Timer
    $watch.Interval = 100
    $deadline = [DateTime]::UtcNow.AddSeconds(150)
    $script:smokeError = $null
    $script:smokeRan = $false
    try {
        if([Flow.ThemeDpi]::WindowDpi($form.Handle) -ne [Flow.ThemeDpi]::SystemDpi){throw 'Window and system DPI mismatch.'}
        if($folderBar.ClientSize.Height -lt $choose.Bottom){throw 'Folder buttons clipped.'}
        if(-not $script:FlowIcon -or -not $form.Icon){throw 'Official application icon missing.'}
        if(-not $shuntPicture -or -not $shuntPicture.Image -or $shuntPicture.Image.Width -ne 48){throw 'Bundled Shunt mascot missing.'}
        if([Flow.ThemeControls]::MotionEnabled -and -not [Drawing.ImageAnimator]::CanAnimate($shuntPicture.Image)){throw 'Bundled Shunt frames missing.'}
        if($preset.DrawMode -ne 'OwnerDrawFixed'){throw 'Unified preset list is not owner-drawn.'}
        if(-not [Flow.ThemeFonts]::Loaded -or $form.Font.FontFamily.Name -ne 'HX Noire UI' -or $brand.Font.FontFamily.Name -ne 'HX Noire Display'){throw 'Bundled Inter 4.1 faces were not loaded.'}
        if($brand.Text -ne 'FLOW.' -or $run.GetType().FullName -ne 'Flow.FlowButton'){throw 'Unified brand/button types missing.'}
        $animationsBefore=[Flow.ThemeControls]::ActiveAnimations
        $probeBrand=New-Object Flow.FlowBrand
        try{
            $probeBrand.Font=Get-FlowFont 28 -Heading
            $probeBrand.StartAnimation()
            if([Flow.ThemeControls]::MotionEnabled -and -not $probeBrand.Animating){throw 'Brand animation not started.'}
        }finally{$probeBrand.Dispose()}
        if([Flow.ThemeControls]::ActiveAnimations -ne $animationsBefore){throw 'Brand timer not released.'}
        $themeTabs=New-Object Flow.FlowTabs
        try{
            $themeTabs.Font=Get-FlowFont
            $themeTabs.Width=600
            [void]$themeTabs.TabPages.Add('История')
            [void]$themeTabs.TabPages.Add('Правила фонового запуска')
            $themeTabs.ApplyTheme()
            if($themeTabs.ItemSize.Width -lt [Windows.Forms.TextRenderer]::MeasureText($themeTabs.TabPages[1].Text,$themeTabs.Font).Width){throw 'Tab label clipped.'}
        }finally{$themeTabs.Dispose()}
        [IO.File]::WriteAllText((Join-Path $fixture 'example.txt'),'FLOW smoke fixture')
        [IO.File]::WriteAllText((Join-Path $fixture 'example-copy.txt'),'FLOW smoke fixture')
        [IO.File]::WriteAllBytes((Join-Path $fixture 'example.png'),[byte[]]@(1,2,3,4))
        [IO.File]::WriteAllText((Join-Path $fixture 'example.html'),'<html><body>FLOW</body></html>')
        [IO.File]::WriteAllBytes((Join-Path $fixture 'near-a.bin'),(New-Object byte[] 1048576))
        [IO.File]::WriteAllBytes((Join-Path $fixture 'near-b.bin'),(New-Object byte[] 1048577))
        $systemFixture = Join-Path $fixture 'pagefile.sys'
        [IO.File]::WriteAllText($systemFixture,'FLOW system-file fixture')
        [IO.File]::SetAttributes($systemFixture,([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System))
        $script:scanPath = $fixture
        $pathLabel.Text = $fixture
        $driveRoot = [IO.Path]::GetPathRoot($fixture)
        if (-not (Test-IsRootPath $driveRoot)) { throw 'Drive-root detection failed.' }
        if (Test-IsRootPath $fixture) { throw 'Regular-folder detection failed.' }
        if ((Get-FlowEventCategory ([pscustomobject]@{ProviderName='Microsoft-Windows-Kernel-Power';Id=41})) -ne 'Некорректное завершение работы') { throw 'Power event categorization failed.' }
        if ((Get-FlowEventCategory ([pscustomobject]@{ProviderName='Application Error';Id=1000})) -ne 'Сбой приложения') { throw 'Application event categorization failed.' }
        if ((Get-FlowEventCategory ([pscustomobject]@{ProviderName='Microsoft-Windows-WindowsUpdateClient';Id=20})) -ne 'Обновления Windows') { throw 'Windows Update event categorization failed.' }
        $eventMessage=Get-FlowEventMessagePreview ([pscustomobject]@{Message=($env:USERPROFILE+'\FLOW-test'+[Environment]::NewLine+'second line')})
        if ($eventMessage -notmatch '%USERPROFILE%' -or $eventMessage -match '[\r\n]' -or $eventMessage.Length -gt 300) { throw 'Event message redaction/preview failed.' }
        $preset.SelectedIndex = 4
        if ($checks.CheckedIndices.Count -ne 1 -or $checks.CheckedIndices[0] -ne 10) { throw 'Event preset selection failed.' }
        $gpuFixture=@(Convert-FlowNvidiaCsv '0, NVIDIA Test GPU, 51, 1800, 9000, 16384, 1024, 0')
        if ($gpuFixture.Count -ne 1 -or $gpuFixture[0].MemoryTotal -ne 16384 -or $gpuFixture[0].Utilization -ne 0) { throw 'NVIDIA parser lost capacity or zero.' }
        $gpuMissing=@(Convert-FlowNvidiaCsv '1, Test, N/A, [Not Supported], N/A, N/A, N/A, N/A')
        if ($gpuMissing.Count -ne 1 -or $null -ne $gpuMissing[0].Temperature -or $null -ne $gpuMissing[0].MemoryTotal) { throw 'NVIDIA missing value handling failed.' }
        $preset.SelectedIndex = 5
        if ($checks.CheckedIndices.Count -ne 1 -or $checks.CheckedIndices[0] -ne 11) { throw 'Hardware preset selection failed.' }
        $stamp=[datetime]::UtcNow
        $identityKey="42:$($stamp.Ticks)"
        $identityIndex=@{42=@($identityKey)}
        if ((Find-FlowAuditIdentity $identityIndex 42 $stamp) -ne $identityKey -or (Find-FlowAuditIdentity $identityIndex 42 ($stamp.AddSeconds(1))) -or (Find-FlowAuditIdentity $identityIndex 43 $stamp)) {throw 'Process identity lookup failed.'}
        $identityIndex[42]=@($identityKey,"42:$($stamp.AddTicks(1).Ticks)")
        if (Find-FlowAuditIdentity $identityIndex 42 $stamp) {throw 'Ambiguous process identity accepted.'}
        $miner=@(Get-FlowAuditSignals 'xmrig.exe' 'C:\Users\Test\Downloads\xmrig.exe' 'xmrig --url stratum+tcp://example.invalid:3333' 25 0)
        if ($miner.Count -lt 4 -or ($miner -join ' ') -notmatch 'майнинг') { throw 'Miner heuristic fixture failed.' }
        $ordinary=@(Get-FlowAuditSignals 'render.exe' 'C:\Program Files\Renderer\render.exe' '' 90 95)
        if ($ordinary.Count -ne 2 -or ($ordinary -join ' ') -match 'майнинг') { throw 'High load false-positive fixture failed.' }
        $spoof=@(Get-FlowAuditSignals 'svchost.exe' 'C:\Users\Test\Temp\svchost.exe' '' $null $null)
        if (($spoof -join ' ') -notmatch 'системного процесса') { throw 'System name spoof fixture failed.' }
        $preset.SelectedIndex = 6
        if ($checks.CheckedIndices.Count -ne 3 -or $checks.CheckedIndices[0] -ne 12 -or $checks.CheckedIndices[1] -ne 13 -or $checks.CheckedIndices[2] -ne 14) { throw 'Security preset selection failed.' }
        if ((Format-FlowEndpoint '::1' 443) -ne '[::1]:443' -or (Get-FlowAddressScope '::ffff:192.168.1.1') -ne 'частный' -or (Get-FlowAddressScope '100.64.1.2') -ne 'CGNAT') { throw 'Endpoint formatting or scope failed.' }
        $evidence=@(Read-FlowFileEvidence (Join-Path $fixture 'example.txt')) -join ' '
        $expectedHash=(Get-FileHash -LiteralPath (Join-Path $fixture 'example.txt') -Algorithm SHA256).Hash
        if ($evidence -notmatch $expectedHash -or $evidence -notmatch 'Authenticode:') { throw 'Local file evidence failed.' }
        Initialize-FlowOfflineTrust
        $trustCode=[Flow.OfflineTrust]::Verify((Join-Path $fixture 'example.txt'))
        if ($trustCode -notmatch '^[0-9A-F]{8}$' -or $trustCode -eq '00000000') { throw 'Unsigned fixture trust check failed.' }
        $preset.SelectedIndex = 1
        if ($checks.CheckedIndices.Count -ne 4 -or $checks.CheckedIndices[3] -ne 14) { throw 'Network preset selection failed.' }
        $preset.SelectedIndex = 3
        if ($checks.CheckedIndices.Count -ne $tasks.Count) { throw 'Full preset did not select every task.' }
        $form.Add_Shown({
            try {
                if ($script:flowPage -ne 'Overview' -or -not $dashboard.Page.Visible -or $root.Visible -or $dashboard.Values.Cpu.Text -ne 'н/д') {throw 'Dashboard startup state failed.'}
                $sample=[pscustomobject]@{Utc='fixture';Cpu=35;RamUsed=95;RamTotal=100;Disks=@([pscustomobject]@{Drive='C:\';Free=5;Total=100});Tunnel='Running';Zapret='Running'}
                Update-FlowDashboard $dashboard $sample
                if ($dashboard.Values.Cpu.Text -notmatch '35' -or $dashboard.Values.Ram.Text -notmatch '95' -or $dashboard.Values.Disk.Text -notmatch '5' -or $dashboard.Details.Text -notmatch 'менее 10%' -or $dashboard.Details.Text -notmatch 'Возможен конфликт') {throw 'Dashboard fixture values failed.'}
                $missing=Get-FlowDashboardView ([pscustomobject]@{Utc='fixture';Cpu=$null;RamUsed=$null;RamTotal=$null;Disks=@();Tunnel=$null;Zapret=$null})
                if ($missing.Cpu -ne 'н/д' -or $missing.Notes -notmatch 'неполная') {throw 'Dashboard missing values failed.'}
                $diagnostics.PerformClick()
                if ($script:flowPage -ne 'Diagnostics' -or -not $root.Visible -or $dashboard.Page.Visible) {throw 'Navigation to diagnostics failed.'}
                $overview.PerformClick()
                if ($script:flowPage -ne 'Overview' -or -not $dashboard.Page.Visible -or $root.Visible) {throw 'Navigation back failed.'}
                $diagnostics.PerformClick()
                $run.PerformClick()
                if ($overview.Enabled -or $automation.Enabled -or $dashboard.Refresh.Enabled) {throw 'Busy navigation was not disabled.'}
                if (-not $script:busy) { throw 'Run button did not start the workflow.' }
                $script:smokeRan = $true
                $watch.Start()
            } catch {
                $script:smokeError = $_.Exception.Message
                $form.Close()
            }
        })
        $watch.Add_Tick({
            if ([DateTime]::UtcNow -gt $deadline) {
                $script:smokeError = 'Workflow timed out.'
                $form.Close()
                return
            }
            if (-not $script:busy) {
                try {
                    if (-not $overview.Enabled -or -not $automation.Enabled) {throw 'Navigation was not restored.'}
                    if ($script:failed -ne 0) { throw "Diagnostic failures: $script:failed" }
                    if ($script:position -ne $tasks.Count) { throw 'Not all steps executed.' }
                    if ($output.Text -notmatch 'example\.txt' -or $output.Text -notmatch 'example\.png') { throw 'Missing fixture files in report.' }
                    if ($output.Text -notmatch 'Документы' -or $output.Text -notmatch 'Изображения' -or $output.Text -notmatch 'Веб') { throw 'Incorrect file grouping.' }
                    if ($output.Text -notmatch 'Одинаковое содержимое' -or $output.Text -notmatch 'example-copy\.txt') { throw 'SHA-256 duplicate detection failed.' }
                    if ($output.Text -notmatch 'Одинаково округляются, но различаются по числу байт' -or $output.Text -notmatch 'near-a\.bin' -or $output.Text -notmatch 'near-b\.bin') { throw 'Exact-size duplicate explanation failed.' }
                    if ($output.Text -notmatch 'Память по приложениям' -or $output.Text -notmatch 'DNS example\.com') { throw 'New diagnostic steps are missing.' }
                    if ($output.Text -notmatch ([regex]::Escape("FLOW. / Windows $script:FlowVersion / ")) -or $output.Text -notmatch 'Последняя загрузка Windows') { throw 'Report version or boot-time label missing.' }
                    if ($output.Text -notmatch 'Загрузка CPU \(оценка WMI\)' -or $output.Text -notmatch 'WinDivert:' -or $output.Text -notmatch 'Итоговая метрика') { throw 'CPU, WinDivert or effective-route diagnostics are missing.' }
                    if ($output.Text -notmatch 'Пропущено системных/служебных файлов: 1' -or $output.Text -notmatch '\d{2}\.\d{2}\.\d{4}') { throw 'System-file filtering or date formatting failed.' }
                    if ($output.Text -notmatch 'События Windows за последние 7 дней' -or $output.Text -notmatch 'Записей в выборке:') { throw 'Event report missing.' }
                    if ($output.Text -notmatch 'Паспорт оборудования \(CIM / SMBIOS' -or $output.Text -notmatch 'МОДУЛИ ОПЕРАТИВНОЙ ПАМЯТИ' -or $output.Text -notmatch 'ФИЗИЧЕСКИЕ НАКОПИТЕЛИ') { throw 'Hardware report missing.' }
                    if ($output.Text -notmatch 'АУДИТ АВТОЗАПУСКА' -or $output.Text -notmatch 'ПРОВЕРКА ПОДОЗРИТЕЛЬНЫХ ПРОЦЕССОВ' -or $output.Text -notmatch 'Покрытие: путь') { throw 'Security report missing.' }
                    if ($output.Text -notmatch 'СОЕДИНЕНИЯ И ПОРТЫ' -or $output.Text -notmatch 'IPv6 / адреса') { throw 'Network inventory missing.' }
                    if ($script:runHistory.Count -ne 1 -or $script:runHistory[0].Result -ne 'Выполнение завершено' -or $script:runHistory[0].Errors -ne 0) { throw 'Session history was not recorded correctly.' }
                    if (@([IO.Directory]::GetFiles($fixture)).Count -ne 7) { throw 'Fixture files changed.' }
                } catch { $script:smokeError = $_.Exception.Message }
                $form.Close()
            }
        })
        [void]$form.ShowDialog()
        Write-Output $output.Text
        if (-not $script:smokeRan) { throw 'UI did not start the test.' }
        if ($script:smokeError) { throw $script:smokeError }
        Write-Output 'FLOW smoke test passed: dashboard, navigation, all 15 tasks and local evidence checks.'
    } finally {
        $watch.Stop()
        $watch.Dispose()
        foreach ($name in @('example.txt','example-copy.txt','example.png','example.html','near-a.bin','near-b.bin','pagefile.sys')) {
            [IO.File]::Delete((Join-Path $fixture $name))
        }
        [IO.Directory]::Delete($fixture)
        $form.Dispose()
    }
    return
}
