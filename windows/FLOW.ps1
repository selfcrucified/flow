# FLOW. Windows 1.0.0-rc.5 — composition root.
# Only bundled, explicitly named modules are loaded. Windows PowerShell 5.1.
[CmdletBinding()]
param([switch]$Light,[switch]$BackgroundSmokeTest,[switch]$FileOpsTest,[switch]$Check,[switch]$CoreSmokeTest,[switch]$SmokeTest,[switch]$MonitorSmokeTest,[switch]$ProcessSmokeTest,[switch]$SnapshotSmokeTest,[switch]$StorageSmokeTest,[switch]$ScenarioSmokeTest,[switch]$ScenarioRunSmokeTest,[switch]$ConditionSmokeTest,[switch]$LibrarySmokeTest,[switch]$AutomationSmokeTest)
$ErrorActionPreference='Stop'
$script:FlowVersion='1.0.0-rc.5'
if ($FileOpsTest) {. (Join-Path $PSScriptRoot 'SafeMoves.Tests.ps1');return}
if ($Check) {Write-Output "FLOW. Windows $script:FlowVersion - script parsed.";return}
Import-Module (Join-Path $PSScriptRoot 'ScenarioCore.psm1') -Scope Local -Force -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'ScenarioExecution.psm1') -Scope Local -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'ScenarioConditions.psm1') -Scope Local -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'LocalStore.psm1') -Scope Local -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'ScenarioLibrary.psm1') -Scope Local -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'AutomationCore.psm1') -Scope Local -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'ReleaseCore.psm1') -Scope Local -ErrorAction Stop
. (Join-Path $PSScriptRoot 'ActionRegistry.ps1')
if ($CoreSmokeTest) {. (Join-Path $PSScriptRoot 'ScenarioCore.Tests.ps1');. (Join-Path $PSScriptRoot 'ScenarioExecution.Tests.ps1');. (Join-Path $PSScriptRoot 'ScenarioConditions.Tests.ps1');. (Join-Path $PSScriptRoot 'LocalStore.Tests.ps1');. (Join-Path $PSScriptRoot 'ScenarioLibrary.Tests.ps1');. (Join-Path $PSScriptRoot 'AutomationCore.Tests.ps1');. (Join-Path $PSScriptRoot 'ReleaseCore.Tests.ps1');return}
if ($env:OS -ne 'Windows_NT') {throw 'Windows is required.'}
# Script host has no FLOW-specific DPI manifest. Initialize before any WinForms API.
if(-not ('Flow.ThemeDpi' -as [type])){Add-Type -Path (Join-Path $PSScriptRoot 'ThemeDpi.cs') -ErrorAction Stop}
[Flow.ThemeDpi]::Initialize()
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$NL=[Environment]::NewLine
try {
# Legacy collectors share the application script scope until migrated to isolated modules.
foreach ($module in @('Theme.ps1','Common.ps1','SystemReports.ps1','NetworkReports.ps1','FolderReports.ps1','Events.ps1','Hardware.ps1','Security.ps1','Evidence.ps1','Network.ps1','UiCommon.ps1','Monitor.ps1','Processes.ps1','Snapshots.ps1','ConditionFacts.ps1','ConditionEditor.ps1','ScenarioLibraryUi.ps1','AutomationUi.ps1','Dashboard.ps1','Plans.ps1','Storage.ps1','ScenarioBuilder.ps1','SafeMovesUi.ps1')) {
   . (Join-Path $PSScriptRoot $module)
}
if ($StorageSmokeTest) {Show-FlowDiskScan -Test;return}
if ($SnapshotSmokeTest) {Show-FlowSnapshots -Test;return}
if ($ProcessSmokeTest) {Show-FlowProcesses -Test;return}
if ($MonitorSmokeTest) {Show-FlowMonitor -Test;return}
if ($AutomationSmokeTest) {Show-FlowAutomation -Test;return}
if ($LibrarySmokeTest) {Show-FlowScenarioLibrary -Test;return}
if ($ConditionSmokeTest) {Show-FlowConditionEditor -Test;return}
if ($ScenarioSmokeTest) {Show-FlowScenarioBuilder -Test;return}
. (Join-Path $PSScriptRoot 'MainWindow.ps1')
. (Join-Path $PSScriptRoot 'DiagnosticWorker.ps1')
. (Join-Path $PSScriptRoot 'DiagnosticRunner.ps1')
Set-FlowFormTheme $form
if ($ScenarioRunSmokeTest) {. (Join-Path $PSScriptRoot 'ScenarioRun.Tests.ps1');return}
if ($SmokeTest) {. (Join-Path $PSScriptRoot 'MainWindow.Tests.ps1');return}
. (Join-Path $PSScriptRoot 'Background.ps1')
Initialize-FlowBackground
if ($BackgroundSmokeTest) {. (Join-Path $PSScriptRoot 'Background.Tests.ps1');return}
try {[Windows.Forms.Application]::Run($form)} finally {$form.Dispose()}
} finally { if ('Flow.ThemeFonts' -as [type]) { [Flow.ThemeFonts]::Release() } }
