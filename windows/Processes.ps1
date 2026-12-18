# FLOW. Process inspector / read only.
function Get-FlowCpuDelta($previous,$current,[double]$elapsed,[int]$logical) {
    if ($null -eq $previous -or $null -eq $current -or $elapsed -le 0 -or $logical -le 0 -or $current -lt $previous) { return $null }
    return [Math]::Min(100.0,100.0*($current-$previous)/$elapsed/$logical)
}
function Show-FlowProcesses {
    param([System.Windows.Forms.Form]$Owner,[switch]$Test)
    $win = New-Object Windows.Forms.Form
    $win.Text = "FLOW. / Процессы $script:FlowVersion"
    $win.StartPosition = 'CenterScreen'
    $win.Size = New-Object Drawing.Size(1120,740)
    $win.MinimumSize = New-Object Drawing.Size(820,520)
    $win.BackColor = $bg
    $win.ForeColor = $fg
    $win.Font = New-Object Drawing.Font('Segoe UI',10)
    $win.AutoScaleMode = 'Dpi'
    $layout = New-Object Windows.Forms.TableLayoutPanel
    $layout.Dock = 'Fill'
    $layout.Padding = New-Object Windows.Forms.Padding(12)
    $layout.ColumnCount = 1
    $layout.RowCount = 5
    [void]$layout.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    foreach ($h in @(44,46,68)) { [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$h))) }
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',46)))
    $win.Controls.Add($layout)
    $heading = New-Label 'FLOW.  /  PROCESSES'
    $heading.Font = New-Object Drawing.Font('Segoe UI',18)
    $heading.ForeColor = $fg
    $heading.Anchor = 'Left'
    $layout.Controls.Add($heading,0,0)
    $bar = New-Object Windows.Forms.FlowLayoutPanel
    $bar.Dock = 'Fill'
    $bar.WrapContents = $false
    $filter = New-Object Windows.Forms.TextBox
    $filter.Width = 180
    $filter.BackColor = $panel
    $filter.ForeColor = $fg
    $filter.Margin = New-Object Windows.Forms.Padding(4,9,8,0)
    $filterLabel = New-Label 'Поиск имени / PID'
    $filterLabel.Margin = New-Object Windows.Forms.Padding(4,10,2,0)
    $group = New-Object Windows.Forms.CheckBox
    $group.Text = 'Группировать'
    $group.AutoSize = $true
    $group.ForeColor = $fg
    $group.Margin = New-Object Windows.Forms.Padding(6,10,6,0)
    $pause = New-Button 'Пауза' 115
    $bar.Controls.AddRange(@($filterLabel,$filter,$group,$pause))
    $layout.Controls.Add($bar,0,1)
    $self = New-Object Windows.Forms.Label
    $self.Dock = 'Fill'
    $self.BackColor = $panel
    $self.ForeColor = $fg
    $self.Padding = New-Object Windows.Forms.Padding(8)
    $self.Text = 'FLOW / ожидание измерения собственного процесса'
    $layout.Controls.Add($self,0,2)
    $grid = New-Object Windows.Forms.DataGridView
    $grid.Dock = 'Fill'
    $grid.BackgroundColor = $bg
    $grid.BorderStyle = 'None'
    $grid.ReadOnly = $true
    $grid.AllowUserToAddRows = $false
    $grid.AllowUserToDeleteRows = $false
    $grid.AllowUserToResizeRows = $false
    $grid.RowHeadersVisible = $false
    $grid.MultiSelect = $false
    $grid.SelectionMode = 'FullRowSelect'
    $grid.AutoGenerateColumns = $true
    $grid.AutoSizeColumnsMode = 'Fill'
    $grid.EnableHeadersVisualStyles = $false
    $grid.ColumnHeadersDefaultCellStyle.BackColor = $panel
    $grid.ColumnHeadersDefaultCellStyle.ForeColor = $fg
    $grid.DefaultCellStyle.BackColor = $bg
    $grid.DefaultCellStyle.ForeColor = $fg
    $grid.DefaultCellStyle.SelectionBackColor = $accent
    $grid.DefaultCellStyle.SelectionForeColor = $onPrimary
    $grid.DefaultCellStyle.NullValue = 'н/д'
    $grid.GridColor = $panel
    $layout.Controls.Add($grid,0,3)
    $foot = New-Label 'CPU: доля всех логических процессоров. Рабочий набор включает общие страницы. Private — выделенная частная память, не только RAM.'
    $foot.AutoSize = $false
    $foot.Dock = 'Fill'
    $layout.Controls.Add($foot,0,4)
    $sampleClock=[Diagnostics.Stopwatch]::StartNew()
    $state = @{ Previous=@{}; PreviousTime=$null; Rows=@(); Pending=$null; Pipe=$null; Count=0; Paused=$false; Next=0.0; Error=$null; Deadline=[DateTime]::UtcNow.AddSeconds(75); Sort='CPU'; Direction='DESC'; Rendering=$false; Generation=0; PendingGeneration=-1 }
    $hostPid = $PID
    $logical = [Environment]::ProcessorCount
    $worker = {
        $rows = New-Object 'System.Collections.Generic.List[object]'
        foreach ($p in [Diagnostics.Process]::GetProcesses()) {
            try {
                $id = $p.Id
                if ($id -eq 0) { continue } # Idle is not actual application CPU.
                $name=$p.ProcessName
                $started=$null; $cpu=$null; $working=$null; $private=$null
                try { $started=$p.StartTime.ToUniversalTime().Ticks; $cpu=$p.TotalProcessorTime.TotalSeconds } catch {}
                try { $working=[long]$p.WorkingSet64 } catch {}
                try { $private=[long]$p.PrivateMemorySize64 } catch {}
                [void]$rows.Add([pscustomobject]@{ Id=$id; Name=$name; Started=$started; CpuSeconds=$cpu; Working=$working; Private=$private })
            } catch {} finally { $p.Dispose() }
        }
        # Return one envelope even when zero processes were accessible.
        [pscustomobject]@{ Rows=$rows.ToArray(); SampleTime=[Diagnostics.Stopwatch]::GetTimestamp()/[double][Diagnostics.Stopwatch]::Frequency }
    }
    function Update-FlowProcessGrid {
        $state.Rendering=$true
        try {
            $selectedKey=$null;$topKey=$null
            if ($grid.Columns.Contains('Identity') -and $grid.SelectedRows.Count -eq 1) {$selectedKey=[string]$grid.SelectedRows[0].Cells['Identity'].Value}
            if ($grid.Columns.Contains('Identity') -and $grid.FirstDisplayedScrollingRowIndex -ge 0) {$topKey=[string]$grid.Rows[$grid.FirstDisplayedScrollingRowIndex].Cells['Identity'].Value}
            $table=New-Object Data.DataTable
            foreach ($spec in @(@('Identity',[string]),@('Name',[string]),@('PID',[int]),@('Count',[int]),@('CPU',[double]),@('Working',[double]),@('Private',[double]))) {
                [void]$table.Columns.Add([string]$spec[0],[type]$spec[1])
            }
            $needle=$filter.Text.Trim()
            $items=@($state.Rows | Where-Object {
                -not $needle -or $(if ($needle -match '^\d+$') {[string]$_.Id -eq $needle} else {$_.Name.IndexOf($needle,[StringComparison]::OrdinalIgnoreCase) -ge 0})
            })
            if ($group.Checked) {
                $items=@($items | Group-Object Name | ForEach-Object {
                    $members=@($_.Group)
                    $cpuKnown=@($members | Where-Object { $null -ne $_.CPU })
                    $workKnown=@($members | Where-Object { $null -ne $_.Working })
                    $privKnown=@($members | Where-Object { $null -ne $_.Private })
                    [pscustomobject]@{ Identity=('group:'+$_.Name); Name=$_.Name; Id=$null; Count=$members.Count
                        CPU=$(if ($cpuKnown.Count -eq $members.Count) { ($cpuKnown | Measure-Object CPU -Sum).Sum } else { $null })
                        Working=$(if ($workKnown.Count -eq $members.Count) { ($workKnown | Measure-Object Working -Sum).Sum } else { $null })
                        Private=$(if ($privKnown.Count -eq $members.Count) { ($privKnown | Measure-Object Private -Sum).Sum } else { $null }) }
                })
            }
            foreach ($item in $items) {
                $row=$table.NewRow()
                if ($item.Identity) {$row.Identity=[string]$item.Identity}
                $row.Name=[string]$item.Name
                if ($null -ne $item.Id) { $row.PID=[int]$item.Id }
                $row.Count=[int]$item.Count
                if ($null -ne $item.CPU) { $row.CPU=[Math]::Round([double]$item.CPU,2) }
                if ($null -ne $item.Working) { $row.Working=[Math]::Round($item.Working/1MB,1) }
                if ($null -ne $item.Private) { $row.Private=[Math]::Round($item.Private/1MB,1) }
                [void]$table.Rows.Add($row)
            }
            $old=$grid.DataSource
            $table.DefaultView.Sort="$($state.Sort) $($state.Direction)"
            $grid.DataSource=$table
            if ($old -is [Data.DataTable]) { $old.Dispose() }
            $grid.Columns['Identity'].Visible=$false
            $grid.Columns['Name'].HeaderText='Процесс'
            $grid.Columns['Name'].FillWeight=220
            $grid.Columns['PID'].Visible=-not $group.Checked
            $grid.Columns['Count'].Visible=$group.Checked
            $grid.Columns['Count'].HeaderText='Процессов'
            $grid.Columns['CPU'].HeaderText='CPU, %'
            $grid.Columns['CPU'].DefaultCellStyle.Format='N2'
            $grid.Columns['Working'].HeaderText='Рабочий набор, МБ'
            $grid.Columns['Working'].DefaultCellStyle.Format='N1'
            $grid.Columns['Private'].HeaderText='Private, МБ'
            $grid.Columns['Private'].DefaultCellStyle.Format='N1'
            foreach ($col in $grid.Columns) { $col.SortMode='Programmatic' }
            $grid.Columns[$state.Sort].HeaderCell.SortGlyphDirection=if ($state.Direction -eq 'ASC') {'Ascending'} else {'Descending'}
            $grid.ClearSelection()
            foreach ($gridRow in $grid.Rows) {
                $key=[string]$gridRow.Cells['Identity'].Value
                if ($selectedKey -and $key -ceq $selectedKey) {$gridRow.Selected=$true}
                if ($topKey -and $key -ceq $topKey) {try {$grid.FirstDisplayedScrollingRowIndex=$gridRow.Index}catch{}}
            }
        } finally { $state.Rendering=$false }
    }
    function Accept-FlowProcessSample($envelope) {
        $now=[double]$envelope.SampleTime
        $elapsed=if ($null -ne $state.PreviousTime) { $now-$state.PreviousTime } else { 0 }
        $next=@{}
        $rows=foreach ($r in $envelope.Rows) {
            $key=if ($null -ne $r.Started) { "$($r.Id):$($r.Started)" } else { $null }
            $cpu=$null
            if ($key -and $null -ne $r.CpuSeconds) {
                if ($state.Previous.ContainsKey($key)) { $cpu=Get-FlowCpuDelta $state.Previous[$key] $r.CpuSeconds $elapsed $logical }
                $next[$key]=$r.CpuSeconds
            }
            [pscustomobject]@{ Identity=$key; Id=$r.Id; Name=$r.Name; CPU=$cpu; Count=1; Working=$r.Working; Private=$r.Private }
        }
        $state.Previous=$next
        $state.PreviousTime=$now
        $state.Rows=@($rows)
        $state.Count++
        $own=$state.Rows | Where-Object Id -eq $hostPid | Select-Object -First 1
        if ($own) {
            $cpuText=if ($null -eq $own.CPU) {'н/д'} else {'{0:N2} %' -f $own.CPU}
            $ramText=if ($null -eq $own.Working) {'н/д'} else {'{0:N1} МБ' -f ($own.Working/1MB)}
            $privateText=if ($null -eq $own.Private) {'н/д'} else {'{0:N1} МБ' -f ($own.Private/1MB)}
            $self.Text="FLOW / PID $hostPid   |   CPU $cpuText   |   RAM $ramText   |   Private $privateText"
        } else { $self.Text='FLOW / собственный процесс недоступен' }
        $foot.Text="$(Get-Date -Format 'HH:mm:ss') | $($state.Rows.Count) процессов | CPU — доля всех логических процессоров; рабочий набор включает общую RAM; Private — выделенная частная память."
        Update-FlowProcessGrid
    }
    $filter.Add_TextChanged({ Update-FlowProcessGrid })
    $group.Add_CheckedChanged({
        if ($group.Checked -and $state.Sort -eq 'PID') { $state.Sort='CPU'; $state.Direction='DESC' }
        if (-not $group.Checked -and $state.Sort -eq 'Count') { $state.Sort='CPU'; $state.Direction='DESC' }
        Update-FlowProcessGrid
    })
    $grid.Add_ColumnHeaderMouseClick({
        param($sender,$e)
        if ($state.Rendering -or $e.ColumnIndex -lt 0) { return }
        $name=$grid.Columns[$e.ColumnIndex].DataPropertyName
        if ($name -notin @('Name','PID','Count','CPU','Working','Private')) { return }
        if ($state.Sort -eq $name) { $state.Direction=if ($state.Direction -eq 'ASC') {'DESC'} else {'ASC'} }
        else { $state.Sort=$name; $state.Direction=if ($name -eq 'Name') {'ASC'} else {'DESC'} }
        Update-FlowProcessGrid
    })
    $pause.Add_Click({
        $state.Paused=-not $state.Paused
        $state.Generation++
        $state.Previous=@{}; $state.PreviousTime=$null
        $pause.Text=if ($state.Paused) {'Продолжить'} else {'Пауза'}
        if ($state.Paused) { $foot.Text='Пауза / новые измерения не запускаются' }
    })
    $runspace=[System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace()
    $runspace.ThreadOptions='ReuseThread'
    $runspace.Open()
    $tick=New-Object Windows.Forms.Timer
    $tick.Interval=250
    $tick.Add_Tick({
        try {
            if ($state.Pending -and $state.Pending.IsCompleted) {
                try {
                    $value=@($state.Pipe.EndInvoke($state.Pending))
                    if ($value.Count -ne 1) { throw 'Unexpected process sample.' }
                    if (-not $state.Paused -and $state.PendingGeneration -eq $state.Generation) { Accept-FlowProcessSample $value[0] }
                } finally {
                    $state.Pipe.Dispose(); $state.Pipe=$null; $state.Pending=$null
                    $state.Next=$sampleClock.Elapsed.TotalSeconds+2
                }
            }
            if ($Test -and $state.Count -ge 2) {
                $own=$state.Rows | Where-Object Id -eq $hostPid | Select-Object -First 1
                if (-not $own -or $null -eq $own.CPU -or $null -eq $own.Working -or $grid.Rows.Count -lt 1) { throw 'Self metrics or grid missing.' }
                $filter.Text=[string]$hostPid
                if ($grid.Rows.Count -ne 1) { throw 'PID filter failed.' }
                $grid.Rows[0].Selected=$true
                $identity=[string]$grid.Rows[0].Cells['Identity'].Value
                Update-FlowProcessGrid
                if (-not $identity -or $grid.SelectedRows.Count -ne 1 -or [string]$grid.SelectedRows[0].Cells['Identity'].Value -cne $identity) {throw 'Process selection not preserved.'}
                $group.Checked=$true
                if ($grid.Rows.Count -ne 1 -or $grid.Columns['PID'].Visible) { throw 'Grouping failed.' }
                $pause.PerformClick()
                if (-not $state.Paused) { throw 'Pause failed.' }
                $win.Close(); return
            }
            if ($Test -and [DateTime]::UtcNow -gt $state.Deadline) { throw 'Process inspector timed out.' }
            if (-not $state.Paused -and -not $state.Pending -and $sampleClock.Elapsed.TotalSeconds -ge $state.Next) {
                $state.Pipe=[PowerShell]::Create()
                $state.Pipe.Runspace=$runspace
                [void]$state.Pipe.AddScript($worker.ToString())
                $state.PendingGeneration=$state.Generation
                $state.Pending=$state.Pipe.BeginInvoke()
            }
        } catch {
            $state.Error=$_.Exception.Message
            $foot.Text="Ошибка измерения: $($state.Error)"
            if ($Test) { $win.Close() }
            else {
                if ($state.Pipe) { $state.Pipe.Dispose() }
                $state.Pipe=$null; $state.Pending=$null
                $state.Next=$sampleClock.Elapsed.TotalSeconds+5
            }
        }
    })
    $win.Add_Shown({ $tick.Start() })
    $win.Add_FormClosing({ $tick.Stop() })
    try {
        if ($Test) {
            if ((Get-FlowCpuDelta 10 12 1 4) -ne 50) { throw 'CPU normalization failed.' }
            if ($null -ne (Get-FlowCpuDelta 12 10 1 4)) { throw 'CPU reset handling failed.' }
        }
        Set-FlowFormTheme $win
        if ($Owner) { [void]$win.ShowDialog($Owner) } else { [void]$win.ShowDialog() }
        if ($Test) {
            if ($state.Error) { throw $state.Error }
            if ($state.Count -lt 2) { throw 'Process sample missing.' }
            Write-Output 'FLOW process inspector passed: CPU delta, two samples, self metrics, exact PID filter, selection, grouping, pause.'
        }
    } finally {
        $tick.Stop(); $tick.Dispose()
        if ($state.Pipe) {
            try { if ($state.Pending -and -not $state.Pending.IsCompleted) { $state.Pipe.Stop() } } catch {}
            $state.Pipe.Dispose()
        }
        $runspace.Dispose()
        $old=$grid.DataSource; $grid.DataSource=$null
        if ($old -is [Data.DataTable]) { $old.Dispose() }
        $win.Dispose()
    }
}
