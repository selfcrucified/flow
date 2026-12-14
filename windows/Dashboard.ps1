# FLOW. Dashboard formatting, no automatic sampling or filesystem writes.
function Get-FlowDashboardView($Snapshot) {
    $cpu='н/д';$ram='н/д';$disk='н/д';$network='н/д'
    $notes=New-Object 'System.Collections.Generic.List[string]'
    $lines=New-Object 'System.Collections.Generic.List[string]'
    if (Test-FlowNumber $Snapshot.Cpu 0 100) {$cpu=('{0:N0} %' -f $Snapshot.Cpu)}
    if ((Test-FlowNumber $Snapshot.RamTotal 1 1e15) -and (Test-FlowNumber $Snapshot.RamUsed 0 $Snapshot.RamTotal)) {
        $percent=100.0*$Snapshot.RamUsed/$Snapshot.RamTotal
        $ram=('{0:N0} %' -f $percent)
        $lines.Add("RAM: $(Format-Size $Snapshot.RamUsed) / $(Format-Size $Snapshot.RamTotal)")
        if ($percent -ge 90) {$notes.Add('RAM: занято 90% или больше. Проверь приложения и доступную память; это не диагноз.')}
    }
    $valid=0
    foreach ($d in @($Snapshot.Disks)) {
        if (-not (Test-FlowNumber $d.Total 1 1e16) -or -not (Test-FlowNumber $d.Free 0 $d.Total)) {continue}
        $valid++
        $pct=100.0*$d.Free/$d.Total
        $lines.Add(('{0}   {1:N1}% свободно   {2} / {3}' -f $d.Drive,$pct,(Format-Size $d.Free),(Format-Size $d.Total)))
        if ($pct -lt 10) {$notes.Add("Диск $($d.Drive): менее 10% свободного места.")}
        if ($d.Drive -eq 'C:\') {$disk=('{0:N1} %' -f $pct)}
    }
    $tunnel=if ($Snapshot.Tunnel) {[string]$Snapshot.Tunnel} else {'н/д'}
    $zap=if ($Snapshot.Zapret) {[string]$Snapshot.Zapret} else {'н/д'}
    $network=switch ($tunnel) {'Running' {'Активна'} 'NotRunning' {'Остановлена'} 'NotDetected' {'Не найдена'} default {'н/д'}}
    $lines.Add("Службы VPN: $tunnel | Zapret: $zap")
    $lines.Add('Состояние служб не подтверждает доступность сети или прохождение трафика через VPN.')
    if ($tunnel -eq 'Running' -and $zap -eq 'Running') {$notes.Add('VPN и Zapret запущены одновременно. Возможен конфликт; проверь маршруты.')}
    if ($cpu -eq 'н/д' -or $ram -eq 'н/д' -or $disk -eq 'н/д' -or $network -eq 'н/д' -or $zap -eq 'н/д') {$notes.Add('Часть данных недоступна. Сводка неполная.')}
    if ($notes.Count -eq 0) {$notes.Add('Пороговых предупреждений нет. Это не полная проверка безопасности или оборудования.')}
    [pscustomobject]@{Cpu=$cpu;Ram=$ram;Disk=$disk;Network=$network;Details=($lines.ToArray() -join [Environment]::NewLine);Notes=($notes.ToArray() -join [Environment]::NewLine);Stamp=[string]$Snapshot.Utc}
}
# Dashboard is constructed separately from navigation and diagnostic runner.
function New-FlowDashboard {
    $page=New-Object Windows.Forms.TableLayoutPanel
    $page.Dock='Fill';$page.ColumnCount=1;$page.RowCount=6
    $page.Padding=New-Object Windows.Forms.Padding(12)
    [void]$page.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    foreach ($h in @(46,36,112,30)) {[void]$page.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$h)))}
    [void]$page.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
    [void]$page.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',44)))
    $heading=New-Label 'Обзор компьютера'
    $heading.Font=New-Object Drawing.Font('Segoe UI',21);$heading.ForeColor=$fg
    $page.Controls.Add($heading,0,0)
    $stamp=New-Label 'Снимок ещё не получен. Нажми «Обновить».'
    $stamp.AutoSize=$false;$stamp.Dock='Fill'
    $page.Controls.Add($stamp,0,1)
    $cards=New-Object Windows.Forms.TableLayoutPanel
    $cards.Dock='Fill';$cards.ColumnCount=4;$cards.RowCount=1
    foreach ($i in 1..4) {[void]$cards.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',25)))}
    $values=@{}
    $index=0
    foreach ($entry in @(@('Cpu','CPU'),@('Ram','RAM'),@('Disk','C: / свободно'),@('Network','Служба VPN'))) {
        $card=New-Object Windows.Forms.TableLayoutPanel
        $card.BackColor=$panel;$card.Dock='Fill';$card.ColumnCount=1;$card.RowCount=2
        $card.Padding=New-Object Windows.Forms.Padding(10)
        [void]$card.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',28)))
        [void]$card.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
        $caption=New-Label $entry[1]
        $value=New-Label 'н/д';$value.Font=New-Object Drawing.Font('Segoe UI',18);$value.ForeColor=$fg;$value.AutoSize=$false;$value.Dock='Fill'
        $card.Controls.Add($caption,0,0);$card.Controls.Add($value,0,1)
        $cards.Controls.Add($card,$index,0);$values[$entry[0]]=$value;$index++
    }
    $page.Controls.Add($cards,0,2)
    $page.Controls.Add((New-Label 'СОСТОЯНИЕ / ПОРОГОВЫЕ ПРЕДУПРЕЖДЕНИЯ'),0,3)
    $details=New-Object Windows.Forms.TextBox
    $details.Dock='Fill';$details.Multiline=$true;$details.ReadOnly=$true;$details.ScrollBars='Vertical'
    $details.BackColor=$panel;$details.ForeColor=$fg
    $details.Text='Локальный снимок по запросу. Не сохраняется автоматически.'
    $page.Controls.Add($details,0,4)
    $refresh=New-Button 'Обновить снимок' 160
    $refresh.BackColor=$accent
    $page.Controls.Add($refresh,0,5)
    [pscustomobject]@{Page=$page;Stamp=$stamp;Values=$values;Details=$details;Refresh=$refresh}
}
function Update-FlowDashboard($Dashboard,$Snapshot) {
    $view=Get-FlowDashboardView $Snapshot
    foreach ($key in $Dashboard.Values.Keys) {$Dashboard.Values[$key].Text=$view.$key}
    $Dashboard.Stamp.Text="Снимок UTC: $($view.Stamp)"
    $Dashboard.Details.Text=$view.Details+$NL+$NL+$view.Notes
}
