using System;
using System.Runtime.InteropServices;

namespace Flow {
    // Must run in the STA PowerShell host before loading/initializing WinForms.
    public static class ThemeDpi {
        [DllImport("user32.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool SetProcessDpiAwarenessContext(IntPtr context);
        [DllImport("user32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool SetProcessDPIAware();
        [DllImport("user32.dll")]
        private static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
        [DllImport("user32.dll")]
        private static extern uint GetDpiForSystem();
        [DllImport("user32.dll")]
        private static extern uint GetDpiForWindow(IntPtr hwnd);
        public static void Initialize() {
            // System-aware, not per-monitor v2: legacy WinForms on .NET Framework.
            IntPtr systemAware = new IntPtr(-2);
            try {
                // A host manifest can fix process awareness; scope the fallback to the UI thread.
                if (!SetProcessDpiAwarenessContext(systemAware))
                    SetThreadDpiAwarenessContext(systemAware);
            } catch (EntryPointNotFoundException) {
                SetProcessDPIAware();
            }
        }
        public static uint SystemDpi { get { return GetDpiForSystem(); } }
        public static uint WindowDpi(IntPtr hwnd) { return GetDpiForWindow(hwnd); }
    }
}
