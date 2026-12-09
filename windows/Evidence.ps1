# Local file evidence; no uploads, no execution of inspected files.
function Get-FlowLocalEvidenceFile([string]$Path) {
    if ($Path -notmatch '^[A-Za-z]:\\' -or $Path.Substring(2).Contains(':')) { return }
    $full=[IO.Path]::GetFullPath($Path)
    $root=[IO.Path]::GetPathRoot($full)
    if ((New-Object IO.DriveInfo($root)).DriveType -ne 'Fixed') { return }
    $current=$full
    while ($current) {
        $item=Get-Item -LiteralPath $current -Force -ErrorAction Stop
        if (($item.Attributes -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Offline)) -ne 0) { return }
        if ($current -eq $root) { break }
        $current=[IO.Path]::GetDirectoryName($current)
    }
    $file=Get-Item -LiteralPath $full -Force -ErrorAction Stop
    if ($file -is [IO.FileInfo] -and $file.Length -le 64MB) { $file }
}
function Initialize-FlowOfflineTrust {
    if ('Flow.OfflineTrust' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace Flow {
    public static class OfflineTrust {
        [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
        struct FileInfo {
            public uint cbStruct;
            [MarshalAs(UnmanagedType.LPWStr)] public string filePath;
            public IntPtr fileHandle, knownSubject;
        }
        [StructLayout(LayoutKind.Sequential)]
        struct TrustData {
            public uint cbStruct;
            public IntPtr policyCallback, sipClient;
            public uint uiChoice, revocationChecks, unionChoice;
            public IntPtr file;
            public uint stateAction;
            public IntPtr stateData, urlReference;
            public uint provFlags, uiContext;
            public IntPtr signatureSettings;
        }
        [DllImport("wintrust.dll", ExactSpelling=true, PreserveSig=true)]
        static extern int WinVerifyTrust(IntPtr hwnd, ref Guid action, ref TrustData data);
        public static string Verify(string path) {
            var f=new FileInfo { filePath=path, cbStruct=(uint)Marshal.SizeOf(typeof(FileInfo)) };
            IntPtr ptr=Marshal.AllocHGlobal(Marshal.SizeOf(typeof(FileInfo)));
            try {
                Marshal.StructureToPtr(f,ptr,false);
                var d=new TrustData { cbStruct=(uint)Marshal.SizeOf(typeof(TrustData)), uiChoice=2, revocationChecks=0,
                    unionChoice=1, file=ptr, stateAction=1, provFlags=0x1010 };
                var g=new Guid("00AAC56B-CD44-11d0-8CC2-00C04FC295EE");
                try { return unchecked((uint)WinVerifyTrust(new IntPtr(-1),ref g,ref d)).ToString("X8"); }
                finally { d.stateAction=2; WinVerifyTrust(new IntPtr(-1),ref g,ref d); }
            } finally { Marshal.DestroyStructure(ptr,typeof(FileInfo)); Marshal.FreeHGlobal(ptr); }
        }
    }
}
'@ -ErrorAction Stop
}
function Read-FlowFileEvidence([string]$Path) {
    try {
        $f=Get-FlowLocalEvidenceFile $Path
        if (-not $f) { '  Файл пропущен: не обычный локальный файл до 64 МиБ.'; return }
        $size=$f.Length; $stamp=$f.LastWriteTimeUtc
        $hash=(Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256 -ErrorAction Stop).Hash
        "  SHA-256 файла на диске: $hash"
        try {
            Initialize-FlowOfflineTrust
            $code=[Flow.OfflineTrust]::Verify($f.FullName)
            switch ($code) {
                '00000000' { '  Authenticode: локальная проверка прошла (без проверки отзыва).' }
                '800B0100' { '  Authenticode: подпись не найдена при проверке файла; каталог отдельно не проверяется.' }
                '80096010' { '  Authenticode: несоответствие подписанного хеша; требуется проверка.' }
                default { "  Authenticode: доверие не подтверждено, код 0x$code; возможна неполная локальная цепочка." }
            }
        } catch { '  Authenticode: локальная проверка недоступна.' }
        $after=Get-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
        if ($after.Length -ne $size -or $after.LastWriteTimeUtc -ne $stamp) { '  Внимание: файл изменился во время проверки; результаты ненадёжны.' }
    } catch { '  Файл недоступен для проверки.' }
}
