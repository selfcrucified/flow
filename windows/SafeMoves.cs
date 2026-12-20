using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Collections.Generic;
using System.Security.Cryptography;
using System.Globalization;
using System.Text.RegularExpressions;
using System.Threading.Tasks;

namespace Flow {
    // All operations are confined to one explicitly selected, ordinary local directory.
    // No deletion, overwrite, cross-volume transfer, recursive moves, or automatic execution.
    public sealed class MoveEntry {
        public string Name { get; private set; }
        public string Category { get; private set; }
        public long Length { get; private set; }
        public string Hash { get; private set; }
        internal MoveEntry(string name,string category,long length,string hash) {
            Name=name; Category=category; Length=length; Hash=hash;
        }
    }
    public sealed class MovePlan {
        public string Root {get; private set;}
        public string Id {get; private set;}
        public string Mode {get; private set;}
        public string Keep {get; private set;}
        public string KeepHash {get; private set;}
        readonly MoveEntry[] entries;
        public MoveEntry[] Entries {get{return (MoveEntry[])entries.Clone();}}
        internal MovePlan(string root,string id,string mode,string keep,string keepHash,MoveEntry[] items) {
            Root=root;Id=id;Mode=mode;Keep=keep;KeepHash=keepHash;entries=items;
        }
        public string Destination(MoveEntry e) {
            return Path.Combine(Root, SafeMoves.BaseName, Id, e.Category, e.Name);
        }
    }
    public sealed class MoveResult {
        public string Transaction {get; internal set;}
        public string[] Messages {get; internal set;}
        public int Moved {get; internal set;}
        public int Conflicts {get; internal set;}
    }
    public static class SafeMoves {
        public const string BaseName="_FLOW_Operations";
        const string Manifest="manifest.flow";
        const long PerFile=64L*1024*1024, PerPlan=256L*1024*1024;
        const int Forbidden=0x441407; // read-only, hidden, system, reparse, offline, recall
        static readonly Encoding Utf8=new UTF8Encoding(false,true);
        static readonly StringComparer Ignore=StringComparer.OrdinalIgnoreCase;
        static readonly Dictionary<string,string> categories=new Dictionary<string,string>(Ignore);
        static SafeMoves() {
            Add("Documents",".txt .md .csv .pdf .doc .docx .xls .xlsx .ppt .pptx .odt .ods .rtf");
            Add("Images",".png .jpg .jpeg .webp .bmp .gif .tif .tiff .heic");
            Add("Audio",".wav .mp3 .flac .ogg .m4a .aac");
            Add("Video",".mp4 .mkv .mov .avi .webm");
            Add("Archives",".zip .7z .rar .tar .gz");
        }
        static void Add(string group,string extensions) {
            foreach(string e in extensions.Split(' '))categories.Add(e,group);
        }
        static bool Within(string path,string root) {
            return Ignore.Equals(path,root) || path.StartsWith(root.TrimEnd('\\')+"\\",StringComparison.OrdinalIgnoreCase);
        }
        static string Full(string path) {
            if(String.IsNullOrWhiteSpace(path) || path.Length<3 || path[1]!=':' || path[2]!='\\' || path.Substring(2).Contains(":") || path.StartsWith("\\\\",StringComparison.Ordinal))
                throw new IOException("Only ordinary local paths are allowed.");
            return Path.GetFullPath(path).TrimEnd('\\');
        }
        static void CheckDirectory(string path) {
            DirectoryInfo d=new DirectoryInfo(path);
            for(DirectoryInfo p=d;p!=null;p=p.Parent) {
                if(!p.Exists || ((int)p.Attributes&0x441400)!=0) throw new IOException("Unavailable, linked or offline directory: "+p.FullName);
            }
        }
        public static string ValidateRoot(string input) {
            string root=Full(input);
            if(root.Length<4 || new DriveInfo(Path.GetPathRoot(root+"\\")).DriveType!=DriveType.Fixed)throw new IOException("Choose a non-root folder on a fixed disk.");
            CheckDirectory(root);
            string[] sensitive={
                Environment.GetFolderPath(Environment.SpecialFolder.Windows),
                Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
                Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86),
                Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData)
            };
            foreach(string p in sensitive)if(!String.IsNullOrEmpty(p) && Within(root,Full(p)))throw new IOException("System and application directories are excluded.");
            string user=Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
            if(!String.IsNullOrEmpty(user) && Within(Full(user),root))throw new IOException("Choose a specific data folder, not a profile or its parent.");
            foreach(string part in root.Split('\\'))if(Ignore.Equals(part,BaseName))throw new IOException("Operation storage cannot be a source root.");
            return root;
        }
        static string CheckName(string name) {
            if(String.IsNullOrEmpty(name) || name.Length>180 || name=="." || name==".." || name.StartsWith(".") || name.EndsWith(".") || name.EndsWith(" ") ||
                name.IndexOfAny(Path.GetInvalidFileNameChars())>=0 || name.Contains("\\") || name.Contains("/") || name.Contains(":") ||
                Regex.IsMatch(name,@"^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)",RegexOptions.IgnoreCase))
                throw new IOException("Unsafe file name.");
            string group;
            if(!categories.TryGetValue(Path.GetExtension(name),out group))throw new IOException("File extension not supported: "+name);
            return group;
        }
        static string Leaf(string root,string file) {
            string full=Full(file);
            if(!Ignore.Equals(Path.GetDirectoryName(full),root))throw new IOException("Only directly selected files in this folder are allowed.");
            string name=Path.GetFileName(full); CheckName(name); return name;
        }
        static FileStream OpenChecked(string path) {
            CheckDirectory(Path.GetDirectoryName(path));
            FileInfo f=new FileInfo(path);
            if(!f.Exists || ((int)f.Attributes&Forbidden)!=0 || f.Length>PerFile)throw new IOException("Unavailable, protected, linked or oversized file: "+f.Name);
            return new FileStream(path,FileMode.Open,FileAccess.Read,FileShare.Read);
        }
        static string Hash(FileStream stream) {
            using(SHA256 sha=SHA256.Create())return BitConverter.ToString(sha.ComputeHash(stream)).Replace("-","").ToLowerInvariant();
        }
        static void Verify(string path,MoveEntry entry) {
            using(FileStream f=OpenChecked(path)) {
                if(f.Length!=entry.Length || !String.Equals(Hash(f),entry.Hash,StringComparison.Ordinal))throw new IOException("File changed: "+entry.Name);
            }
        }
        static void ValidateMode(string mode) {
            if(mode!="Sort" && mode!="Quarantine" && mode!="Duplicates")throw new IOException("Unknown operation mode.");
        }
        static bool Exists(string path) {
            // File.Exists returns false for dangling links; attributes also catch those.
            try {File.GetAttributes(path);return true;}
            catch(FileNotFoundException){return false;}
            catch(DirectoryNotFoundException){return false;}
        }
        public static MovePlan Prepare(string folder,string[] files,string mode,string keepFile) {
            string root=ValidateRoot(folder);ValidateMode(mode);
            if(files==null || files.Length<1 || files.Length>100)throw new IOException("Choose 1–100 files.");
            string keep=null,keepHash=null;long keepSize=0;
            if(mode=="Duplicates"){
                keep=Leaf(root,keepFile);
                using(FileStream f=OpenChecked(Path.Combine(root,keep))){keepSize=f.Length;keepHash=Hash(f);}
            }
            var entries=new List<MoveEntry>();var seen=new HashSet<string>(Ignore);long total=0;
            foreach(string file in files){
                string name=Leaf(root,file);
                if(!seen.Add(name) || (keep!=null && Ignore.Equals(name,keep)))throw new IOException("Repeated file or retained duplicate in move list.");
                string category=mode=="Sort"?CheckName(name):"Quarantine";
                using(FileStream f=OpenChecked(Path.Combine(root,name))){
                    total+=f.Length;if(total>PerPlan)throw new IOException("Maximum total is 256 MiB.");
                    long length=f.Length;string hash=Hash(f);
                    if(mode=="Duplicates" && (length!=keepSize || hash!=keepHash))throw new IOException("Content does not match the retained file: "+name);
                    entries.Add(new MoveEntry(name,category,length,hash));
                }
            }
            return new MovePlan(root,"op-"+Guid.NewGuid().ToString("N"),mode,keep,keepHash,entries.ToArray());
        }
        static string Encode(string value){return Convert.ToBase64String(Utf8.GetBytes(value??""));}
        static string Decode(string value){return Utf8.GetString(Convert.FromBase64String(value));}
        static string OperationPath(string root,string id){
            if(!Regex.IsMatch(id??"", @"^op-[a-f0-9]{32}$"))throw new IOException("Invalid operation ID.");
            return Path.Combine(root,BaseName,id);
        }
        static void EnsureDirectory(string path) {
            if(Exists(path)){CheckDirectory(path);return;}
            CheckDirectory(Path.GetDirectoryName(path));
            Directory.CreateDirectory(path);CheckDirectory(path);
        }
        static void WriteManifest(MovePlan p) {
            string path=OperationPath(p.Root,p.Id);
            EnsureDirectory(Path.Combine(p.Root,BaseName));
            if(Exists(path))throw new IOException("Transaction already exists.");
            EnsureDirectory(path);
            var lines=new List<string>{"FLOWMOVE1",p.Id,p.Mode,Encode(p.Keep),p.KeepHash??""};
            foreach(MoveEntry e in p.Entries)lines.Add(Encode(e.Name)+"|"+e.Category+"|"+e.Length.ToString(CultureInfo.InvariantCulture)+"|"+e.Hash);
            byte[] data=Utf8.GetBytes(String.Join("\n",lines.ToArray()));
            using(FileStream f=new FileStream(Path.Combine(path,Manifest),FileMode.CreateNew,FileAccess.Write,FileShare.Read)){
                f.Write(data,0,data.Length);f.Flush(true);
            }
        }
        public static MovePlan Load(string folder,string id) {
            string root=ValidateRoot(folder),dir=OperationPath(root,id);
            CheckDirectory(dir);
            string manifest=Path.Combine(dir,Manifest);
            FileInfo info=new FileInfo(manifest);
            if(!info.Exists || ((int)info.Attributes&0x441400)!=0 || info.Length<10 || info.Length>65536)throw new IOException("Invalid journal.");
            string[] lines;
            using(FileStream f=new FileStream(manifest,FileMode.Open,FileAccess.Read,FileShare.Read)){
                if(f.Length>65536)throw new IOException("Journal too big.");
                using(var r=new StreamReader(f,Utf8,false))lines=r.ReadToEnd().Split('\n');
            }
            if(lines.Length<6 || lines.Length>105 || lines[0]!="FLOWMOVE1" || lines[1]!=id)throw new IOException("Invalid journal format.");
            string mode=lines[2];ValidateMode(mode);
            string keep=Decode(lines[3]);if(keep.Length==0)keep=null;
            string keepHash=lines[4];
            if(mode=="Duplicates"){CheckName(keep);if(!Regex.IsMatch(keepHash,@"^[a-f0-9]{64}$"))throw new IOException("Invalid retained hash.");}
            else if(keep!=null || keepHash.Length!=0)throw new IOException("Unexpected retained file.");
            var entries=new List<MoveEntry>();var seen=new HashSet<string>(Ignore);long total=0;
            for(int i=5;i<lines.Length;i++){
                string[] p=lines[i].Split('|');if(p.Length!=4)throw new IOException("Invalid entry.");
                string name=Decode(p[0]);string group=CheckName(name);
                long length;
                if(!seen.Add(name) || Ignore.Equals(name,keep) || p[1]!=(mode=="Sort"?group:"Quarantine") ||
                   !Int64.TryParse(p[2],NumberStyles.None,CultureInfo.InvariantCulture,out length) || length<0 || length>PerFile ||
                   !Regex.IsMatch(p[3],@"^[a-f0-9]{64}$") || (mode=="Duplicates" && p[3]!=keepHash))throw new IOException("Invalid journal entry.");
                total+=length;if(total>PerPlan)throw new IOException("Journal exceeds budget.");
                entries.Add(new MoveEntry(name,p[1],length,p[3]));
            }
            return new MovePlan(root,id,mode,keep,keepHash,entries.ToArray());
        }
        public static string[] ListOperations(string folder) {
            string root=ValidateRoot(folder),baseDir=Path.Combine(root,BaseName);
            if(!Exists(baseDir))return new string[0];CheckDirectory(baseDir);
            return Directory.EnumerateDirectories(baseDir,"op-*",SearchOption.TopDirectoryOnly).Select(Path.GetFileName)
                .Where(s=>Regex.IsMatch(s,@"^op-[a-f0-9]{32}$")).Take(500).OrderBy(s=>s).ToArray();
        }
        public static Task<MovePlan> PrepareAsync(string folder,string[] files,string mode,string keep) {
            return Task.Factory.StartNew(()=>Prepare(folder,files,mode,keep));
        }
        public static Task<MoveResult> ApplyAsync(MovePlan plan) {
            return Task.Factory.StartNew(()=>Apply(plan));
        }
        public static Task<MoveResult> RestoreAsync(string folder,string id) {
            return Task.Factory.StartNew(()=>Restore(folder,id));
        }
        public static MoveResult Apply(MovePlan plan) {
            if(plan==null)throw new ArgumentNullException("plan");
            string root=ValidateRoot(plan.Root);
            // Validate every planned input before any write, then again before each move.
            FileStream keep=null;
            try {
                if(plan.Mode=="Duplicates"){
                    keep=OpenChecked(Path.Combine(root,plan.Keep));
                    if(Hash(keep)!=plan.KeepHash)throw new IOException("Retained file changed.");
                }
                foreach(MoveEntry e in plan.Entries){Verify(Path.Combine(root,e.Name),e);if(Exists(plan.Destination(e)))throw new IOException("Destination exists.");}
                WriteManifest(plan);
                var messages=new List<string>();int moved=0,conflicts=0;
                foreach(MoveEntry e in plan.Entries){
                    try{
                        ValidateRoot(root);
                        string src=Path.Combine(root,e.Name),dest=plan.Destination(e);
                        EnsureDirectory(Path.GetDirectoryName(dest));Verify(src,e);
                        if(Exists(dest))throw new IOException("Destination exists.");
                        File.Move(src,dest);moved++;
                        Verify(dest,e);messages.Add("MOVED: "+e.Name);
                    }catch(Exception ex){conflicts++;messages.Add("STOP: "+e.Name+" | "+ex.Message);break;}
                }
                return new MoveResult{Transaction=plan.Id,Messages=messages.ToArray(),Moved=moved,Conflicts=conflicts};
            } finally {if(keep!=null)keep.Dispose();}
        }
        public static MoveResult Restore(string folder,string id) {
            MovePlan p=Load(folder,id);var messages=new List<string>();int moved=0,conflicts=0;
            foreach(MoveEntry e in p.Entries.Reverse()){
                string dest=Path.Combine(p.Root,e.Name),src=p.Destination(e);
                try {
                    ValidateRoot(p.Root);
                    if(!Exists(src)){
                        if(Exists(dest)){Verify(dest,e);messages.Add("UNCHANGED: "+e.Name);continue;}
                        throw new IOException("Both paths missing.");
                    }
                    if(Exists(dest))throw new IOException("Original path occupied; no overwrite.");
                    Verify(src,e);File.Move(src,dest);moved++;Verify(dest,e);messages.Add("RESTORED: "+e.Name);
                }catch(Exception ex){conflicts++;messages.Add("CONFLICT: "+e.Name+" | "+ex.Message);}
            }
            return new MoveResult{Transaction=id,Messages=messages.ToArray(),Moved=moved,Conflicts=conflicts};
        }
    }
}
