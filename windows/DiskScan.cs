using System;
using System.IO;
using System.Collections.Generic;
using System.Diagnostics;
using System.Threading;
using System.Threading.Tasks;
using System.Linq;

namespace Flow {
    public sealed class ScanItem {
        public string Name {get;set;}
        public long Bytes {get;set;}
        public long Count {get;set;}
    }
    public sealed class ScanResult {
        public string Root, StopReason;
        public long Entries, Files, Dirs, Bytes, Skipped, Errors;
        public double Seconds;
        public ScanItem[] Folders, Extensions, Largest;
    }
    public sealed class DiskScan {
        const int Excluded = 0x400 | 0x1000 | 0x40000 | 0x400000;
        private readonly CancellationTokenSource cancel = new CancellationTokenSource();
        private long entries, files, bytes;
        public long Entries {get {return Interlocked.Read(ref entries);}}
        public long Files {get {return Interlocked.Read(ref files);}}
        public long Bytes {get {return Interlocked.Read(ref bytes);}}
        public Task<ScanResult> Work {get;private set;}
        public void Cancel() {cancel.Cancel();}
        public void Dispose() {cancel.Dispose();}
        public static string Validate(string input) {
            if (String.IsNullOrWhiteSpace(input) || input.Length < 3 || input[1] != ':' || input[2] != '\\' || input.Substring(2).Contains(":"))
                throw new ArgumentException("Select a local fixed disk or directory.");
            string full=Path.GetFullPath(input);
            string root=Path.GetPathRoot(full);
            if (new DriveInfo(root).DriveType != DriveType.Fixed) throw new ArgumentException("Only fixed disks are supported.");
            DirectoryInfo d=new DirectoryInfo(full);
            for (DirectoryInfo p=d;p!=null;p=p.Parent) {
                if (!p.Exists || (((int)p.Attributes & Excluded)!=0)) throw new IOException("Unavailable, linked or offline directory.");
            }
            return d.FullName;
        }
        public static DiskScan Start(string root, int limit, int seconds) {
            if(limit<1 || limit>2000000 || seconds<1 || seconds>300) throw new ArgumentOutOfRangeException();
            var scan=new DiskScan();
            string path=Validate(root);
            scan.Work=Task.Factory.StartNew(()=>scan.Run(path,limit,seconds),CancellationToken.None,TaskCreationOptions.LongRunning,TaskScheduler.Default);
            return scan;
        }
        private sealed class Frame : IDisposable {
            public IEnumerator<FileSystemInfo> Iter;
            public string Bucket;
            public int Depth;
            public Frame(DirectoryInfo dir,string bucket,int depth) {
                Iter=dir.EnumerateFileSystemInfos().GetEnumerator(); Bucket=bucket; Depth=depth;
            }
            public void Dispose(){Iter.Dispose();}
        }
        static void Add(Dictionary<string,ScanItem> map,string name,long size,int max,string overflow) {
            ScanItem item;
            if(!map.TryGetValue(name,out item)) {
                if(map.Count>=max) name=overflow;
                if(!map.TryGetValue(name,out item)) {item=new ScanItem{Name=name};map.Add(name,item);}
            }
            item.Bytes+=size;item.Count++;
        }
        private ScanResult Run(string path,int limit,int seconds) {
            var r=new ScanResult{Root=path,StopReason="Complete"};
            var sw=Stopwatch.StartNew();
            var folders=new Dictionary<string,ScanItem>(StringComparer.OrdinalIgnoreCase);
            var extensions=new Dictionary<string,ScanItem>(StringComparer.OrdinalIgnoreCase);
            var largest=new List<ScanItem>(100);
            int minIndex=0;
            var stack=new Stack<Frame>();
            try {
                stack.Push(new Frame(new DirectoryInfo(path),null,0));
                while(stack.Count>0) {
                    if(cancel.IsCancellationRequested){r.StopReason="Cancelled";break;}
                    if(sw.Elapsed.TotalSeconds>=seconds){r.StopReason="TimeLimit";break;}
                    if(r.Entries>=limit){r.StopReason="EntryLimit";break;}
                    var frame=stack.Peek();
                    FileSystemInfo item;
                    try {
                        if(!frame.Iter.MoveNext()){stack.Pop().Dispose();continue;}
                        item=frame.Iter.Current;
                    } catch {r.Errors++;stack.Pop().Dispose();continue;}
                    r.Entries++; Interlocked.Exchange(ref entries,r.Entries);
                    try {
                        var attr=item.Attributes;
                        if(((int)attr & Excluded)!=0){r.Skipped++;continue;}
                        var dir=item as DirectoryInfo;
                        if(dir!=null) {
                            if(frame.Depth>=128){r.Skipped++;continue;}
                            // Never traverse links, mount points, or offline placeholders.
                            // Recheck before opening the next enumerator.
                            if(((int)File.GetAttributes(dir.FullName)&Excluded)!=0){r.Skipped++;continue;}
                            r.Dirs++;
                            stack.Push(new Frame(dir,frame.Bucket??dir.Name,frame.Depth+1));
                            continue;
                        }
                        var file=item as FileInfo;
                        if(file==null || (attr & FileAttributes.System)!=0 ||
                            String.Equals(file.Name,".GamingRoot",StringComparison.OrdinalIgnoreCase) ||
                            new[]{"pagefile.sys","swapfile.sys","hiberfil.sys","DumpStack.log.tmp","DumpStack.log"}.Contains(file.Name,StringComparer.OrdinalIgnoreCase)) {r.Skipped++;continue;}
                        long size=file.Length;
                        r.Files++; r.Bytes+=size;
                        Interlocked.Exchange(ref files,r.Files);Interlocked.Exchange(ref bytes,r.Bytes);
                        Add(folders,frame.Bucket??"[root files]",size,5000,"[other folders]");
                        Add(extensions,String.IsNullOrEmpty(file.Extension)?"[no extension]":file.Extension.ToLowerInvariant(),size,256,"[other extensions]");
                        if(largest.Count<100 || size>largest[minIndex].Bytes) {
                            var candidate=new ScanItem{Name=file.FullName,Bytes=size,Count=1};
                            if(largest.Count<100) largest.Add(candidate);else largest[minIndex]=candidate;
                            minIndex=0;for(int i=1;i<largest.Count;i++) if(largest[i].Bytes<largest[minIndex].Bytes) minIndex=i;
                        }
                    } catch {r.Errors++;}
                }
            } catch {r.Errors++;r.StopReason="Error";}
            finally {while(stack.Count>0)stack.Pop().Dispose();}
            r.Seconds=sw.Elapsed.TotalSeconds;
            r.Folders=folders.Values.OrderByDescending(x=>x.Bytes).ToArray();
            r.Extensions=extensions.Values.OrderByDescending(x=>x.Bytes).ToArray();
            r.Largest=largest.OrderByDescending(x=>x.Bytes).ToArray();
            return r;
        }
    }
}
