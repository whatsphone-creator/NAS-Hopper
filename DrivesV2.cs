using System;
using System.Net;
using System.Net.Sockets;
using System.IO;
using System.Text;
using System.Threading;
using System.Diagnostics;
using System.Security.Cryptography;
using System.Web.Script.Serialization;
using System.Collections.Generic;
using System.Threading.Tasks;
using Microsoft.Win32;

namespace RcloneDrives {
 public static class V2 {
  static byte[] RandomBytes(int size) {var a=new byte[size]; using(var r=RandomNumberGenerator.Create()){r.GetBytes(a);}return a;}
  public static void Save(string path,byte[] bytes) {
   string tmp=path+"."+Guid.NewGuid().ToString("N")+".tmp";
   try{
    File.WriteAllBytes(tmp,bytes);
    if(File.Exists(path)) File.Replace(tmp,path,null); else File.Move(tmp,path);
   } finally { if(File.Exists(tmp)) File.Delete(tmp); }
  }
  static readonly byte[] salt=Encoding.ASCII.GetBytes("RcloneDrives.local.v2");
  static string Ticket(string root,string drive){
    if(drive.Length!=2 || drive[1]!=':' || drive[0]<'A' || drive[0]>'Z') throw new ArgumentException();
    return Path.Combine(root,"session-"+drive[0]+".bin");
  }
  static string[] ReadTicket(string root,string drive,int pid){
    var packet=File.ReadAllBytes(Ticket(root,drive));
    var s=Encoding.UTF8.GetString(ProtectedData.Unprotect(packet,salt,DataProtectionScope.CurrentUser)).Split('|');
    // If the second atomic write failed after launch, use the saved port and
    // credential only for a matching local process. Get-Activity verifies core/pid.
    if(s.Length==4 && s[0]=="pending"){
     using(var child=Process.GetProcessById(pid)){
       s[0]=pid.ToString();s[1]=child.StartTime.ToUniversalTime().Ticks.ToString();
     }
    }
    using(var p=Process.GetProcessById(pid)){
     if(s.Length!=4 || s[0]!=pid.ToString() || s[1]!=p.StartTime.ToUniversalTime().Ticks.ToString()
       || !String.Equals(p.MainModule.FileName, Path.Combine(root,"rclone.exe"),StringComparison.OrdinalIgnoreCase))
        throw new InvalidOperationException("Mount identity mismatch");
    }
    return s;
  }
  public static int Start(string root,string letter,string args){
    string path=Ticket(root,letter);
    using(var gate=new Mutex(false,@"Local\NAS-Hopper-Mount-"+letter[0])){
     if(!gate.WaitOne(0)) throw new InvalidOperationException("A mount is already starting.");
     try{
      if(Array.IndexOf(Directory.GetLogicalDrives(),letter+"\\")>=0)throw new InvalidOperationException("Drive is in use.");
      if(File.Exists(path)){
       var info=Encoding.UTF8.GetString(ProtectedData.Unprotect(File.ReadAllBytes(path),salt,DataProtectionScope.CurrentUser)).Split('|');
       if(info.Length==4 && info[0]=="pending"){
         int port=int.Parse(info[2]);
         using(var query=new System.Management.ManagementObjectSearcher("SELECT ExecutablePath, CommandLine FROM Win32_Process WHERE Name='rclone.exe'"))
         using(var matches=query.Get()){
          foreach(System.Management.ManagementObject row in matches){
           if(String.Equals(row["ExecutablePath"] as string,Path.Combine(root,"rclone.exe"),StringComparison.OrdinalIgnoreCase)
              && (" "+row["CommandLine"]+" ").Contains(" --rc-addr 127.0.0.1:"+port+" "))
            throw new InvalidOperationException("A mount is being recovered.");
          }
         }
       }
       int prev;
       if(info.Length==4 && int.TryParse(info[0],out prev)){
        try{using(var p=Process.GetProcessById(prev)){if(p.StartTime.ToUniversalTime().Ticks.ToString()==info[1])throw new InvalidOperationException("Drive already managed.");}}
        catch(ArgumentException){}
       }
      }
      return StartLocked(root,letter,args,path);
     }finally{gate.ReleaseMutex();}
    }
  }
  static int StartLocked(string root,string letter,string args,string path){
    var listener=new TcpListener(IPAddress.Loopback,0);
    listener.Server.ExclusiveAddressUse=true;listener.Start();
    int port=((IPEndPoint)listener.LocalEndpoint).Port;
    string secret=Convert.ToBase64String(RandomBytes(32));
    var info=new ProcessStartInfo(Path.Combine(root,"rclone.exe"),args+" --rc --rc-addr 127.0.0.1:"+port);
    info.WorkingDirectory=root;info.UseShellExecute=false;info.CreateNoWindow=true;
    info.EnvironmentVariables.Remove("NAS_HOPPER_GITHUB_TOKEN");
    info.EnvironmentVariables["RCLONE_RC_USER"]="drives";
    info.EnvironmentVariables["RCLONE_RC_PASS"]=secret;
    info.EnvironmentVariables["RCLONE_RC_NO_AUTH"]="false";
    info.EnvironmentVariables["RCLONE_CONFIG"]=Path.Combine(root,"rclone.conf");
    listener.Stop();
    // Persist the random endpoint credentials before the child can start.
    Save(path,ProtectedData.Protect(Encoding.UTF8.GetBytes("pending|0|"+port+"|"+secret),salt,DataProtectionScope.CurrentUser));
    using(var p=Process.Start(info)){
     var packet=Encoding.UTF8.GetBytes(p.Id+"|"+p.StartTime.ToUniversalTime().Ticks+"|"+port+"|"+secret);
     byte[] data=ProtectedData.Protect(packet,salt,DataProtectionScope.CurrentUser);
     for(int attempt=0;;attempt++) {
      try{Save(path,data);break;}catch(Exception ex){
       if(!(ex is IOException || ex is UnauthorizedAccessException))throw;
       if(attempt>=3)break;
       Thread.Sleep(100);
      }
     }
     return p.Id;
    }
  }
  public static string Request(string root,string letter,int pid,string method){
    if(method!="core/stats" && method!="vfs/stats" && method!="core/pid" && method!="core/quit" && method!="vfs/forget") throw new ArgumentException();
    string[] s=ReadTicket(root,letter,pid);
    var req=(HttpWebRequest)WebRequest.Create("http://127.0.0.1:"+int.Parse(s[2])+"/"+method);
    req.Method="POST"; req.Proxy=null;req.AllowAutoRedirect=false;req.Timeout=1400; req.ReadWriteTimeout=1400;
    req.ContentType="application/json";req.ContentLength=2;req.ServicePoint.Expect100Continue=false;
    req.Headers["Authorization"]="Basic "+Convert.ToBase64String(Encoding.ASCII.GetBytes("drives:"+s[3]));
    using(var body=req.GetRequestStream()){body.Write(new byte[]{123,125},0,2);}
    using(var res=req.GetResponse())using(var reader=new StreamReader(res.GetResponseStream(),Encoding.UTF8))return reader.ReadToEnd();
  }
  public static int Probe(string url){
   Uri u;
   if(!Uri.TryCreate(url,UriKind.Absolute,out u) || (u.Scheme!="https" && u.Scheme!="http"))return -2;
   var sw=Stopwatch.StartNew();
   try{using(var c=new TcpClient()){var t=c.ConnectAsync(u.DnsSafeHost,u.Port);
    if(t.Wait(1100) && c.Connected)return Math.Max(1,(int)sw.ElapsedMilliseconds);}}
   catch{}return -1;
  }
  static int change;
  static void Wake(object sender, PowerModeChangedEventArgs e){ if(e.Mode==PowerModes.Resume)Interlocked.Increment(ref change); }
  static void Network(object sender,EventArgs e){Interlocked.Increment(ref change);}
  public static int Changes {get{return Interlocked.CompareExchange(ref change,0,0);}}
  public static void Listen(){ System.Net.NetworkInformation.NetworkChange.NetworkAddressChanged+=Network; SystemEvents.PowerModeChanged+=Wake; }
  public static void Unlisten(){ System.Net.NetworkInformation.NetworkChange.NetworkAddressChanged-=Network; SystemEvents.PowerModeChanged-=Wake; }
  public static string Space(string drive) {
   try {
    var d=new DriveInfo(drive);
    if(d.TotalSize>0 && d.TotalSize<9000000000000000000L) return d.AvailableFreeSpace.ToString()+"|"+d.TotalSize.ToString();
   } catch{}return "";
  }
  public static Task<string> SpaceAsync(string drive){return Task.Run<string>(()=>Space(drive));}
  public static int Dirty(string root) { return Dirty(root,0); }
  public static int Dirty(string root, int minimumFiles) { return Dirty(root,minimumFiles,null); }
  public static int Dirty(string root, int minimumFiles, string dataRoot) {
    if(String.IsNullOrEmpty(root))return -1;
    try{
     if(!Directory.Exists(root))return -1;
     int n=0, observed=0;
     var seen=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
     root=root.TrimEnd(Path.DirectorySeparatorChar);
     var dirs=new Stack<string>();dirs.Push(root);
     while(dirs.Count>0){
      string d=dirs.Pop();
      if((File.GetAttributes(d)&FileAttributes.ReparsePoint)!=0)return -1;
      foreach(string sub in Directory.EnumerateDirectories(d))dirs.Push(sub);
      foreach(string name in Directory.EnumerateFiles(d)){
       if((File.GetAttributes(name)&FileAttributes.ReparsePoint)!=0)return -1;
       using(var fs=new FileStream(name,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete))
       using(var rd=new StreamReader(fs)){
        if(fs.Length>4194304)return -1;
        string data=rd.ReadToEnd().Trim();
        if(!data.StartsWith("{") || !data.EndsWith("}"))return -1;
        var meta=new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(data);
        object dirty;
        if(!meta.TryGetValue("Dirty",out dirty) || !(dirty is bool))return -1;
        if(dataRoot!=null)seen.Add(name.Substring(root.Length+1));
        observed++;
        if((bool)dirty)n++;
       }
      }
     }
     if(dataRoot!=null){
      dataRoot=dataRoot.TrimEnd(Path.DirectorySeparatorChar);
      dirs.Push(dataRoot);
      while(dirs.Count>0){
       string d=dirs.Pop();
       if((File.GetAttributes(d)&FileAttributes.ReparsePoint)!=0)return -1;
       foreach(string sub in Directory.EnumerateDirectories(d))dirs.Push(sub);
       foreach(string name in Directory.EnumerateFiles(d)){
        if((File.GetAttributes(name)&FileAttributes.ReparsePoint)!=0 ||
           !seen.Contains(name.Substring(dataRoot.Length+1)))return -1;
       }
      }
     }
     return observed < minimumFiles ? -1 : n;
    }catch{return -1;}
  }
 }
}

namespace RcloneDrives {
 public static class PortableSettings {
  public static Task<byte[]> PackAsync(byte[] drives,byte[] config,string pass){
   return Task.Run(()=>Pack(drives,config,pass));
  }
  public static Task<byte[][]> UnpackAsync(byte[] blob,string pass){
   return Task.Run(()=>Unpack(blob,pass));
  }
  static readonly byte[] magic=Encoding.ASCII.GetBytes("RCD2BKP1");
  static byte[] Key(string pass,byte[] salt){
   if(pass==null || pass.Length<10)throw new ArgumentException("Use 10 or more characters.");
   using(var k=new Rfc2898DeriveBytes(pass,salt,200000,HashAlgorithmName.SHA256))return k.GetBytes(64);
  }
  static byte[] Slice(byte[] v,int start,int count){var a=new byte[count];Buffer.BlockCopy(v,start,a,0,count);return a;}
  public static byte[] Pack(byte[] drives,byte[] config,string pass){
   if(drives.Length<2 || drives.Length>4194304 || config.Length>4194304 || config.Length==0)throw new InvalidDataException();
   var salt=new byte[16];using(var r=RandomNumberGenerator.Create()){r.GetBytes(salt);}
   byte[] key=Key(pass,salt);
   try{
    using(var aes=Aes.Create())using(var output=new MemoryStream()){
     aes.Key=Slice(key,0,32);aes.GenerateIV();aes.Mode=CipherMode.CBC;aes.Padding=PaddingMode.PKCS7;
     output.Write(magic,0,8);output.Write(salt,0,16);output.Write(aes.IV,0,16);
     using(var enc=new CryptoStream(output,aes.CreateEncryptor(),CryptoStreamMode.Write,true))
     using(var b=new BinaryWriter(enc)){b.Write(drives.Length);b.Write(drives);b.Write(config.Length);b.Write(config);}
     using(var mac=new HMACSHA256(Slice(key,32,32))){var tag=mac.ComputeHash(output.ToArray());output.Write(tag,0,32);}
     return output.ToArray();
    }
   }finally{Array.Clear(key,0,key.Length);}
  }
  public static byte[][] Unpack(byte[] blob,string pass){
   if(blob.Length<88||blob.Length>8500000||Encoding.ASCII.GetString(blob,0,8)!="RCD2BKP1")throw new InvalidDataException();
   byte[] key=Key(pass,Slice(blob,8,16));
   try{
    using(var mac=new HMACSHA256(Slice(key,32,32))){
     byte[] tag=mac.ComputeHash(blob,0,blob.Length-32);int mismatch=0;
     for(int i=0;i<32;i++)mismatch |= tag[i]^blob[blob.Length-32+i];
     if(mismatch!=0)throw new InvalidDataException("Cannot open this backup.");
    }
    using(var aes=Aes.Create()){
     aes.Key=Slice(key,0,32);aes.IV=Slice(blob,24,16);aes.Mode=CipherMode.CBC;aes.Padding=PaddingMode.PKCS7;
     using(var dec=aes.CreateDecryptor())using(var buf=new MemoryStream(dec.TransformFinalBlock(blob,40,blob.Length-72)))
     using(var br=new BinaryReader(buf)){
      int n=br.ReadInt32();if(n<2||n>4194304)throw new InvalidDataException();
      var drives=br.ReadBytes(n);int m=br.ReadInt32();if(m<1||m>4194304||m!=buf.Length-buf.Position)throw new InvalidDataException();
      return new byte[][] {drives,br.ReadBytes(m)};
     }
    }
   }finally{Array.Clear(key,0,key.Length);}
  }
 }
}


