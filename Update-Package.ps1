param(
    [ValidateSet('Library','Check','Download','Apply')][string]$Mode='Library',
    [string]$Current,[string]$Target,[long]$Asset,[string]$Digest,
    [int]$ParentId,[string]$Ticket
)
$ErrorActionPreference='Stop'
$apiRoot='https://api.github.com/repos/whatsphone-creator/NAS-Hopper/releases/'
# Version 1.0.0 installs a package only if it holds exactly these 16 files. Keep the list while that version is in use.
$packageFiles=@('RcloneDrives.ps1','Launch.ps1','Launch-AutoMount.ps1','DrivesV2.Core.ps1','DrivesV2.Worker.ps1','DrivesV2.Ui.ps1','Locales.ps1','Settings.ps1','Updates.ps1','Update-Package.ps1','DrivesV2.Check.ps1','DrivesV2.dll','RcloneDrivesLauncher.exe','RcloneTaskbar.dll','NASHopper.ico','version.txt')
# Later versions accept added or retired files. The name rule keeps settings, sessions, logs and rclone out of reach.
$requiredFiles=@('RcloneDrives.ps1','RcloneDrivesLauncher.exe','Update-Package.ps1','version.txt')
function Test-PackageName([string]$name){
    return ($name -cmatch '^[A-Za-z][A-Za-z0-9.-]{0,63}\.(ps1|dll|exe|ico|txt)\z' -and $name -ne 'rclone.exe')
}
function Read-Limited($stream,[int]$limit){
    $buf=[byte[]]::new(32768)
    $out=[IO.MemoryStream]::new()
    try{
        while(($n=$stream.Read($buf,0,$buf.Length)) -gt 0){
            if($out.Length+$n -gt $limit){throw 'Maximum size exceeded'}
            $out.Write($buf,0,$n)
        }
        return ,$out.ToArray()
    }finally{$out.Dispose()}
}
function Get-GitHubData([long]$AssetId){
    [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
    $url=if($AssetId -gt 0){$apiRoot+'assets/'+$AssetId}else{$apiRoot+'latest'}
    for($i=0;$i -lt 4;$i++){
        $u=[uri]$url
        if($u.Scheme -ne 'https' -or $u.Port -ne 443 -or $u.UserInfo -or $u.Host -notin 'api.github.com','release-assets.githubusercontent.com','objects.githubusercontent.com'){throw 'Invalid release host'}
        $req=[Net.HttpWebRequest]::Create($u)
        $req.Timeout=15000;$req.ReadWriteTimeout=15000;$req.AllowAutoRedirect=$false;$req.UserAgent='NAS-Hopper-Desktop'
        $req.Accept=if($AssetId -gt 0){'application/octet-stream'}else{'application/vnd.github+json'}
        $res=$req.GetResponse()
        try{
            if([int]$res.StatusCode -in 301,302,303,307,308 -and $AssetId -gt 0){$url=$res.Headers['Location'];continue}
            if([int]$res.StatusCode -ne 200){throw 'Invalid response'}
            return ,(Read-Limited $res.GetResponseStream() 8388608)
        }finally{$res.Dispose()}
    }
    throw 'Too many redirects'
}
function Get-ReleasePlan($release,[version]$installed){
    if($release.draft -ne $false -or $release.prerelease -ne $false -or $release.tag_name -cnotmatch '^v(\d+\.\d+\.\d+)\z'){throw 'Invalid release'}
    $targetVersion=$Matches[1]
    if([version]$targetVersion -le $installed){return @{Result='Current'}}
    $assets=@($release.assets|Where-Object {$_.name -ceq "NAS-Hopper-$targetVersion-win-x64.zip" -and $_.state -ceq 'uploaded'})
    if($assets.Count -ne 1){throw 'Expected exactly one asset'}
    if([long]$assets[0].size -lt 1 -or [long]$assets[0].size -gt 8388608 -or [long]$assets[0].id -le 0 -or $assets[0].digest -notmatch '^sha256:[0-9a-f]{64}\z'){throw 'Invalid release asset'}
    return @{Result='Available';Target=$targetVersion;Asset=[long]$assets[0].id;Digest=$assets[0].digest.Substring(7)}
}
function Test-Archive([byte[]]$data,[string]$hash,[string]$expected){
    if($hash -notmatch '^[0-9a-f]{64}\z' -or $expected -notmatch '^\d+\.\d+\.\d+\z' -or $data.Length -gt 8388608){throw 'Invalid package'}
    $algo=[Security.Cryptography.SHA256]::Create()
    try{if([BitConverter]::ToString($algo.ComputeHash($data)).Replace('-','') -ne $hash){throw 'Digest mismatch'}}
    finally{$algo.Dispose()}
    Add-Type -AssemblyName System.IO.Compression
    $zip=[IO.Compression.ZipArchive]::new([IO.MemoryStream]::new($data),[IO.Compression.ZipArchiveMode]::Read)
    $content=@{}
    try{
        if($zip.Entries.Count -gt 64){throw 'Wrong file count'}
        foreach($e in $zip.Entries){
            $name=$e.FullName
            if(-not (Test-PackageName $name) -or $content.ContainsKey($name) -or $e.Length -lt 1 -or $e.Length -gt 2097152){throw 'Unexpected archive entry'}
            $stream=$e.Open()
            try{$content[$name]=Read-Limited $stream 2097152}finally{$stream.Dispose()}
            if($content[$name].Length -ne $e.Length){throw 'Incomplete archive'}
        }
        foreach($name in $requiredFiles){if(-not $content.ContainsKey($name)){throw 'Missing package file'}}
        if([Text.Encoding]::UTF8.GetString($content['version.txt']).Trim() -cne $expected){throw 'Wrong version'}
    }finally{$zip.Dispose()}
    return $content
}
function Restore-PackageFiles($names,$folder,$backup){
    foreach($n in $names){
        $saved=Join-Path $backup $n
        $dest=Join-Path $folder $n
        # A file without a saved copy was added by this update.
        if([IO.File]::Exists($saved)){[IO.File]::Copy($saved,$dest,$true)}else{[IO.File]::Delete($dest)}
    }
}
function Install-PackageFiles($files,$folder,$backup){
    if([IO.Directory]::Exists($backup)){throw 'Backup already exists'}
    [void][IO.Directory]::CreateDirectory($backup)
    # Replace the version last, so an interrupted update is offered again.
    $names=@($files.Keys|Where-Object {$_ -ne 'version.txt'}|Sort-Object)+'version.txt'
    foreach($n in $names){
        $dest=Join-Path $folder $n
        if([IO.Directory]::Exists($dest)){throw 'Unexpected directory'}
        if(-not [IO.File]::Exists($dest)){continue}
        if(([IO.File]::GetAttributes($dest) -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'Unexpected link'}
        [IO.File]::Copy($dest,(Join-Path $backup $n))
    }
    $done=@()
    try{
        foreach($n in $names){
            $dest=Join-Path $folder $n
            $tmp=Join-Path $backup ($n+'.new')
            [IO.File]::WriteAllBytes($tmp,$files[$n])
            if([IO.File]::Exists($dest)){[IO.File]::Replace($tmp,$dest,[NullString]::Value)}else{[IO.File]::Move($tmp,$dest)}
            $done+=$n
        }
    }catch{
        Restore-PackageFiles $done $folder $backup
        throw
    }
}
if($Mode -eq 'Library'){return}
if($Mode -eq 'Check'){
    try{
        $meta=[Text.Encoding]::UTF8.GetString((Get-GitHubData 0))|ConvertFrom-Json
        Get-ReleasePlan $meta ([version]$Current)
    }catch{
        $reason=$_.Exception
        while(-not $reason.Response -and $reason.InnerException){$reason=$reason.InnerException}
        if([int]$reason.Response.StatusCode -in 401,403,404){@{Result='NoRelease'}}else{@{Result='UpdateFailed'}}
    }
    return
}
if($Target -notmatch '^\d+\.\d+\.\d+\z' -or [version]$Target -le [version]$Current){throw 'Unexpected version'}
if($Mode -eq 'Download'){
    $latest=[Text.Encoding]::UTF8.GetString((Get-GitHubData 0))|ConvertFrom-Json
    $fresh=Get-ReleasePlan $latest ([version]$Current)
    if($fresh.Result -ne 'Available' -or $fresh.Target -ne $Target -or $fresh.Asset -ne $Asset -or $fresh.Digest -ne $Digest){throw 'Offer changed'}
    $data=Get-GitHubData $Asset
    $null=Test-Archive $data $Digest $Target
    $id=[guid]::NewGuid().ToString('N')
    [IO.File]::WriteAllBytes((Join-Path $PSScriptRoot "update-$id.zip"),$data)
    @{Result='Ready';Ticket=$id}
    return
}
if($Ticket -cnotmatch '^[0-9a-f]{32}\z'){throw 'Invalid ticket'}
$archive=Join-Path $PSScriptRoot "update-$Ticket.zip"
$backup=Join-Path $PSScriptRoot "rollback-$Ticket"
$launcher=Join-Path $PSScriptRoot 'RcloneDrivesLauncher.exe'
$applied=$false
try{
    $parent=Get-Process -Id $ParentId -ErrorAction SilentlyContinue
    if($parent -and -not $parent.WaitForExit(35000)){throw 'Manager still active'}
    if([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'version.txt')).Trim() -ne $Current){throw 'Version changed'}
    $files=Test-Archive ([IO.File]::ReadAllBytes($archive)) $Digest $Target
    Install-PackageFiles $files $PSScriptRoot $backup
    $applied=$true
    $test=[Diagnostics.ProcessStartInfo]::new()
    $test.FileName=Join-Path $PSHOME 'powershell.exe'
    $test.Arguments='-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "'+(Join-Path $PSScriptRoot 'RcloneDrives.ps1')+'" -SelfTest'
    $test.UseShellExecute=$false;$test.CreateNoWindow=$true
    $child=[Diagnostics.Process]::Start($test)
    if(-not $child.WaitForExit(60000)){$child.Kill();$child.WaitForExit();throw 'Startup check timed out'}
    if($child.ExitCode -ne 0){throw 'Startup check failed'}
}catch{
    if($applied){Restore-PackageFiles @($files.Keys) $PSScriptRoot $backup}
    $reason=if($applied){'Restored'}else{'NotApplied'}
    [IO.File]::WriteAllText((Join-Path $PSScriptRoot 'update-failed.log'),$reason)
}finally{
    # Discard only our ticket. The launcher activates an existing manager on timeout.
    try{[IO.File]::Delete($archive)}catch{}
    Start-Process -FilePath $launcher -WindowStyle Hidden
}


