# Build portable x64 FLOW.exe on Windows with the inbox .NET Framework compiler.
[CmdletBinding()]
param([string]$OutputDirectory=(Join-Path $PSScriptRoot 'dist'))
$ErrorActionPreference='Stop'
if($env:OS -ne 'Windows_NT'){throw 'Windows is required.'}
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$compiler=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if(-not [IO.File]::Exists($compiler)){throw '64-bit .NET Framework compiler not available.'}
[void][IO.Directory]::CreateDirectory($OutputDirectory)
$out=[IO.Path]::GetFullPath($OutputDirectory)
$exe=Join-Path $out 'FLOW.exe'
$icon=Join-Path $PSScriptRoot 'flow-icon.ico'
if(-not [IO.File]::Exists($icon)){throw 'Official FLOW icon missing.'}
foreach($asset in @('HXNoireUI.ttf','HXNoireDisplay.ttf','Inter-OFL.txt','shunt-desktop.gif')){if(-not [IO.File]::Exists((Join-Path $PSScriptRoot $asset))){throw ('Missing theme asset: '+$asset)}}
if([IO.File]::Exists($exe)){throw 'Output already exists. Choose a new output directory.'}
$payload=Join-Path $out ('payload-'+[guid]::NewGuid().ToString('N')+'.zip')
try {
    $stream=[IO.File]::Open($payload,[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try{
        $zip=New-Object IO.Compression.ZipArchive($stream,[IO.Compression.ZipArchiveMode]::Create,$true)
        try{
            foreach($f in @(Get-ChildItem -LiteralPath $PSScriptRoot -File | Where-Object {($_.Extension -in @('.ps1','.psm1','.cs') -and $_.Name -notin @('BUILD.ps1','Launcher.cs')) -or $_.Name -in @('flow-icon.ico','HXNoireUI.ttf','HXNoireDisplay.ttf','Inter-OFL.txt','shunt-desktop.gif')} | Sort-Object Name)){
                [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,$f.FullName,$f.Name,[IO.Compression.CompressionLevel]::Optimal)
            }
        }finally{$zip.Dispose()}
    }finally{$stream.Dispose()}
    & $compiler /nologo /target:winexe /platform:x64 /optimize+ /reference:System.dll /reference:System.Core.dll /reference:System.Windows.Forms.dll /reference:System.IO.Compression.dll /reference:System.IO.Compression.FileSystem.dll ("/win32icon:$icon") ("/resource:$payload,FLOW.payload") ("/out:$exe") (Join-Path $PSScriptRoot 'Launcher.cs')
    if($LASTEXITCODE -ne 0 -or -not [IO.File]::Exists($exe)){throw 'Portable build failed.'}
    Get-FileHash -LiteralPath $exe -Algorithm SHA256 | Format-List
}finally{[IO.File]::Delete($payload)}
