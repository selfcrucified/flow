# FLOW. live monitor / Windows PowerShell 5.1
# No writes, no external requests, no admin. One worker only while the window is open.
function Format-FlowNetworkRates([double]$RxMB,[double]$TxMB) {
    if ([Math]::Max($RxMB,$TxMB) -lt 0.1) {
        return ('↓ {0:N1}  ↑ {1:N1} КБ/с' -f ($RxMB*1024),($TxMB*1024))
    }
    return ('↓ {0:N2}  ↑ {1:N2} МБ/с' -f $RxMB,$TxMB)
}
# Rate graphs retain a readable, nonzero scale even when all samples are zero.
function Get-FlowRateAxis([object[]]$Samples,[double]$MinimumStep) {
    $peak=0.0
    foreach ($sample in @($Samples)) {
        if ($null -eq $sample) {continue}
        $v=[double]$sample
        if (-not [double]::IsNaN($v) -and -not [double]::IsInfinity($v) -and $v -gt $peak) {$peak=$v}
    }
    $target=[Math]::Max($MinimumStep,$peak/4.0)
    $power=[Math]::Pow(10,[Math]::Floor([Math]::Log10($target)))
    $step=$power*10
    foreach ($factor in @(1.0,2.0,2.5,5.0,10.0)) {
        if (($power*$factor) -ge ($target*(1-1e-12))) {$step=$power*$factor;break}
    }
    [pscustomobject]@{Maximum=4*$step;Interval=$step;Format='0.#####'}
}
function Show-FlowMonitor {
    param([System.Windows.Forms.Form]$Owner, [switch]$Test)
    if ($Test) {
        $low=Format-FlowNetworkRates 0.0008 0.0015
        $high=Format-FlowNetworkRates 12.5 3.25
        $zeroAxis=Get-FlowRateAxis @(0,$null,0) 0.01
        $tinyAxis=Get-FlowRateAxis @(0.00025,$null) 0.0001
        $busyAxis=Get-FlowRateAxis @(7.8,120.1) 0.01
        if ($zeroAxis.Maximum -lt 0.03999 -or $tinyAxis.Maximum -lt 0.00025 -or $busyAxis.Maximum -lt 120.1 -or $tinyAxis.Format -ne '0.#####') {throw 'Rate chart axis calculation failed.'}
        $gpuTest=@(Convert-FlowNvidiaCsv '0, NVIDIA Test GPU, 51, 1800, 9000, 16384, 1024, 0')
        if ($low -notmatch 'КБ/с' -or $high -notmatch 'МБ/с' -or $gpuTest.Count -ne 1 -or $gpuTest[0].Temperature -ne 51) {throw 'Network units or NVIDIA temperature parser failed.'}
    }
    Add-Type -AssemblyName System.Windows.Forms.DataVisualization
    # Prefer documented, non-privileged Win32 calls for fast CPU/RAM sampling.
    # If the local compiler or API is unavailable, keep the existing CIM fallback.
    $native = $null
    try {
        if (-not ('Flow.NativeMetrics' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace Flow {
    public sealed class NativeMetrics {
        [DllImport("kernel32.dll", SetLastError=true)]
        private static extern bool GetSystemTimes(out ulong idle, out ulong kernel, out ulong user);
        [StructLayout(LayoutKind.Sequential)]
        public struct Memory {
            public uint Length, Load;
            public ulong Total, Available, TotalPage, AvailablePage, TotalVirtual, AvailableVirtual, AvailableExtended;
        }
        [DllImport("kernel32.dll", SetLastError=true)]
        private static extern bool GlobalMemoryStatusEx(ref Memory status);
        private ulong i0, k0, u0;
        private bool ready;
        public double Cpu(bool reset) {
            ulong i,k,u;
            if (!GetSystemTimes(out i,out k,out u)) { ready=false; return double.NaN; }
            if (reset || !ready || i<i0 || k<k0 || u<u0) {
                i0=i; k0=k; u0=u; ready=true; return double.NaN;
            }
            double total=(double)(k-k0)+(double)(u-u0);
            double busy=total-(double)(i-i0);
            i0=i; k0=k; u0=u;
            return total>0 ? Math.Max(0,Math.Min(100,100*busy/total)) : double.NaN;
        }
        public Memory ReadMemory() {
            Memory m=new Memory(); m.Length=(uint)Marshal.SizeOf(typeof(Memory));
            if (!GlobalMemoryStatusEx(ref m)) throw new InvalidOperationException("Memory metrics unavailable");
            return m;
        }
    }
}
'@ -ErrorAction Stop
        }
        $native = New-Object Flow.NativeMetrics
    } catch { $native = $null }
    $win = New-Object Windows.Forms.Form
    $win.Text = "FLOW. / Мониторинг $script:FlowVersion"
    $win.StartPosition = 'CenterScreen'
    $win.Size = New-Object Drawing.Size(1140,790)
    $win.MinimumSize = New-Object Drawing.Size(900,640)
    $win.BackColor = $bg
    $win.ForeColor = $fg
    $win.Font = New-Object Drawing.Font('Segoe UI',10)
    $win.AutoScaleMode = 'Dpi'
    $layout = New-Object Windows.Forms.TableLayoutPanel
    $layout.Dock = 'Fill'
    $layout.Padding = New-Object Windows.Forms.Padding(12)
    $layout.ColumnCount = 2
    $layout.RowCount = 5
    foreach ($c in 1..2) { [void]$layout.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',50))) }
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',48)))
    foreach ($r in 1..3) { [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',33.333))) }
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',30)))
    $win.Controls.Add($layout)
    $head = New-Object Windows.Forms.FlowLayoutPanel
    $head.Dock = 'Fill'
    $head.WrapContents = $false
    $heading = New-Object Windows.Forms.Label
    $heading.Text = 'FLOW.  /  LIVE'
    $heading.Font = New-Object Drawing.Font('Segoe UI',18)
    $heading.ForeColor = $fg
    $heading.AutoSize = $true
    $heading.Margin = New-Object Windows.Forms.Padding(4,4,24,0)
    $pause = New-Button 'Пауза' 100
    $head.Controls.AddRange(@($heading,$pause))
    $layout.Controls.Add($head,0,0)
    $layout.SetColumnSpan($head,2)

    function New-MonitorCard([string]$name,[int]$col,[int]$row,[bool]$percent,[double]$rateStep=0.01) {
        $p = New-Object Windows.Forms.TableLayoutPanel
        $p.Dock = 'Fill'
        $p.BackColor = $panel
        $p.Padding = New-Object Windows.Forms.Padding(8)
        $p.ColumnCount = 1
        $p.RowCount = 3
        [void]$p.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
        [void]$p.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',21)))
        [void]$p.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',29)))
        [void]$p.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
        $label = New-Label $name
        $value = New-Object Windows.Forms.Label
        $value.Dock = 'Fill'
        $value.Font = New-Object Drawing.Font('Segoe UI',14)
        $value.ForeColor = $fg
        $value.Text = 'н/д'
        $p.Controls.Add($label,0,0)
        $p.Controls.Add($value,0,1)
        $chart = New-Object Windows.Forms.DataVisualization.Charting.Chart
        $chart.Dock = 'Fill'
        $chart.BackColor = $panel
        $area = New-Object Windows.Forms.DataVisualization.Charting.ChartArea('main')
        $area.BackColor = $bg
        $area.AxisX.Enabled = 'False'
        $area.AxisX.Minimum = 0
        $area.AxisX.Maximum = 59
        $area.AxisY.Minimum = 0
        if ($percent) { $area.AxisY.Maximum = 100; $area.AxisY.Interval = 25 }
        else {$axis=Get-FlowRateAxis @() $rateStep; $area.AxisY.Maximum=$axis.Maximum; $area.AxisY.Interval=$axis.Interval; $area.AxisY.LabelStyle.Format=$axis.Format}
        $area.AxisY.LabelStyle.ForeColor = $muted
        $area.AxisY.MajorGrid.LineColor = [Drawing.Color]::FromArgb(52,52,52)
        $area.AxisY.LineColor = $muted
        [void]$chart.ChartAreas.Add($area)
        $series = New-Object Windows.Forms.DataVisualization.Charting.Series('value')
        $series.ChartType = 'Line'
        $series.Color = [Drawing.Color]::FromArgb(220,100,110)
        $series.BorderWidth = 2
        $series.ChartArea = 'main'
        [void]$chart.Series.Add($series)
        $p.Controls.Add($chart,0,2)
        $layout.Controls.Add($p,$col,$row)
        return @{ Label=$label; Value=$value; Chart=$chart; Series=$series; RateStep=$(if ($percent) {0.0} else {$rateStep}); Samples=(New-Object 'System.Collections.Generic.List[object]') }
    }

    $cpuCard = New-MonitorCard 'ПРОЦЕССОР · %' 0 1 $true
    $ramCard = New-MonitorCard 'ОПЕРАТИВНАЯ ПАМЯТЬ · %' 1 1 $true
    $gpuCard = New-MonitorCard 'GPU · самый загруженный движок, %' 0 2 $true
    $diskCard = New-MonitorCard 'ДИСКИ · чтение + запись, МБ/с' 1 2 $false
    $netCard = New-MonitorCard 'СЕТЬ · самый активный интерфейс, график МБ/с' 0 3 $false 0.0001
    $details = New-Object Windows.Forms.TextBox
    $details.Dock = 'Fill'
    $details.Multiline = $true
    $details.ReadOnly = $true
    $details.ScrollBars = 'Vertical'
    $details.WordWrap = $true
    $details.BackColor = $panel
    $details.ForeColor = $fg
    $details.BorderStyle = 'None'
    $details.Font = New-Object Drawing.Font('Consolas',10)
    $details.Text = 'Получение данных...'
    $layout.Controls.Add($details,1,3)
    $foot = New-Label 'Только чтение · локальные измерения · до 60 точек'
    $foot.Anchor = 'Left'
    $layout.Controls.Add($foot,0,4)
    $layout.SetColumnSpan($foot,2)
    $sampleClock=[Diagnostics.Stopwatch]::StartNew()
    $state = @{ Pipe=$null; Pending=$null; ResetCpu=$true; Next=0.0; Generation=0; PendingGeneration=-1; Count=0; Paused=$false; Failure=$null; LastNet=''; LastGpu=$null; LastGpuSource=''; Deadline=[DateTime]::UtcNow.AddSeconds(90); FirstValid=$false; NativeSeen=$false }
    # Worker runs outside the UI thread. Each query is bounded and failure is represented as null.
    $worker = {
        param([bool]$extended,$native,[bool]$resetCpu)
        $ErrorActionPreference = 'Stop'
        $r = [ordered]@{ Cpu=$null; Ram=$null; Used=$null; Total=$null; Disk=$null; Rx=$null; Tx=$null; NetName=$null; Gpu=$null; Vram=$null; Thermal=$null; NvidiaCsv=$null; Extended=$extended; Details=$null; CpuSource='CIM'; RamSource='CIM' }
        if ($native) {
            try {
                $value = $native.Cpu($resetCpu)
                if (-not [double]::IsNaN($value)) { $r.Cpu=$value; $r.CpuSource='Win32' }
            } catch {}
            try {
                $m = $native.ReadMemory()
                if ($m.Total -gt 0) {
                    $r.Total=[double]$m.Total; $r.Used=[double]$m.Total-[double]$m.Available
                    $r.Ram=[Math]::Min(100,[Math]::Max(0,100*$r.Used/$r.Total)); $r.RamSource='Win32'
                }
            } catch {}
        }
        if ($null -eq $r.Cpu) { try {
            $p = Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -OperationTimeoutSec 3
            if ($null -ne $p.PercentProcessorTime) { $r.Cpu = [Math]::Min(100,[Math]::Max(0,[double]$p.PercentProcessorTime)) }
        } catch {} }
        if ($null -eq $r.Ram) { try {
            $os = Get-CimInstance Win32_OperatingSystem -OperationTimeoutSec 3
            $total = [double]$os.TotalVisibleMemorySize * 1024
            $used = $total - ([double]$os.FreePhysicalMemory * 1024)
            if ($total -gt 0) { $r.Total=$total; $r.Used=$used; $r.Ram=[Math]::Min(100,[Math]::Max(0,100*$used/$total)) }
        } catch {} }
        try {
            $disk = Get-CimInstance Win32_PerfFormattedData_PerfDisk_PhysicalDisk -Filter "Name='_Total'" -OperationTimeoutSec 3
            if ($null -ne $disk.DiskBytesPersec) { $r.Disk=[double]$disk.DiskBytesPersec/1MB }
        } catch {}
        try {
            $net = Get-CimInstance Win32_PerfFormattedData_Tcpip_NetworkInterface -OperationTimeoutSec 3 |
                Sort-Object BytesTotalPersec -Descending | Select-Object -First 1
            if ($net) {
                $r.NetName=[string]$net.Name
                $r.Rx=[double]$net.BytesReceivedPersec/1MB
                $r.Tx=[double]$net.BytesSentPersec/1MB
            }
        } catch {}
        if ($extended) {
            try {
                $engines = @(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -OperationTimeoutSec 3)
                if ($engines.Count -gt 0) {
                    # One engine can be represented by several processes; group by engine identity.
                    $groups = @($engines | Group-Object -Property { $_.Name -replace '^pid_\d+_','' } | ForEach-Object {
                        ($_.Group | Measure-Object UtilizationPercentage -Sum).Sum
                    })
                    if ($groups.Count -gt 0) { $r.Gpu=[Math]::Min(100,[Math]::Max(0,[double](($groups | Measure-Object -Maximum).Maximum))) }
                }
            } catch {}
            try {
                $mem = @(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUAdapterMemory -OperationTimeoutSec 3)
                if ($mem.Count -gt 0) { $r.Vram=[double](($mem | Measure-Object DedicatedUsage -Sum).Sum) }
            } catch {}
            # Same installed NVIDIA utility as the hardware report; fixed arguments, no shell, short timeout.
            $nvPaths=@((Join-Path ([Environment]::SystemDirectory) 'nvidia-smi.exe'))
            if ($env:ProgramFiles) { $nvPaths += (Join-Path $env:ProgramFiles 'NVIDIA Corporation\NVSMI\nvidia-smi.exe') }
            $nvPath=$nvPaths | Where-Object { [IO.File]::Exists($_) } | Select-Object -First 1
            if ($nvPath) {
                $nvProcess=$null
                try {
                    $nvInfo=New-Object Diagnostics.ProcessStartInfo
                    $nvInfo.FileName=$nvPath
                    $nvInfo.WorkingDirectory=[IO.Path]::GetDirectoryName($nvPath)
                    $nvInfo.Arguments='--query-gpu=index,name,temperature.gpu,clocks.current.graphics,clocks.current.memory,memory.total,memory.used,utilization.gpu --format=csv,noheader,nounits'
                    $nvInfo.UseShellExecute=$false
                    $nvInfo.CreateNoWindow=$true
                    $nvInfo.RedirectStandardOutput=$true
                    $nvInfo.RedirectStandardError=$true
                    $nvProcess=[Diagnostics.Process]::Start($nvInfo)
                    $nvOut=$nvProcess.StandardOutput.ReadToEndAsync()
                    $nvErr=$nvProcess.StandardError.ReadToEndAsync()
                    if ($nvProcess.WaitForExit(2000) -and $nvProcess.ExitCode -eq 0 -and $nvOut.Wait(500)) {
                        $r.NvidiaCsv=[string]$nvOut.Result
                    } elseif (-not $nvProcess.HasExited) {
                        try { $nvProcess.Kill() } catch {}
                    }
                } catch {} finally { if ($nvProcess) {$nvProcess.Dispose()} }
            }
            try {
                $zones = @(Get-CimInstance -Namespace root/wmi -ClassName MSAcpi_ThermalZoneTemperature -OperationTimeoutSec 3 |
                    Where-Object { $_.CurrentTemperature -gt 0 })
                if ($zones.Count -gt 0) {
                    $t = [double](($zones | Measure-Object CurrentTemperature -Maximum).Maximum)/10-273.15
                    if ($t -ge -20 -and $t -le 150) { $r.Thermal=$t }
                }
            } catch {}
            $lines = New-Object 'System.Collections.Generic.List[string]'
            [void]$lines.Add('ДИСКИ / свободно')
            foreach ($d in [IO.DriveInfo]::GetDrives()) {
                try {
                    if ($d.DriveType -eq 'Fixed' -and $d.IsReady) {
                        [void]$lines.Add(('{0}  {1:N1} / {2:N1} ГБ' -f $d.Name,($d.AvailableFreeSpace/1GB),($d.TotalSize/1GB)))
                    }
                } catch {}
            }
            [void]$lines.Add('')
            [void]$lines.Add('ПАМЯТЬ / приложения (рабочие наборы)')
            try {
                $apps = @(Get-Process -ErrorAction SilentlyContinue | Group-Object ProcessName | ForEach-Object {
                    [pscustomobject]@{Name=$_.Name; Bytes=($_.Group | Measure-Object WorkingSet64 -Sum).Sum}
                } | Sort-Object Bytes -Descending | Select-Object -First 5)
                foreach ($app in $apps) { [void]$lines.Add(('{0}  {1:N0} МБ' -f $app.Name,($app.Bytes/1MB))) }
            } catch {}
            [void]$lines.Add('')
            [void]$lines.Add('VPN / службы, не проверка трафика')
            try {
                $services = @(Get-Service -ErrorAction Stop | Where-Object { $_.Name -match 'amnezia|wireguard|zapret|hiddify' })
                if ($services.Count -eq 0) { [void]$lines.Add('Не обнаружены.') }
                foreach ($svc in $services) { [void]$lines.Add("$($svc.Name) | $($svc.Status)") }
            } catch { [void]$lines.Add('Сведения недоступны.') }
            $r.Details=$lines -join [Environment]::NewLine
        }
        [pscustomobject]$r
    }
    function Add-MonitorSample($card,$number) {
        $card.Samples.Add($number)
        if ($card.Samples.Count -gt 60) { $card.Samples.RemoveAt(0) }
        $card.Series.Points.Clear()
        $offset = 60 - $card.Samples.Count
        for ($i=0; $i -lt $card.Samples.Count; $i++) {
            $v = $card.Samples[$i]
            $idx = $card.Series.Points.AddXY(($offset+$i),$(if ($null -eq $v) { 0.0 } else { [double]$v }))
            if ($null -eq $v) { $card.Series.Points[$idx].IsEmpty = $true }
        }
        if ($card.RateStep -gt 0) {
            $axis=Get-FlowRateAxis ($card.Samples.ToArray()) $card.RateStep
            $area=$card.Chart.ChartAreas[0]
            $area.AxisY.Maximum=$axis.Maximum
            $area.AxisY.Interval=$axis.Interval
        }
    }
    function Set-MonitorSample($r) {
        $cpuCard.Value.Text = if ($null -eq $r.Cpu) { 'н/д' } else { '{0:N0} %' -f $r.Cpu }
        $ramCard.Value.Text = if ($null -eq $r.Ram) { 'н/д' } else { '{0:N0} % · {1:N1} / {2:N1} ГБ' -f $r.Ram,($r.Used/1GB),($r.Total/1GB) }
        $diskCard.Value.Text = if ($null -eq $r.Disk) { 'н/д' } else { '{0:N2} МБ/с' -f $r.Disk }
        Add-MonitorSample $cpuCard $r.Cpu
        Add-MonitorSample $ramCard $r.Ram
        Add-MonitorSample $diskCard $r.Disk
        if ($r.NetName -ne $state.LastNet) { $netCard.Samples.Clear(); $state.LastNet=$r.NetName }
        $netVal = if ($null -eq $r.Rx -or $null -eq $r.Tx) { $null } else { $r.Rx+$r.Tx }
        $netCard.Value.Text = if ($null -eq $netVal) { 'н/д' } else { Format-FlowNetworkRates $r.Rx $r.Tx }
        Add-MonitorSample $netCard $netVal
        if ($r.Extended) {
            $nvRows=@()
            if ($r.NvidiaCsv) { try { $nvRows=@(Convert-FlowNvidiaCsv $r.NvidiaCsv) } catch {} }
            $gpuSource=if ($null -ne $r.Gpu) {'WDDM'} else {'н/д'}
            $vramSource=if ($null -ne $r.Vram) {'WDDM'} else {'н/д'}
            if ($null -eq $r.Gpu -and $nvRows.Count -gt 0) {
                $nvUtil=@($nvRows | Where-Object {$null -ne $_.Utilization} | ForEach-Object {[double]$_.Utilization})
                if ($nvUtil.Count -gt 0) {$r.Gpu=[Math]::Min(100,[Math]::Max(0,[double](($nvUtil | Measure-Object -Maximum).Maximum)));$gpuSource='NVIDIA'}
            }
            if ($null -eq $r.Vram -and $nvRows.Count -gt 0) {
                $nvMem=@($nvRows | Where-Object {$null -ne $_.MemoryUsed} | ForEach-Object {[double]$_.MemoryUsed})
                if ($nvMem.Count -gt 0) {$r.Vram=(($nvMem | Measure-Object -Sum).Sum)*1MB;$vramSource='NVIDIA'}
            }
            if ($gpuSource -ne $state.LastGpuSource) {$gpuCard.Samples.Clear();$state.LastGpuSource=$gpuSource}
            $gpuCard.Label.Text=switch ($gpuSource) {'WDDM' {'GPU · самый загруженный движок, %'} 'NVIDIA' {'GPU · NVIDIA, макс. загрузка, %'} default {'GPU · источник недоступен'}}
            $state.LastGpu=$r.Gpu
            $gpuCard.Value.Text = if ($null -eq $r.Gpu) { 'н/д' } else { '{0:N0} %' -f $r.Gpu }
            Add-MonitorSample $gpuCard $r.Gpu
            $gpuMem = if ($null -eq $r.Vram) { 'н/д' } else { '{0:N0} МБ ({1})' -f ($r.Vram/1MB),$vramSource }
            $gpuTempValue=$null
            if ($nvRows.Count -gt 0) {
                $temps=@($nvRows | Where-Object {$null -ne $_.Temperature} | ForEach-Object {[double]$_.Temperature})
                if ($temps.Count -gt 0) {$gpuTempValue=($temps | Measure-Object -Maximum).Maximum}
            }
            $gpuTemp = if ($null -eq $gpuTempValue) { 'н/д' } else { '{0:N0} °C (nvidia-smi)' -f $gpuTempValue }
            $thermal = if ($null -eq $r.Thermal) { 'н/д' } else { '{0:N1} °C (ACPI, не температура CPU/GPU)' -f $r.Thermal }
            $gpuNames=@($nvRows | Where-Object {$_.Name} | Select-Object -ExpandProperty Name -Unique)
            $gpuName=if ($gpuNames.Count -gt 0) {$gpuNames -join '; '} else {'н/д'}
            $details.Text = "GPU: $gpuName$NL" + "Температура GPU: $gpuTemp$NL" + "VRAM: $gpuMem$NL" + "Температура ACPI: $thermal$NL" + "Температура CPU: н/д (нет надёжного источника)$NL$NL" + $r.Details
        }
        if ($r.CpuSource -eq 'Win32' -and $r.RamSource -eq 'Win32') { $state.NativeSeen=$true }
        $state.Count++
        if ($null -ne $r.Cpu -and $null -ne $r.Ram) { $state.FirstValid=$true }
        $iface = if ($r.NetName) { $r.NetName } else { 'н/д' }
        $foot.Text = "$(Get-Date -Format 'HH:mm:ss') | CPU/RAM: $($r.CpuSource)/$($r.RamSource) | сеть: $iface"
    }
    $runspace = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace()
    $runspace.ThreadOptions = 'ReuseThread'
    $runspace.Open()
    $tick = New-Object Windows.Forms.Timer
    $tick.Interval = 250
    $pause.Add_Click({
        $state.Paused = -not $state.Paused
        $pause.Text = if ($state.Paused) { 'Продолжить' } else { 'Пауза' }
        $state.ResetCpu = $true
        $state.Generation++
        if ($state.Paused) { $foot.Text='Пауза · новые измерения не запускаются' }
    })
    $tick.Add_Tick({
        try {
            if ($state.Pending -and $state.Pending.IsCompleted) {
                try {
                    $values = @($state.Pipe.EndInvoke($state.Pending))
                    if ($values.Count -eq 1) { if (-not $state.Paused -and $state.PendingGeneration -eq $state.Generation) { Set-MonitorSample $values[0] } }
                    else { $foot.Text='Измерение недоступно; повторная попытка.' }
                } finally {
                    $state.Pipe.Dispose()
                    $state.Pipe=$null
                    $state.Pending=$null
                    $state.Next=$sampleClock.Elapsed.TotalSeconds+2
                }
            }
            if ($Test -and $state.Count -ge 2) {
                if (-not $state.FirstValid -or $cpuCard.Samples.Count -ne 2 -or $ramCard.Series.Points.Count -ne 2 -or $gpuCard.Samples.Count -ne 1) { throw 'Monitor sample/chart assertion failed.' }
                $pause.PerformClick()
                if (-not $state.Paused -or $state.Generation -ne 1 -or -not $state.ResetCpu) {throw 'Monitor pause generation failed.'}
                $pause.PerformClick()
                if ($state.Paused -or $state.Generation -ne 2) {throw 'Monitor resume generation failed.'}
                $win.Close()
                return
            }
            if ($Test -and [DateTime]::UtcNow -gt $state.Deadline) { throw 'Monitor test timed out.' }
            if (-not $state.Paused -and -not $state.Pending -and $sampleClock.Elapsed.TotalSeconds -ge $state.Next) {
                $state.Pipe=[PowerShell]::Create()
                $state.Pipe.Runspace = $runspace
                [void]$state.Pipe.AddScript($worker.ToString()).AddArgument(($state.Count % 3 -eq 0)).AddArgument($native).AddArgument([bool]$state.ResetCpu)
                $state.ResetCpu=$false
                $state.PendingGeneration=$state.Generation
                $state.Pending=$state.Pipe.BeginInvoke()
            }
        } catch {
            $state.Failure=$_.Exception.Message
            $foot.Text="Ошибка измерения: $($state.Failure)"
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
        if ($Owner) { [void]$win.ShowDialog($Owner) } else { [void]$win.ShowDialog() }
        if ($Test) {
            if ($state.Failure) { throw $state.Failure }
            if ($state.Count -lt 2) { throw 'Monitor did not collect two samples.' }
            if ($native -and -not $state.NativeSeen) { throw 'Native CPU/RAM did not provide a valid paired sample.' }
            Write-Output "FLOW monitor smoke passed: worker, two samples, charts, modal close. Native sample: $($state.NativeSeen)."
        }
    } finally {
        $tick.Stop()
        $tick.Dispose()
        if ($state.Pipe) {
            try { if ($state.Pending -and -not $state.Pending.IsCompleted) { $state.Pipe.Stop() } } catch {}
            $state.Pipe.Dispose()
        }
        $runspace.Dispose()
        $win.Dispose()
    }
}
