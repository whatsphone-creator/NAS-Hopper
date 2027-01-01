# Run from a clean source build in a separate Windows PowerShell process.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'RcloneDrives.ps1') -CoreOnly
function Assert-Result($ok,[string]$name){
    if(-not $ok){throw $name}
    'PASS '+$name
}
function Test-Rejection([scriptblock]$call,[string]$key){
    $reason=''
    try{$null=& $call}catch{$reason=$_.Exception.Message}
    Assert-Result ($reason -eq $key) $key
}
$sample='https://nas.invalid:5006/Studio/Photos%2027/'
Assert-Result ((Resolve-DavEndpoint $sample '' '/' $false).Url -ceq $sample) 'Full pasted URL'
Assert-Result ((Resolve-DavEndpoint '[2001:db8::1]' '8443' '/docs' $true).Url -ceq 'https://[2001:db8::1]:8443/docs') 'IPv6 URL'
Test-Rejection {Resolve-DavEndpoint $sample '5005' '' $true} PortConflict
Test-Rejection {Resolve-DavEndpoint $sample '' 'archive' $true} FolderConflict
Test-Rejection {Resolve-DavEndpoint 'nas.invalid' '65536' '' $true} InvalidPort
Test-Rejection {Resolve-DavEndpoint 'https://nas.invalid/photos#tag' '' '' $true} BadUrl
& {
    function Get-LanPeerAddress($url){if($url -eq 'https://nas.invalid/'){'192.0.2.23'}}
    $lookup={param($ip) if($ip -ceq '192.0.2.23'){'02-00-00-00-00-01'}}
    $drive=@{lanUrl='https://nas.invalid/';lanMac='02-00-00-00-00-01'}
    $drive=[pscustomobject]$drive
    Assert-Result ((Get-LanMac $drive.lanUrl $lookup) -ceq $drive.lanMac) 'Numeric peer for hostname'
    Assert-Result ((Test-OwnLan $drive $lookup) -eq 'ok') 'Trusted peer'
    $drive.lanMac='02-00-00-00-00-02'
    Assert-Result ((Test-OwnLan $drive $lookup) -eq 'mismatch') 'Changed peer rejected'
}
& {
    $script:list=@()
    function Read-DriveConfig{return $script:list}
    $photos=-join [char[]](0x76F8,0x7C3F)
    $q=[pscustomobject]@{letter='Q:';name=$photos;remote='nas_invalid:';networkMode=$true}
    $script:list=@($q)
    Assert-Result ((Get-MountArgLine $q) -clike "*--network-mode --volname $photos --log-file*") 'Chinese drive name reaches Explorer'
    $script:list=@($q,[pscustomobject]@{letter='R:';name=$photos;remote='other:'})
    Assert-Result ((Get-VolumeName $q) -ceq "$photos Q") 'Equal drive names stay unique'
    $q.name=$photos*20
    $script:list=@($q)
    Assert-Result ((Get-VolumeName $q) -ceq ($photos*5)) 'Long Chinese name is cut between characters'
    $q.name=' \\nas:5006/Photos, "2027" '
    Assert-Result ((Get-VolumeName $q) -ceq 'nas 5006 Photos 2027') 'Characters that Windows or WinFsp rejects'
    $q.name='...'
    Assert-Result ((Get-MountArgLine $q) -notlike '*--volname*') 'Empty label falls back to the remote name'
}
& {
    function L($key){$key}
    # Messages printed by rclone 1.75.1.
    foreach($case in @(
        @("ERROR : error listing: couldn't list files: 401 Unauthorized: 401 Unauthorized",'AuthError'),
        @('ERROR : error listing: directory not found','PathError'),
        @("couldn't list files: 405 Method Not Allowed",'DavError'),
        @('Propfind "https://nas.invalid:5006/": tls: failed to verify certificate: x509: certificate signed by unknown authority','CertTrust'),
        @('Propfind "https://192.0.2.5:5006/": tls: failed to verify certificate: x509: cannot validate certificate for 192.0.2.5 because it doesn''t contain any IP SANs','CertName'),
        @('tls: failed to verify certificate: x509: certificate is valid for nas.invalid, not other.invalid','CertName'),
        @('tls: failed to verify certificate: x509: certificate has expired or is not yet valid','CertError'),
        @('Propfind "https://nas.invalid:5005/": http: server gave HTTP response to HTTPS client','NotHttps'),
        @('Propfind "https://nas.invalid:401/404/": dial tcp: lookup nas.invalid: no such host','ConnectError'),
        @('timeout','ConnectError')
    )){Assert-Result ((Get-FriendlyError $case[0]) -ceq $case[1]) ('Connection message '+$case[1])}
}
$temp=Join-Path $PSScriptRoot ('trial-'+[guid]::NewGuid().ToString('N'))
$meta=Join-Path $temp 'metadata'
$data=Join-Path $temp 'cache'
[void][IO.Directory]::CreateDirectory($meta)
[void][IO.Directory]::CreateDirectory($data)
$entry=Join-Path $meta 'item'
$payload=Join-Path $data 'item'
try{
    $d=[pscustomobject]@{cacheMode='writes';remote='studio:'}
    $a=@{Meta=$meta;CachePath=$data;Cache=0;Files=2;Busy=$false}
    foreach($case in @('1.70.3.0',$false),@('1.71.0.0',$true),@('0.0.0.0',$true)){
        $file=Join-Path $temp ($case[0]+'.dll')
        Add-Type -TypeDefinition ('[assembly: System.Reflection.AssemblyFileVersion("'+$case[0]+'")] public class V'+$case[0].Replace('.','_')+' {}') -OutputAssembly $file
        Assert-Result ((Test-RcloneVersion $file) -eq $case[1]) ('rclone version '+$case[0])
        [IO.File]::Delete($file)
    }
    [IO.File]::WriteAllText($payload,'sample')
    Assert-Result ((Get-SafeDirty $d $a) -eq -1) 'Missing disk metadata blocks eject'
    [IO.File]::WriteAllText($entry,'{"Dirty":true}')
    Assert-Result ((Get-SafeDirty $d $a) -eq 1) 'Dirty disk entry'
    [IO.File]::WriteAllText($entry,'{"Dirty":false}')
    Assert-Result ((Get-SafeDirty $d $a) -eq 0) 'Read-only handle needs no extra disk entry'
    $a.CachePath=''
    Assert-Result ((Get-SafeDirty $d $a) -eq -1) 'Unverified cache fails closed'
    $vfs=@{diskCache=@{uploadsInProgress=0}}
    $speed=Convert-TransferStats @{transferring=@(@{speed=34;size=-1})} $vfs $d
    Assert-Result ($speed.Other -eq 34 -and $speed.Down -eq 0 -and $speed.ETA -lt 0) 'Unclassified transfer'
    Test-Rejection {Convert-TransferStats @{transferring=@($null)} $vfs $d} 'Incomplete transfer entry'
}finally{
    [IO.File]::Delete($payload)
    [IO.File]::Delete($entry)
    [IO.Directory]::Delete($meta)
    [IO.Directory]::Delete($data)
    [IO.Directory]::Delete($temp)
}
& {
    . (Join-Path $PSScriptRoot 'Update-Package.ps1') -Mode Library
    Add-Type -AssemblyName System.IO.Compression
    function New-Package($entries){
        $stream=[IO.MemoryStream]::new()
        $zip=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$true)
        foreach($name in $entries){
            $part=$zip.CreateEntry($name).Open()
            $bytes=[Text.Encoding]::ASCII.GetBytes($(if($name -eq 'version.txt'){'9.9.9'}else{"new $name"}))
            try{$part.Write($bytes,0,$bytes.Length)}finally{$part.Dispose()}
        }
        $zip.Dispose()
        return ,$stream.ToArray()
    }
    function Read-Package($entries){
        $data=New-Package $entries
        $sha=[Security.Cryptography.SHA256]::Create()
        $hash=[BitConverter]::ToString($sha.ComputeHash($data)).Replace('-','')
        return Test-Archive $data $hash '9.9.9'
    }
    $next=@($packageFiles|Where-Object {$_ -ne 'Launch.ps1'})+'Uninstall.ps1'
    $files=Read-Package $next
    Assert-Result ($files.Count -eq 16 -and $files.ContainsKey('Uninstall.ps1')) 'Updater accepts added and retired files'
    foreach($name in 'drives.json','rclone.conf','RCLONE.exe','session-Q.bin','preferences.json','..\evil.ps1','sub/evil.ps1','launch.PS1'){
        Test-Rejection {Read-Package (@($packageFiles)+$name)} 'Unexpected archive entry'
    }
    Test-Rejection {Read-Package @($packageFiles|Where-Object {$_ -ne 'Update-Package.ps1'})} 'Missing package file'
    $app=Join-Path $PSScriptRoot ('trial-'+[guid]::NewGuid().ToString('N'))
    $saved=Join-Path $app 'rollback'
    try{
        [void][IO.Directory]::CreateDirectory($app)
        foreach($name in @($packageFiles)+'drives.json'){[IO.File]::WriteAllText((Join-Path $app $name),"old $name")}
        $read={param($name) [IO.File]::ReadAllText((Join-Path $app $name))}
        Install-PackageFiles $files $app $saved
        Assert-Result ((& $read 'Uninstall.ps1') -ceq 'new Uninstall.ps1' -and (& $read 'version.txt') -ceq '9.9.9' -and (& $read 'Launch.ps1') -ceq 'old Launch.ps1') 'Update adds a file'
        Restore-PackageFiles @($files.Keys) $app $saved
        Assert-Result (-not [IO.File]::Exists((Join-Path $app 'Uninstall.ps1')) -and (& $read 'version.txt') -ceq 'old version.txt' -and (& $read 'Settings.ps1') -ceq 'old Settings.ps1') 'Rollback removes the added file'
        Assert-Result ((& $read 'drives.json') -ceq 'old drives.json') 'Update leaves settings alone'
        # A locked file must undo the files replaced before it.
        [IO.Directory]::Delete($saved,$true)
        $lock=[IO.File]::Open((Join-Path $app 'Updates.ps1'),'Open','Read','Read')
        $stopped=$false
        try{Install-PackageFiles $files $app $saved}catch{$stopped=$true}finally{$lock.Dispose()}
        Assert-Result ($stopped -and (& $read 'DrivesV2.dll') -ceq 'old DrivesV2.dll' -and -not [IO.File]::Exists((Join-Path $app 'Uninstall.ps1'))) 'Failed update restores earlier files'
    }finally{if([IO.Directory]::Exists($app)){[IO.Directory]::Delete($app,$true)}}
}
