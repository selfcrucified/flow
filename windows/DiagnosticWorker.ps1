# FLOW. Trusted collector worker. No UI dependencies; one action per pipeline.
# Only the fixed shipped modules and built-in catalog are loaded.
function New-FlowDiagnosticWorker {
    $space=[System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace()
    try {
        $space.ThreadOptions='ReuseThread'
        $space.Open()
        [pscustomobject]@{Space=$space;Pipe=$null;Pending=$null}
    } catch {$space.Dispose();throw}
}
function Start-FlowDiagnosticWorker($Worker,[string]$ModuleRoot,[string]$Id,[string]$Folder) {
    if ($Worker.Pending -or $Worker.Pipe) {throw 'Collector already running.'}
    $collector={
        param([string]$Root,[string]$ActionId,[string]$ScanFolder)
        $ErrorActionPreference='Stop'
        $script:scanPath=$ScanFolder
        $NL=[Environment]::NewLine
        foreach ($module in @('Common.ps1','SystemReports.ps1','NetworkReports.ps1','FolderReports.ps1','Events.ps1','Hardware.ps1','Security.ps1','Evidence.ps1','Network.ps1','ActionRegistry.ps1')) {
            . (Join-Path $Root $module)
        }
        $entry=@($tasks | Where-Object Id -ceq $ActionId)
        if ($entry.Count -ne 1 -or $entry[0].Run -isnot [scriptblock]) {throw 'Unknown built-in collector.'}
        & $entry[0].Run
    }
    $pipe=[PowerShell]::Create()
    try {
        $pipe.Runspace=$Worker.Space
        [void]$pipe.AddScript($collector.ToString()).AddArgument($ModuleRoot).AddArgument($Id).AddArgument($Folder)
        $Worker.Pipe=$pipe
        $Worker.Pending=$pipe.BeginInvoke()
    } catch {$Worker.Pipe=$null;$Worker.Pending=$null;$pipe.Dispose();throw}
}
function Receive-FlowDiagnosticWorker($Worker) {
    if (-not $Worker.Pending -or -not $Worker.Pending.IsCompleted) {throw 'Collector not completed.'}
    try {
        $lines=@($Worker.Pipe.EndInvoke($Worker.Pending))
        if ($Worker.Pipe.HadErrors) {throw 'Collector returned an unhandled error.'}
        $lines
    } finally {
        $Worker.Pipe.Dispose()
        $Worker.Pipe=$null;$Worker.Pending=$null
    }
}
function Close-FlowDiagnosticWorker($Worker) {
    if (-not $Worker) {return}
    if ($Worker.Pending -and -not $Worker.Pending.IsCompleted) {throw 'Cannot dispose an active collector.'}
    try {if ($Worker.Pipe) {$Worker.Pipe.Dispose()}} finally {$Worker.Space.Dispose()}
}
