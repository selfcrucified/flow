using System;
using System.IO;
using System.Collections.Generic;
using System.Diagnostics;
using System.Threading;
using System.Threading.Tasks;
using System.Linq;
using System.Security.Cryptography;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace Flow {
    public sealed class ScanItem {
        public string Name {get;set;}
        public long Bytes {get;set;}
        public long Count {get;set;}
        public string Path {get;set;}
    }
    public sealed class MapTile {
        public ScanItem Item; public double X,Y,W,H;
    }
    public static class StorageMap {
        public static MapTile[] Build(ScanItem[] source) {
            var items=source.Where(x=>x.Bytes>0).OrderByDescending(x=>x.Bytes).Take(40).ToList();
            long other=source.Where(x=>x.Bytes>0).OrderByDescending(x=>x.Bytes).Skip(40).Sum(x=>x.Bytes);
            if(other>0)items.Add(new ScanItem{Name="[other]",Bytes=other});
            var result=new List<MapTile>();
            if(items.Count>0) Split(items,0,items.Count,0,0,1,1,result);
            return result.ToArray();
        }
        static void Split(List<ScanItem> a,int lo,int hi,double x,double y,double w,double h,List<MapTile> result) {
            if(hi-lo==1){result.Add(new MapTile{Item=a[lo],X=x,Y=y,W=w,H=h});return;}
            double sum=0,part=0; for(int i=lo;i<hi;i++)sum+=a[i].Bytes;
            int mid=lo; do {part+=a[mid++].Bytes;} while(mid<hi-1 && part+a[mid].Bytes/2.0<sum/2);
            double ratio=part/sum;
            if(w>=h){Split(a,lo,mid,x,y,w*ratio,h,result);Split(a,mid,hi,x+w*ratio,y,w*(1-ratio),h,result);}
            else{Split(a,lo,mid,x,y,w,h*ratio,result);Split(a,mid,hi,x,y+h*ratio,w,h*(1-ratio),result);}
        }
    }
    public sealed class DuplicateGroup {
        public string Hash; public long Size; public string[] Paths;
    }
    public sealed class ScanResult {
        public string Root, StopReason;
        public long Entries, Files, Dirs, Bytes, Skipped, Errors;
        public double Seconds;
        public ScanItem[] Folders, Extensions, Largest;
        public DuplicateGroup[] Duplicates=new DuplicateGroup[0];
        public long DuplicateCandidates, HashBytes, HashSkipped, HashErrors, HardlinkSkipped; public bool DuplicateIncomplete;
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
        public static DiskScan Start(string root, int limit, int seconds) { return Start(root,limit,seconds,false); }
        public static DiskScan Start(string root, int limit, int seconds,bool duplicates) {
            if(limit<1 || limit>2000000 || seconds<1 || seconds>300) throw new ArgumentOutOfRangeException();
            var scan=new DiskScan();
            string path=Validate(root);
            scan.Work=Task.Factory.StartNew(()=>scan.Run(path,limit,seconds,duplicates),CancellationToken.None,TaskCreationOptions.LongRunning,TaskScheduler.Default);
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
        static void Add(Dictionary<string,ScanItem> map,string name,long size,int max,string overflow,string path=null) {
            ScanItem item;
            if(!map.TryGetValue(name,out item)) {
                if(map.Count>=max) {name=overflow;path=null;}
                if(!map.TryGetValue(name,out item)) {item=new ScanItem{Name=name,Path=path};map.Add(name,item);}
            }
            item.Bytes+=size;item.Count++;
        }
        static readonly HashSet<string> SystemNames=new HashSet<string>(new[]{"pagefile.sys","swapfile.sys","hiberfil.sys","DumpStack.log.tmp","DumpStack.log"},StringComparer.OrdinalIgnoreCase);
        private ScanResult Run(string path,int limit,int seconds,bool duplicates) {
            var r=new ScanResult{Root=path,StopReason="Complete"};
            var sw=Stopwatch.StartNew();
            var folders=new Dictionary<string,ScanItem>(StringComparer.OrdinalIgnoreCase);
            var extensions=new Dictionary<string,ScanItem>(StringComparer.OrdinalIgnoreCase);
            var largest=new List<ScanItem>(100);
            var candidates=new List<ScanItem>();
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
                            SystemNames.Contains(file.Name)) {r.Skipped++;continue;}
                        long size=file.Length;
                        r.Files++; r.Bytes+=size;
                        Interlocked.Exchange(ref files,r.Files);Interlocked.Exchange(ref bytes,r.Bytes);
                        Add(folders,frame.Bucket??"<root files>",size,5000,"<other folders>",frame.Bucket==null?null:Path.Combine(path,frame.Bucket));
                        if(duplicates) {
                            if(size>0 && size<=512L*1024*1024 && candidates.Count<100000)
                                candidates.Add(new ScanItem{Name=file.FullName,Bytes=size});
                            else {r.HashSkipped++;r.DuplicateIncomplete=true;}
                        }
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
            if(duplicates) {
                r.DuplicateIncomplete |= r.StopReason!="Complete" || r.Errors>0 || r.Skipped>0;
                if(r.StopReason=="Complete") FindDuplicates(candidates,r,sw,seconds);
            }
            r.Seconds=sw.Elapsed.TotalSeconds;
            r.Folders=folders.Values.OrderByDescending(x=>x.Bytes).ToArray();
            r.Extensions=extensions.Values.OrderByDescending(x=>x.Bytes).ToArray();
            r.Largest=largest.OrderByDescending(x=>x.Bytes).ToArray();
            return r;
        }
        [StructLayout(LayoutKind.Sequential)]
        struct HandleInfo {
            public uint Attributes, CreationLow, CreationHigh, AccessLow, AccessHigh, WriteLow, WriteHigh, Volume, SizeHigh, SizeLow, Links, IndexHigh, IndexLow;
        }
        [DllImport("kernel32.dll",SetLastError=true)]
        static extern bool GetFileInformationByHandle(SafeFileHandle file,out HandleInfo info);
        bool CheckStop(ScanResult r,Stopwatch sw,int seconds) {
            if(cancel.IsCancellationRequested){r.StopReason="Cancelled";r.DuplicateIncomplete=true;return true;}
            if(sw.Elapsed.TotalSeconds>=seconds){r.StopReason="TimeLimit";r.DuplicateIncomplete=true;return true;}
            return false;
        }
        string HashFile(ScanItem item,bool partial,ScanResult r,Stopwatch sw,int seconds) {
            if(CheckStop(r,sw,seconds)) return null;
            try {
                Validate(Path.GetDirectoryName(item.Name));
                if(((int)File.GetAttributes(item.Name)&(Excluded|4))!=0){r.HashSkipped++;r.DuplicateIncomplete=true;return null;}
                using(var fs=new FileStream(item.Name,FileMode.Open,FileAccess.Read,FileShare.Read,65536,FileOptions.None))
                using(var hash=SHA256.Create()) {
                    HandleInfo before,after;
                    if(!GetFileInformationByHandle(fs.SafeFileHandle,out before))throw new IOException("File identity unavailable.");
                    if((before.Attributes&(Excluded|4))!=0 || fs.Length!=item.Bytes){r.HashSkipped++;r.DuplicateIncomplete=true;return null;}
                    if(before.Links!=1){r.HardlinkSkipped++;r.DuplicateIncomplete=true;return null;}
                    long need=partial?Math.Min(item.Bytes,8192):item.Bytes;
                    if(r.HashBytes+need>4L*1024*1024*1024){r.StopReason="ReadLimit";r.DuplicateIncomplete=true;return null;}
                    byte[] buffer=new byte[65536];
                    long first=partial && item.Bytes>8192?4096:item.Bytes;
                    long remaining=first;
                    while(remaining>0) {
                        if(CheckStop(r,sw,seconds))return null;
                        int n=fs.Read(buffer,0,(int)Math.Min(buffer.Length,remaining));
                        if(n<=0)throw new IOException("Unexpected EOF.");
                        r.HashBytes+=n;remaining-=n;hash.TransformBlock(buffer,0,n,buffer,0);
                    }
                    if(partial && item.Bytes>8192) {
                        fs.Seek(-4096,SeekOrigin.End);remaining=4096;
                        while(remaining>0) {
                            if(CheckStop(r,sw,seconds))return null;
                            int n=fs.Read(buffer,0,(int)remaining);
                            if(n<=0)throw new IOException("Unexpected EOF.");
                            r.HashBytes+=n;remaining-=n;hash.TransformBlock(buffer,0,n,buffer,0);
                        }
                    }
                    hash.TransformFinalBlock(new byte[0],0,0);
                    if(!GetFileInformationByHandle(fs.SafeFileHandle,out after) || before.WriteLow!=after.WriteLow || before.WriteHigh!=after.WriteHigh || before.SizeHigh!=after.SizeHigh || before.SizeLow!=after.SizeLow || after.Links!=1)throw new IOException("File changed.");
                    return BitConverter.ToString(hash.Hash).Replace("-","");
                }
            } catch {r.HashErrors++;r.DuplicateIncomplete=true;return null;}
        }
        void FindDuplicates(List<ScanItem> candidates,ScanResult r,Stopwatch sw,int seconds) {
            var results=new List<DuplicateGroup>();
            foreach(var size in candidates.GroupBy(x=>x.Bytes).Where(g=>g.Count()>1).OrderBy(g=>g.Key)) {
                if(CheckStop(r,sw,seconds)||r.StopReason=="ReadLimit")break;
                var pre=new Dictionary<string,List<ScanItem>>();
                foreach(var item in size) {
                    if(CheckStop(r,sw,seconds)||r.StopReason=="ReadLimit")break;
                    r.DuplicateCandidates++;
                    string p=HashFile(item,true,r,sw,seconds);
                    if(p==null)continue;
                    List<ScanItem> list;
                    if(!pre.TryGetValue(p,out list)){list=new List<ScanItem>();pre.Add(p,list);}
                    list.Add(item);
                }
                foreach(var group in pre.Values.Where(g=>g.Count>1)) {
                    var full=new Dictionary<string,List<string>>();
                    foreach(var item in group) {
                        if(CheckStop(r,sw,seconds)||r.StopReason=="ReadLimit")break;
                        string h=HashFile(item,false,r,sw,seconds);
                        if(h==null)continue;
                        List<string> list;
                        if(!full.TryGetValue(h,out list)){list=new List<string>();full.Add(h,list);}
                        list.Add(item.Name);
                    }
                    foreach(var h in full.Where(g=>g.Value.Count>1)) {
                        if(results.Count>=200 || h.Value.Count>1000){r.DuplicateIncomplete=true;continue;}
                        results.Add(new DuplicateGroup{Hash=h.Key,Size=size.Key,Paths=h.Value.ToArray()});
                    }
                }
            }
            r.Duplicates=results.OrderByDescending(x=>x.Size*(x.Paths.Length-1L)).ToArray();
        }
    }
}
