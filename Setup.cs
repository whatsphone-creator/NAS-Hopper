using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Windows.Forms;

[assembly: AssemblyTitle("NAS Hopper Setup")]
[assembly: AssemblyProduct("NAS Hopper")]
[assembly: AssemblyDescription("Install NAS Hopper for the current Windows user")]

internal static class Setup {
    // This bootstrapper is AnyCPU so unsupported machines get a useful message.
    // The embedded release and the Windows PowerShell host must both be x64.
    [DllImport("kernel32.dll")]
    static extern void GetNativeSystemInfo(out SystemInfo info);
    [StructLayout(LayoutKind.Sequential, Size=64)]
    struct SystemInfo { public ushort Architecture; }

    static void Extract(string folder, List<string> ownFiles) {
        using (Stream data=Assembly.GetExecutingAssembly().GetManifestResourceStream("Setup.zip")){
            if(data==null)throw new InvalidDataException("Missing installer archive.");
            using(var sha=SHA256.Create()){
                string hash=BitConverter.ToString(sha.ComputeHash(data)).Replace("-","");
                if(hash!=SetupInfo.Sha256)throw new InvalidDataException("Damaged installer archive.");
            }
            data.Position=0;
            using(var zip=new ZipArchive(data,ZipArchiveMode.Read)){
                var allowed=new HashSet<string>(SetupInfo.Files,StringComparer.Ordinal);
                foreach(var entry in zip.Entries){
                    if(!allowed.Remove(entry.FullName)||entry.FullName!=Path.GetFileName(entry.FullName)||
                       entry.Length<=0||entry.Length>2097152)throw new InvalidDataException("Invalid installer file.");
                    string path=Path.Combine(folder,entry.FullName);
                    using(var target=new FileStream(path,FileMode.CreateNew,FileAccess.Write,FileShare.None))
                    using(var input=entry.Open()){
                        ownFiles.Add(path);
                        input.CopyTo(target);
                        if(target.Length!=entry.Length)throw new InvalidDataException("Incomplete installer file.");
                    }
                }
                if(allowed.Count!=0)throw new InvalidDataException("Incomplete installer archive.");
            }
        }
    }

    static void Run(string folder,bool check){
        string host=Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe");
        string script=Path.Combine(folder,check?"RcloneDrives.ps1":"Install.ps1");
        var info=new ProcessStartInfo {
            FileName=host, WorkingDirectory=folder, UseShellExecute=false, CreateNoWindow=true,
            RedirectStandardError=true,
            Arguments="-NoLogo -NoProfile -STA -ExecutionPolicy RemoteSigned -File \""+script+"\" "+
                      (check?"-SelfTest":"-Guided -Prebuilt")
        };
        using(var p=Process.Start(info)){
            string error=p.StandardError.ReadToEnd();
            p.WaitForExit();
            if(p.ExitCode!=0){
                string line=check ? error.Trim() : error.Trim().Split('\n')[0].Trim();
                throw new InvalidOperationException(line.Length>0?line:"Setup failed. Check the installation guide.");
            }
        }
    }

    [STAThread]
    static int Main(string[] args){
        bool check=args.Length==1 && args[0]=="--check";
        if(args.Length!=0&&!check)return 2;
        string folder=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                                   "NAS-Hopper-Setup-"+Guid.NewGuid().ToString("N"));
        var ownFiles=new List<string>();
        bool created=false;
        try{
            SystemInfo native;
            GetNativeSystemInfo(out native);
            if(native.Architecture!=9 || !Environment.Is64BitProcess)
                throw new PlatformNotSupportedException("NAS Hopper requires Windows x64 on an Intel or AMD processor.");
            if(Directory.Exists(folder))throw new IOException("Setup folder already exists.");
            Directory.CreateDirectory(folder);
            created=true;
            if((File.GetAttributes(folder)&FileAttributes.ReparsePoint)!=0)throw new IOException("Invalid setup folder.");
            Extract(folder,ownFiles);
            Run(folder,check);
            return 0;
        }catch(Exception e){
            if(check)Console.Error.WriteLine(e.ToString());
            else MessageBox.Show(e.Message,"NAS Hopper Setup",MessageBoxButtons.OK,MessageBoxIcon.Error);
            return 1;
        }finally{
            // Never recursively remove a directory containing unexpected files.
            if(created){
                foreach(string file in ownFiles)try{File.Delete(file);}catch(IOException){}catch(UnauthorizedAccessException){}
                try{Directory.Delete(folder,false);}catch(IOException){}catch(UnauthorizedAccessException){}
            }
        }
    }
}
