# Adapter: one explicit snapshot, never saves it. No network probes.
function Get-FlowConditionFacts {
    $snapshot=Get-FlowSnapshot
    $facts=@{}
    if ($snapshot.RamTotal -gt 0 -and $null -ne $snapshot.RamUsed) {$facts['ram.used.percent']=100.0*$snapshot.RamUsed/$snapshot.RamTotal}
    if ($null -ne $snapshot.Cpu) {$facts['cpu.percent']=[double]$snapshot.Cpu}
    $disk=$snapshot.Disks | Where-Object Drive -eq 'C:\' | Select-Object -First 1
    if ($disk -and $disk.Total -gt 0 -and $null -ne $disk.Free) {$facts['disk.c.free.percent']=100.0*$disk.Free/$disk.Total}
    if ($snapshot.Tunnel) {$facts['vpn.state']=[string]$snapshot.Tunnel}
    if ($snapshot.Zapret) {$facts['zapret.state']=[string]$snapshot.Zapret}
    [pscustomobject]@{Utc=$snapshot.Utc;Facts=$facts}
}
