using System;
using System.IO;
using System.IO.Compression;
using System.Diagnostics;
using System.Reflection;
using System.Collections.Generic;
using System.Windows.Forms;
using System.Text;
using System.Text.RegularExpressions;

// Portable single-file host. Uses only Windows PowerShell 5.1 and .NET Framework.
// It never installs services, registers startup, or elevates privileges.
internal static class Launcher {
    [STAThread]
    static int Main(string[] args) {
        bool light=false,check=false,core=false;
        foreach(string arg in args) {
            switch(arg) {
                case "--light":light=true;break;
                case "--check":check=true;break;
                case "--core-test":core=true;break;
                default:MessageBox.Show("FLOW: unsupported option.");return 2;
            }
        }
        if(check && core)return 2;
        string folder=null;var extracted=new List<string>();
        try {
            string temp=Path.GetFullPath(Path.GetTempPath());
            for(DirectoryInfo p=new DirectoryInfo(temp);p!=null;p=p.Parent)
                if(!p.Exists || (p.Attributes&FileAttributes.ReparsePoint)!=0)throw new IOException("Temporary directory is unavailable or linked.");
            folder=Path.Combine(temp,"FLOW-portable-"+Guid.NewGuid().ToString("N"));
            if(Directory.Exists(folder) || File.Exists(folder))throw new IOException("Temporary folder already exists.");
            Directory.CreateDirectory(folder);
            using(Stream payload=Assembly.GetExecutingAssembly().GetManifestResourceStream("FLOW.payload"))
            using(var zip=new ZipArchive(payload,ZipArchiveMode.Read,false)){
                if(zip.Entries.Count<1 || zip.Entries.Count>100)throw new IOException("Invalid package.");
                long total=0;var seen=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                foreach(ZipArchiveEntry entry in zip.Entries){
                    if((!Regex.IsMatch(entry.FullName,@"^[A-Za-z0-9._-]+\.(ps1|psm1|cs)$") && entry.FullName!="flow-icon.ico" && entry.FullName!="HXNoireUI.ttf" && entry.FullName!="HXNoireDisplay.ttf" && entry.FullName!="Inter-OFL.txt" && entry.FullName!="shunt-desktop.gif") ||
                        !seen.Add(entry.FullName) || entry.Length>1024*1024 || (total+=entry.Length)>8*1024*1024)
                        throw new IOException("Invalid payload entry.");
                    string dest=Path.Combine(folder,entry.FullName);
                    using(Stream input=entry.Open())
                    using(FileStream output=new FileStream(dest,FileMode.CreateNew,FileAccess.Write,FileShare.None)){input.CopyTo(output);}
                    extracted.Add(dest);
                }
            }
            string script=Path.Combine(folder,"FLOW.ps1");
            if(!File.Exists(script))throw new IOException("Missing entry point.");
            string powershell=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System),"WindowsPowerShell","v1.0","powershell.exe");
            if(!File.Exists(powershell))throw new IOException("Windows PowerShell 5.1 is required.");
            var info=new ProcessStartInfo(powershell,"-NoLogo -NoProfile -ExecutionPolicy Bypass -STA -File \""+script+"\""+(light?" -Light":"")+(check?" -Check":"")+(core?" -CoreSmokeTest":""));
            info.UseShellExecute=false;info.CreateNoWindow=true;info.WorkingDirectory=folder;info.RedirectStandardError=true;info.RedirectStandardOutput=true;
            var errors=new StringBuilder();object gate=new object();
            using(var proc=new Process()){
                proc.StartInfo=info;
                proc.ErrorDataReceived+=(sender,e)=>{if(e.Data!=null)lock(gate){if(errors.Length<6000)errors.AppendLine(e.Data.Substring(0,Math.Min(500,e.Data.Length)));}};
                proc.OutputDataReceived+=(sender,e)=>{};
                if(!proc.Start())throw new IOException("Could not start FLOW.");
                proc.BeginOutputReadLine();proc.BeginErrorReadLine();proc.WaitForExit();proc.WaitForExit();
                if(proc.ExitCode!=0 && !check && !core)MessageBox.Show("FLOW could not start.\n"+errors.ToString(),"FLOW",MessageBoxButtons.OK,MessageBoxIcon.Error);
                return proc.ExitCode;
            }
        } catch(Exception ex) {
            if(!check && !core)MessageBox.Show(ex.Message,"FLOW",MessageBoxButtons.OK,MessageBoxIcon.Error);
            return 1;
        } finally {
            // Only exact files extracted by this invocation; never recursively clean a path.
            if(folder!=null){
                try{
                    if(Directory.Exists(folder) && (File.GetAttributes(folder)&FileAttributes.ReparsePoint)==0){
                        foreach(string f in extracted)try{if((File.GetAttributes(f)&FileAttributes.ReparsePoint)==0)File.Delete(f);}catch{}
                        Directory.Delete(folder,false);
                    }
                }catch{}
            }
        }
    }
}
