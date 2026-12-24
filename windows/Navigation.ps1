# FLOW. Main shell and page navigation. Existing specialist windows retain their lifecycles.
$shell=New-Object Windows.Forms.TableLayoutPanel
$shell.Dock='Fill';$shell.ColumnCount=2;$shell.RowCount=1
$shell.Padding=New-Object Windows.Forms.Padding(8)
[void]$shell.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',184)))
[void]$shell.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
[void]$shell.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
$form.Controls.Add($shell)
$nav=New-Object Windows.Forms.FlowLayoutPanel
$nav.Dock='Fill';$nav.FlowDirection='TopDown';$nav.WrapContents=$false;$nav.AutoScroll=$true
$nav.BackColor=$header;$nav.Padding=New-Object Windows.Forms.Padding(8)
$shell.Controls.Add($nav,0,0)
$workspace=New-Object Windows.Forms.Panel
$workspace.Dock='Fill';$workspace.BackColor=$bg
$shell.Controls.Add($workspace,1,0)
$brand=New-Object Flow.FlowBrand
$brand.Font=Get-FlowFont 28 -Heading;$brand.ForeColor=$fg;$brand.Width=150;$brand.Height=48
$nav.Controls.Add($brand)
$form.Add_Shown({$brand.StartAnimation()})
$versionLabel=New-Label $script:FlowVersion
$nav.Controls.Add($versionLabel)
$nav.Controls.Add((New-Label '  СИСТЕМА'))
function New-FlowNavButton([string]$text) {
    $b=New-Button $text 150
    $b.Height=36;$b.TextAlign='MiddleLeft'
    $b.Padding=New-Object Windows.Forms.Padding(10,0,0,0)
    $b.BackColor=$panel
    $nav.Controls.Add($b)
    return $b
}
$overview=New-FlowNavButton 'Обзор'
$diagnostics=New-FlowNavButton 'Диагностика'
$monitor=New-FlowNavButton 'Мониторинг'
$processes=New-FlowNavButton 'Процессы'
$snapshots=New-FlowNavButton 'Снимки'
$storage=New-FlowNavButton 'Файлы'
$fileOps=New-FlowNavButton 'Перенос / откат'
$fileOps.Add_Click({try{Show-FlowSafeMoves -Owner $form}catch{[void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'FLOW.')}})
$nav.Controls.Add((New-Label '  СЦЕНАРИИ'))
$builder=New-FlowNavButton 'Конструктор'
$automation=New-FlowNavButton 'Автоматизация'
$background=New-FlowNavButton 'Фон / история'
$background.Add_Click({try{Show-FlowBackground -Owner $form}catch{[void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'FLOW.')}})
$nav.Controls.Add((New-Label '  Локально · без администратора'))
# Local optional mascot; the native PictureBox owns the GIF playback lifecycle.
$script:FlowShuntImage=$null
$shuntPicture=$null
$shuntPath=Join-Path $PSScriptRoot 'shunt-desktop.gif'
if(Test-Path -LiteralPath $shuntPath -PathType Leaf){
    try{
        $script:FlowShuntImage=[Drawing.Image]::FromFile($shuntPath)
        if(-not [Flow.ThemeControls]::MotionEnabled){
            $staticImage=[Drawing.Bitmap]::new($script:FlowShuntImage)
            $script:FlowShuntImage.Dispose()
            $script:FlowShuntImage=$staticImage
        }
        $shuntPicture=New-Object Windows.Forms.PictureBox
        $shuntPicture.Name='ShuntMascot'
        $shuntPicture.AccessibleName='Shunt HX Bureau'
        $shuntPicture.Size=New-Object Drawing.Size(48,48)
        $shuntPicture.SizeMode='Zoom'
        $shuntPicture.Margin=New-Object Windows.Forms.Padding(8,8,0,0)
        $shuntPicture.Image=$script:FlowShuntImage
        $nav.Controls.Add($shuntPicture)
        $form.Add_Disposed({if($script:FlowShuntImage){$script:FlowShuntImage.Dispose();$script:FlowShuntImage=$null}})
    }catch{
        if($shuntPicture){$shuntPicture.Dispose();$shuntPicture=$null}
        if($script:FlowShuntImage){$script:FlowShuntImage.Dispose();$script:FlowShuntImage=$null}
        Write-Verbose ('FLOW Shunt unavailable: '+$_.Exception.Message)
    }
}
$dashboard=New-FlowDashboard
$workspace.Controls.Add($dashboard.Page)
$script:flowPage='Overview'
function Show-FlowPage([string]$Page) {
    if ($Page -notin @('Overview','Diagnostics')) {throw 'Unknown FLOW page.'}
    $script:flowPage=$Page
    $dashboard.Page.Visible=($Page -eq 'Overview')
    $root.Visible=($Page -eq 'Diagnostics')
    if ($Page -eq 'Overview') {$dashboard.Page.BringToFront()} else {$root.BringToFront()}
    $overview.BackColor=if ($Page -eq 'Overview') {$accent} else {$panel}
    $overview.ForeColor=if ($Page -eq 'Overview') {$onPrimary} else {$fg}
    $diagnostics.BackColor=if ($Page -eq 'Diagnostics') {$accent} else {$panel}
    $diagnostics.ForeColor=if ($Page -eq 'Diagnostics') {$onPrimary} else {$fg}
}
$overview.Add_Click({if (-not $script:busy) {Show-FlowPage 'Overview'}})
$diagnostics.Add_Click({if (-not $script:busy) {Show-FlowPage 'Diagnostics'}})
$dashboard.Refresh.Add_Click({
    if ($script:busy) {return}
    $dashboard.Refresh.Enabled=$false
    try {
        $dashboard.Stamp.Text='Получение локального снимка...';$dashboard.Stamp.Refresh()
        Update-FlowDashboard $dashboard (Get-FlowSnapshot)
    } catch {
        foreach ($v in $dashboard.Values.Values) {$v.Text='н/д'}
        $dashboard.Stamp.Text='Снимок недоступен.'
        $dashboard.Details.Text=$_.Exception.Message
    } finally {$dashboard.Refresh.Enabled=$true}
})
$builder.Add_Click({
    try {
        $request=Show-FlowScenarioBuilder -Owner $form
        if ($request) {Start-FlowDiagnosticRun -Steps $request.Steps -Scenario 'Пользовательская цепочка'}
    } catch {[void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'FLOW. / Конструктор')}
})
$automation.Add_Click({
    try {Show-FlowAutomation -Owner $form}
    catch {[void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'FLOW. / Автоматизация')}
})
$storage.Add_Click({
    try {Show-FlowDiskScan -Owner $form}
    catch {[void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'FLOW. / Файлы')}
})
$snapshots.Add_Click({
    try {Show-FlowSnapshots -Owner $form}
    catch {[void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'FLOW. / Снимки')}
})
$processes.Add_Click({
    try {Show-FlowProcesses -Owner $form}
    catch {[void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'FLOW. / Процессы')}
})
$monitor.Add_Click({
    try {Show-FlowMonitor -Owner $form}
    catch {[void][Windows.Forms.MessageBox]::Show($form,$_.Exception.Message,'FLOW. / Мониторинг')}
})
