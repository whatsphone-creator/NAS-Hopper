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
    $speed=Convert-TransferStats @{transferring=@(@{speedAvg=1e-9;size=1GB;bytes=1MB})} $vfs $d
    Assert-Result ($speed.Busy -and $speed.Pct -eq 0 -and $speed.ETA -eq -1) 'Stalled transfer has no time estimate'
    $speed=Convert-TransferStats @{transferring=@(@{speedAvg=1MB;size=1TB;bytes=0})} $vfs $d
    Assert-Result ($speed.ETA -eq 1048576) 'Long transfer keeps its time estimate'
    Test-Rejection {Convert-TransferStats @{transferring=@($null)} $vfs $d} 'Incomplete transfer entry'
}finally{
    [IO.File]::Delete($payload)
    [IO.File]::Delete($entry)
    [IO.Directory]::Delete($meta)
    [IO.Directory]::Delete($data)
    [IO.Directory]::Delete($temp)
}
