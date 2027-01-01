Add-Type -Path (Join-Path $script:Root 'DrivesV2.dll')
function Get-CacheBudget([long]$Free,[long]$Total,[int]$Count) {
    $reserve=[math]::Min(20,[math]::Max(2,[math]::Ceiling($Total/1GB*0.05)))
    $room=[math]::Max(0.0,($Free/1GB)-$reserve)
    $mb=[int][math]::Min(8192,[math]::Max(256,[math]::Floor($room*512/[math]::Max(1,$Count))))
    [pscustomobject]@{Reserve="$($reserve)G";Limit="$($mb)M";Low=($Free -lt $reserve*1GB)}
}
function Get-CurrentBudget {
    $disk=Get-CacheVolume
    Get-CacheBudget $disk.AvailableFreeSpace $disk.TotalSize (@(Read-DriveConfig).Count)
}
function Get-CacheVolume {
    $dir=if($env:RCLONE_CACHE_DIR){$env:RCLONE_CACHE_DIR}else{$env:LOCALAPPDATA}
    [IO.DriveInfo]::new([IO.Path]::GetPathRoot([IO.Path]::GetFullPath($dir)))
}
# Mounts use the log rotation flags added in rclone 1.71. Older versions exit before they can write a log.
# A build without version details is not rejected.
function Test-RcloneVersion([string]$Path=$script:RcloneExe){
    if(-not [IO.File]::Exists($Path)){return $true}
    $info=[Diagnostics.FileVersionInfo]::GetVersionInfo($Path)
    return ($info.FileMajorPart -eq 0 -or [version]::new($info.FileMajorPart,$info.FileMinorPart) -ge [version]'1.71')
}
# Explorer shows the volume name. rclone cuts it at 32 bytes, which can split a Chinese character,
# so shorten it here and leave room for a drive letter.
function Get-VolumeLabel($D){
    if($D.volname){return [string]$D.volname}
    $text=([string]$D.name -replace '[\x00-\x1F\x7F\\/:*?"<>|,]',' ' -replace '\s+',' ').Trim(' .')
    $label=''
    $parts=[Globalization.StringInfo]::GetTextElementEnumerator($text)
    while($parts.MoveNext()){
        if([Text.Encoding]::UTF8.GetByteCount($label+$parts.Current) -gt 30){break}
        $label+=$parts.Current
    }
    return $label.Trim(' .')
}
function Get-VolumeName($D){
    $label=Get-VolumeLabel $D
    if(-not $label -or $D.volname){return $label}
    # Network drives need different names.
    $same=@(Read-DriveConfig|Where-Object {$_.letter -ne $D.letter -and (Get-VolumeLabel $_) -eq $label})
    if($same.Count){$label+=' '+$D.letter.Substring(0,1)}
    return $label
}
function Get-MountArgLine {
    param($D,$Budget=$null)
    if($D.letter -cnotmatch '^[D-Z]:\z' -or $D.remote -match '(^-|"|[\x00-\x1F])' -or $D.volname -match '["\x00-\x1F]'){throw 'Invalid mount settings'}
    $a=@('mount',$D.remote,$D.letter)
    if($D.networkMode){$a+='--network-mode'}
    $volume=Get-VolumeName $D
    if($volume){$a+=@('--volname',$volume)}
    if($D.cacheMode){
        if($D.cacheMode -notin @('off','minimal','writes','full')){throw 'Invalid cache mode'}
        $a+=@('--vfs-cache-mode',$D.cacheMode)
        if($D.cacheMode -ne 'off'){
            if(-not $Budget){$Budget=Get-CurrentBudget}
            if($Budget.Low){throw 'Cache volume is below the free space reserve.'}
            $a+=@('--vfs-cache-min-free-space',$Budget.Reserve,'--vfs-cache-max-size',$Budget.Limit,'--vfs-cache-poll-interval','45s')
        }
    }
    $a+=@('--log-file',(Get-DriveLogPath $D),'--log-file-max-size','5M','--log-file-max-backups','2')
    return (($a|ForEach-Object {Format-Arg $_}) -join ' ')
}
function Get-SwitchDecision {
    param([string]$Now,[string]$Own,[bool]$Dirty)
    $want=if($Own -eq 'ok'){'lan'}else{'wan'}
    $why=if($Own -eq 'mismatch'){'mismatch'}else{$null}
    if($want -ne $Now -and $Dirty){$want=$Now;$why='dirty'}
    [pscustomobject]@{Want=$want;Reason=$why}
}
function Test-WatchdogEligible {
    param($D,[hashtable]$Seen,[hashtable]$UserStopped,[bool]$ProcAlive)
    return ($D.autoMount -and -not $UserStopped.ContainsKey($D.letter) -and -not $ProcAlive)
}
function Convert-TransferStats($Stats,$Vfs,$D) {
    $disk=$Vfs.diskCache
    $up=0.0;$down=0.0;$other=0.0;$size=0.0;$done=0.0;$unk=$false;$count=0
    $remote=(Get-RemoteName $D)+':'
    foreach($t in $Stats.transferring){
        if($null -eq $t){throw 'Incomplete transfer entry'}
        $count++
        $sp=[math]::Max(0.0,[double]$t.speedAvg)
        if($sp -le 0){$sp=[math]::Max(0.0,[double]$t.speed)}
        if(([string]$t.dstFs).StartsWith($remote,[StringComparison]::OrdinalIgnoreCase)){$up+=$sp}
        elseif(([string]$t.srcFs).StartsWith($remote,[StringComparison]::OrdinalIgnoreCase)){$down+=$sp}
        elseif($disk.uploadsInProgress -gt 0 -and $disk.uploadsInProgress -eq @($Stats.transferring).Count){$up+=$sp}
        else{$other+=$sp}
        if($t.size -gt 0){$size+=$t.size;$done+=[math]::Min([double]$t.size,[double]$t.bytes)}else{$unk=$true}
    }
    $pct=-1;$eta=-1.0
    if(-not $unk -and $size -gt 0){
        $pct=[int][math]::Floor(100*$done/$size)
        if($up+$down+$other -gt 0){$eta=[math]::Ceiling(($size-$done)/($up+$down+$other))}
    }
    $queue=[int]$disk.uploadsQueued+[int]$disk.uploadsInProgress
    $busy=($count -gt 0 -or $queue -gt 0 -or $disk.erroredFiles -gt 0 -or $disk.outOfSpace)
    [pscustomobject]@{Up=$up;Down=$down;Other=$other;Count=$count;Pct=$pct;ETA=$eta;Queue=$queue;Busy=$busy;Cache=[long]$disk.bytesUsed;Files=[int]$disk.files;Meta=[string]$disk.pathMeta;CachePath=[string]$disk.path;Errors=[int]$disk.erroredFiles;Full=[bool]$disk.outOfSpace}
}
function Get-Activity($D,[int]$ProcessID) {
    $k=[string]$D.letter
    $ident=[RcloneDrives.V2]::Request($script:Root,$k,$ProcessID,'core/pid') | ConvertFrom-Json
    if($ident.pid -ne $ProcessID){throw 'Unexpected mount identity'}
    $v=[RcloneDrives.V2]::Request($script:Root,$k,$ProcessID,'vfs/stats')|ConvertFrom-Json
    $s=[RcloneDrives.V2]::Request($script:Root,$k,$ProcessID,'core/stats')|ConvertFrom-Json
    if(($s.bytes -isnot [int] -and $s.bytes -isnot [long]) -or $s.bytes -lt 0 -or -not $v.fs -or ($D.cacheMode -and $D.cacheMode -ne 'off' -and -not $v.diskCache)){throw 'Incomplete statistics'}
    if($v.diskCache){
        foreach($key in @('uploadsQueued','uploadsInProgress','erroredFiles','bytesUsed','files')){
            $n=$v.diskCache.$key
            if(($n -isnot [int] -and $n -isnot [long]) -or $n -lt 0){throw 'Invalid cache counters'}
        }
        if($v.diskCache.outOfSpace -isnot [bool] -or -not $v.diskCache.pathMeta){throw 'No cache status'}
    }
    $sample=Convert-TransferStats $s $v $D
    $sample | Add-Member -NotePropertyName TotalBytes -NotePropertyValue $s.bytes
    return $sample
}
function Get-SafeDirty($D,$Activity) {
    if($Activity -and $Activity.Meta){
        try{[void][IO.File]::GetAttributes($Activity.Meta)}catch [IO.DirectoryNotFoundException],[IO.FileNotFoundException]{
            if($Activity.Files -eq 0 -and -not $Activity.Busy -and $Activity.Cache -eq 0){return 0}
            return -1
        }catch{return -1}
        # rclone can count read-only handles without an on-disk cache record.
        # Compare persisted files by name when the disk cache directory is known.
        if($Activity.CachePath -and [IO.Directory]::Exists($Activity.CachePath)){
            return [RcloneDrives.V2]::Dirty($Activity.Meta,[int]($Activity.Cache -gt 0),$Activity.CachePath)
        }
        $minimum=[math]::Max([int]$Activity.Files,[int]($Activity.Cache -gt 0))
        return [RcloneDrives.V2]::Dirty($Activity.Meta,$minimum)
    }
    if($D.cacheMode -eq 'off' -or -not $D.cacheMode){return 0}
    try{[void][IO.File]::GetAttributes((Get-VfsMetaDir $D))}catch [IO.DirectoryNotFoundException],[IO.FileNotFoundException]{return 0}catch{return -1}
    return [RcloneDrives.V2]::Dirty((Get-VfsMetaDir $D))
}
function Test-ClearToStop($Act,[int]$Dirty) {
    return ($null -ne $Act -and $Act.Busy -is [bool] -and -not $Act.Busy -and $Dirty -eq 0)
}
function Request-SafeStop($D,[int]$ProcessID){
    try{
        $last=Get-Activity $D $ProcessID
        if(-not (Test-ClearToStop $last (Get-SafeDirty $D $last))){return $false}
        $pr=Get-Process -Id $ProcessID -ErrorAction Stop
        $fresh=Get-Activity $D $ProcessID
        if(-not (Test-ClearToStop $fresh (Get-SafeDirty $D $fresh))){return $false}
        $final=Get-Activity $D $ProcessID
        if($last.TotalBytes -ne $fresh.TotalBytes -or $fresh.TotalBytes -ne $final.TotalBytes){return $false}
        if(-not (Test-ClearToStop $final (Get-SafeDirty $D $final)) -or $fresh.Files -ne $final.Files -or $fresh.Cache -ne $final.Cache -or $fresh.Meta -ne $final.Meta){return $false}
        try{[void][RcloneDrives.V2]::Request($script:Root,$D.letter,$ProcessID,'core/quit')}catch{}
        return $pr.WaitForExit(4000)
    }catch{return $false}
}
# Drop cached folder listings so files added elsewhere appear. Pending uploads and open files are kept.
function Clear-Listing($D,[int]$ProcessID){
    [void][RcloneDrives.V2]::Request($script:Root,$D.letter,$ProcessID,'vfs/forget')
}
function Start-ManagedMount($D,[hashtable]$Urls,$UseLan=$null){
    if((Find-MountProcess -Letter $D.letter).Count -gt 0){return}
    if([IO.Directory]::GetLogicalDrives() -contains ($D.letter+'\')){throw 'Drive letter occupied'}
    $mode=Sync-RemoteUrl -D $D -UseLan $UseLan -Urls $Urls
    if($mode){
        $target=if($mode -eq 'lan'){$D.lanUrl}else{$D.wanUrl}
        if($Urls[(Get-RemoteName $D)] -cne $target){throw 'Connection update failed'}
    }
    $argline=Get-MountArgLine $D
    [void][RcloneDrives.V2]::Start($script:Root,$D.letter,$argline)
}
function Test-ImportedSettings([byte[]]$Data){
    $text=[Text.UTF8Encoding]::new($false,$true).GetString($Data).TrimStart([char]0xfeff)
    if(-not $text.TrimStart().StartsWith('[')){throw 'Expected drive list'}
    $seen=@{}
    $dd=ConvertFrom-Json -InputObject $text -ErrorAction Stop
    foreach($d in $dd){
        if($null -eq $d -or $d -isnot [pscustomobject] -or $d.letter -isnot [string] -or $d.remote -isnot [string]){throw 'Invalid entry'}
        foreach($field in 'name','remote','letter','volname','lanUrl','wanUrl','lanMac','cacheMode'){
            $value=$d.$field
            if($null -ne $value -and ($value -isnot [string] -or $value -match '[\x00-\x1F\x7F"]')){throw 'Invalid text'}
        }
        if($d.letter -cnotmatch '^[D-Z]:\z' -or $seen[$d.letter] -or $d.remote -notmatch '^(?![ -])[^:\\/]+:.*\z' -or [string]::IsNullOrWhiteSpace(($d.remote -split ':',2)[0]) -or $d.cacheMode -notin @('writes','full','minimal','off',$null,'') -or $d.autoMount -isnot [bool]){throw 'Invalid mount'}
        if($null -ne $d.networkMode -and $d.networkMode -isnot [bool]){throw 'Invalid network flag'}
        $seen[$d.letter]=$true
    }
    return $seen.Count
}


function Resolve-DavEndpoint([string]$server,[string]$port,[string]$folder,[bool]$secure){
    $scheme=if($secure){'https'}else{'http'}
    if($server -match '^(https?)://'){
        $scheme=$Matches[1].ToLowerInvariant()
        $server=$server.Substring($scheme.Length+3)
    }
    if($server -notmatch '^(\[[\da-fA-F:.]+\]|[^:/\s@?#\\]+)(?::([^/]+))?(/[^?#\\]*)?\z'){throw 'BadUrl'}
    $hostname=$Matches[1];$embedded=$Matches[2];$path=$Matches[3]
    foreach($p in $port,$embedded){
        if($p -and ($p -notmatch '^[0-9]{1,5}$' -or [int]$p -lt 1 -or [int]$p -gt 65535)){throw 'InvalidPort'}
    }
    if($embedded -and $port -and [int]$port -ne [int]$embedded){throw 'PortConflict'}
    if($embedded){$port=$embedded}
    $folder=$folder.TrimStart('/')
    if($folder -match '[?#\\]'){throw 'BadUrl'}
    if($path -and $path -ne '/'){
        if($folder -and $folder.TrimEnd('/') -cne $path.Substring(1).TrimEnd('/')){throw 'FolderConflict'}
        $folder=$path.Substring(1)
    }
    $url=$scheme+'://'+$hostname
    if($port){$url+=':'+$port}
    if($folder -or $path -eq '/'){$url+='/'+$folder}
    if(-not (Test-ServerUrl $url)){throw 'BadUrl'}
    return @{Url=$url;Server=$hostname}
}
function Test-ServerUrl([string]$value){
    $uri=$null
    return ($value -notmatch '[\x00-\x1f"\\]' -and [uri]::TryCreate($value,[UriKind]::Absolute,[ref]$uri) -and $uri.Scheme -in 'http','https' -and $uri.Host -and -not $uri.UserInfo -and -not $uri.Fragment)
}
function Test-SettingsPair([byte[]]$Drives,[byte[]]$Config){
    $count=Test-ImportedSettings $Drives
    $confText=[Text.UTF8Encoding]::new($false,$true).GetString($Config).TrimStart([char]0xfeff)
    if($confText -match '(?im)^\s*(password_command|command|ssh|shell|ask_password|config_pass_command)\s*=' -or $confText.Contains([char]0)){throw 'Unsupported connection settings'}
    $sections=@{}
    $section=''
    foreach($line in $confText.Split([char]10)){
        if($line.Trim() -match '^\[([^\]]+)\]$'){
            $section=$Matches[1]
            if($sections.ContainsKey($section)){throw 'Duplicate connection'}
            $sections[$section]=$false
        }elseif($section -and $line -match '^\s*type\s*=\s*[\w-]+'){$sections[$section]=$true}
    }
    $drivesText=[Text.Encoding]::UTF8.GetString($Drives).TrimStart([char]0xfeff)
    $list=ConvertFrom-Json -InputObject $drivesText
    $usedRemotes=@{}
    foreach($d in $list){
        $remoteName=Get-RemoteName $d
        if($usedRemotes[$remoteName]){throw 'DuplicateRemote'}
        $usedRemotes[$remoteName]=$true
        if(-not $sections[(Get-RemoteName $d)]){throw 'Missing connection'}
        foreach($addr in $d.lanUrl,$d.wanUrl){
            if($addr -and -not (Test-ServerUrl $addr)){throw 'Bad address'}
        }
    }
    return $count
}
function Get-PortableDriveBytes{
    $oldJson=[Text.Encoding]::UTF8.GetBytes('[]')
    if([IO.File]::Exists($script:ConfigPath)){
        $oldJson=[IO.File]::ReadAllBytes($script:ConfigPath)
        $oldText=[Text.Encoding]::UTF8.GetString($oldJson).TrimStart([char]0xfeff).Trim()
        if(-not $oldText.StartsWith('[')){
            $oldJson=[Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject @(Read-DriveConfig) -Depth 6))
        }
    }
    return ,$oldJson
}
function Wait-PortableOperation($task){
    # Keep the message loop responsive without permitting a second operation.
    $hasUi=$form -and $form.GetType().FullName -eq 'System.Windows.Forms.Form'
    if($hasUi){
        $priorEnabled=$form.Enabled
        $priorText=$footer.Text
        $footer.Text=L 'BackupProgress'
        $form.Enabled=$false
    }
    try{
        while(-not $task.IsCompleted){
            if($hasUi){[Windows.Forms.Application]::DoEvents()}
            Start-Sleep -Milliseconds 50
        }
        return ,$task.GetAwaiter().GetResult()
    }finally{
        if($hasUi){$form.Enabled=$priorEnabled;$footer.Text=$priorText}
        if($task.IsCompleted){$task.Dispose()}
    }
}
function Save-SettingsPair([byte[]]$Drives,[byte[]]$Config,[string]$Password,[switch]$AllowRepair){
    $null=Test-SettingsPair $Drives $Config
    $oldJson=Get-PortableDriveBytes
    $exists=[IO.File]::Exists($env:RCLONE_CONFIG)
    $oldIni=[byte[]]@()
    if($exists){$oldIni=[IO.File]::ReadAllBytes($env:RCLONE_CONFIG)}
    $rollbackIni=$oldIni
    if(-not $oldIni.Length){$oldIni=[Text.Encoding]::UTF8.GetBytes([Environment]::NewLine)}
    $suffix='.nhbackup'
    try{$null=Test-SettingsPair $oldJson $oldIni}
    catch{
        # Repair only a broken connection file. Never guess which letters are active.
        $null=Test-ImportedSettings $oldJson
        if(-not $AllowRepair){throw 'RepairRequired'}
        $suffix='.nhrecovery'
    }
    $backup=Join-Path $script:Root ('before-restore-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff')+$suffix)
    $packet=Wait-PortableOperation ([RcloneDrives.PortableSettings]::PackAsync($oldJson,$oldIni,$Password))
    [RcloneDrives.V2]::Save($backup,$packet)
    if([IO.File]::Exists($env:RCLONE_CONFIG) -ne $exists -or
       ($exists -and -not [Collections.StructuralComparisons]::StructuralEqualityComparer.Equals($rollbackIni,[IO.File]::ReadAllBytes($env:RCLONE_CONFIG))) -or
       -not [Collections.StructuralComparisons]::StructuralEqualityComparer.Equals($oldJson,(Get-PortableDriveBytes))){throw 'SettingsChanged'}
    if($bus -and -not (Test-SettingsIdle @(Read-DriveConfig))){throw 'Busy'}
    [RcloneDrives.V2]::Save($env:RCLONE_CONFIG,$Config)
    try{[RcloneDrives.V2]::Save($script:ConfigPath,$Drives)}
    catch{
        if($exists){[RcloneDrives.V2]::Save($env:RCLONE_CONFIG,$rollbackIni)}
        else{[IO.File]::Delete($env:RCLONE_CONFIG)}
        throw
    }
    return $backup
}



