param($Bus,[string]$AppRoot,[bool]$Startup)
$ErrorActionPreference='Stop'
. (Join-Path $AppRoot 'RcloneDrives.ps1') -CoreOnly
$states=@{};$urls=@{};$lastNet=[datetime]::MinValue;$oldChange=-1;$lastLog=@{};$logAt=@{}
$lastTick=[datetime]::MinValue
function Notify($letter,$key) { $Bus.Messages.Enqueue(@{Drive=$letter;Text=$key}) }
function New-DriveState($d){
    @{Want=[bool]($Startup -and $d.autoMount);MissingSince=[datetime]::MinValue;First=$true;Attempt=0;Next=[datetime]::MinValue;Action='';Stable=0;Quiet=0;Latency=-2;Space='';SpaceTask=$null;Seen=$false;LastDirty=0;LastCheck=[datetime]::MinValue;Since=[datetime]::MinValue;Switched='';Miss=0;Pause=$false;Pending='';Code='';Pid=0;Reload=$false;Told=$false}
}
function Retry-Later($s,$now) {
    $s.Next=$now.AddSeconds((Get-RemountDelay $s.Attempt))
    $s.Attempt++;$s.Since=$now
}
function Read-DriveRow($d,$s,$procs,$now,$network,$volumes){
    $k=$d.letter
    $mounts=Find-MountProcess $k $procs
    $pr=$mounts|Where-Object {$_.ExecutablePath -eq $script:RcloneExe} | Select-Object -First 1
    $alive=($null -ne $pr)
    $attached=$volumes -contains ($k+'\')
    $connected=$attached -and $alive
    $activity=$null;$mode='';$code='Off';$isLan=$false
    $remoteName=Get-RemoteName $d
    if($s.First){
        if($alive){$s.Want=$true}
        $s.First=$false
    }
    if($s.Pid -ne [int]$pr.ProcessId){
        $s.MissingSince=[datetime]::MinValue;$s.Pending='';$s.Miss=0;$s.Quiet=0;$s.Stable=0
        $s.Pid=[int]$pr.ProcessId;$s.Since=$now;$s.LastCheck=[datetime]::MinValue
        $s.Space='';$s.SpacePid=0
    }
    # Discard late results after a detach, PID change or network transition.
    # Limit each drive to one outstanding filesystem query even when it hangs.
    if(-not $connected){$s.Space='';$s.SpacePid=0}
    if($s.SpaceTask -and $s.SpaceTask.IsCompleted){
        if($s.SpacePid -eq $s.Pid -and $s.SpaceTask.Status -eq 'RanToCompletion'){$s.Space=$s.SpaceTask.Result}
        else{$s.Space=''}
        $s.SpaceTask=$null
    }
    if($alive){
        $mode=Get-MountMode $pr $d $urls
        if(-not $d.lanUrl){$mode=''}
        $isLan=($mode -eq 'lan')
        $code=if($connected){'Online'}else{'Starting'}
        if($connected){$s.Attempt=0;$s.Seen=$true;$s.Next=[datetime]::MinValue}
        try{$activity=Get-Activity $d $pr.ProcessId}catch{$code='NoStats'}
        if($network -or $s.LastCheck -eq [datetime]::MinValue){
            $s.Latency=[RcloneDrives.V2]::Probe([string]$urls[$remoteName])
            if($connected -and $s.Latency -ne -1 -and -not $s.SpaceTask){
                $s.SpacePid=$s.Pid;$s.SpaceTask=[RcloneDrives.V2]::SpaceAsync($k)
            }
            if($s.Latency -eq -1){$s.Space='';$s.SpacePid=0}
            # Keep the cached listing while the server is unreachable.
            elseif($s.Reload -and $connected -and $activity){
                $s.Reload=$false
                try{Clear-Listing $d $pr.ProcessId}catch{}
            }
            $s.LastDirty=Get-SafeDirty $d $activity
            $s.LastCheck=$now
            if($s.Latency -eq -1){$s.Miss++}else{$s.Miss=0}
            if($d.lanUrl -and $d.wanUrl -and $urls[$remoteName]){
                $own=Test-OwnLan $d
                $wantMode=if($own -eq 'ok'){'lan'}else{'wan'}
                if($mode -ne $wantMode){
                    if($s.Pending -eq $wantMode){$s.Stable++}else{$s.Stable=1}
                    $s.Pending=$wantMode
                }else{$s.Pending='';$s.Stable=0}
            }
            else{$s.Pending='';$s.Stable=0}
            try{
                $log=Read-LogErrors (Get-DriveLogPath $d) $lastLog
                if($log.Count -gt 0 -and (-not $logAt[$k] -or ($now-$logAt[$k]).TotalMinutes -gt 5)){
                    Notify $k 'LogWarning';$logAt[$k]=$now
                }
            }catch{}
        }
        if(-not $network -and ($s.LastDirty -ne 0 -or $s.Action -or $s.Stable -ge 2)){$s.LastDirty=Get-SafeDirty $d $activity}
        if($attached){$s.MissingSince=[datetime]::MinValue}
        elseif($s.MissingSince -eq [datetime]::MinValue){$s.MissingSince=$now;$s.Quiet=0}
        if($s.Action -eq 'Recover' -and ($attached -or -not $s.Want -or $s.Latency -eq -1 -or -not $activity)){$s.Action=''}
        if(-not $attached -and ($now-$s.MissingSince).TotalSeconds -ge 40 -and $s.Want -and -not $s.Action){
            $code='Stalled'
            if($activity -and $s.Latency -ne -1 -and $now -ge $s.Next){$s.Action='Recover'}
        }
        if($s.Miss -ge 2){$code='Unreachable';$connected=$false}
        if($activity.Full -or $activity.Errors){$code='CacheError'}
        $quiet=Test-ClearToStop $activity $s.LastDirty
        if($quiet){$s.Quiet++}else{$s.Quiet=0}
        $switch=($s.Stable -ge 2 -and $s.Pending -and $s.Want)
        if($s.Action -or $switch){
            $code=if($s.Action -eq 'Stop'){'Stopping'}elseif($s.Action){'Restarting'}else{'Switching'}
            if(-not $quiet){$code=if($activity){'Waiting'}else{'NoStats'}}
            if($s.Quiet -ge 2 -and -not $Bus.Pause -and $Bus.Requests.IsEmpty){
                $eligible=$true
                if($switch -and -not $s.Action){
                    $target=if($s.Pending -eq 'lan'){$d.lanUrl}else{$d.wanUrl}
                    $eligible=(((Test-OwnLan $d) -eq 'ok') -eq ($s.Pending -eq 'lan')) -and ([RcloneDrives.V2]::Probe($target) -ge 0)
                    if(-not $eligible){$s.Pending='';$s.Stable=0}
                }
                if($s.Action -eq 'Recover' -and [IO.Directory]::GetLogicalDrives() -contains ($k+'\')){$eligible=$false;$s.Action=''}
                if($eligible -and (Request-SafeStop $d $pr.ProcessId)){
                    $recover=$s.Action -eq 'Recover'
                    $connected=$false;$alive=$false;$activity=$null;$s.Space='';$s.Latency=-2;$s.Quiet=0;$s.Stable=0;$s.Pending='';$s.Action='';$s.Next=$now.AddSeconds(1)
                    if($recover){Retry-Later $s $now}
                    $code=if($s.Want){'Restarting'}else{'Off'}
                }
            }
        }
    }else{
        $s.Latency=-2;$s.Space='';$s.Quiet=0
        if($s.Action -eq 'Stop'){$s.Want=$false}
        $s.Action=''
        if($attached -or $mounts.Count -gt 0){$code='Occupied'}
        elseif($s.Want -and -not (Test-RcloneVersion)){
            $code='RcloneOld'
            if(-not $s.Told){$s.Told=$true;Notify $k 'HintRclone'}
        }
        elseif($s.Want){
            if($now -ge $s.Next -and -not $Bus.Pause -and $Bus.Requests.IsEmpty){
                try{
                    Start-ManagedMount $d $urls
                    $code='Starting'
                } catch { $code='Retry'; if($s.Attempt -eq 0){Notify $k 'RetryNote'} }
                Retry-Later $s $now
            }else{$code='Retry'}
        }
        if($network){$s.LastDirty=Get-SafeDirty $d $null}
    }
    $remaining=[int][math]::Max(0.0,($s.Next-$now).TotalSeconds)
    $pending=[math]::Max([int]$activity.Queue,[int]$s.LastDirty)
    [pscustomobject]@{Drive=$d;Code=$code;Mode=$mode;Latency=$s.Latency;Space=$s.Space;On=$connected;Live=$alive;Pending=$pending;Stats=$activity;Next=$remaining;Goal=$s.Want;Action=$s.Action;Attempt=$s.Attempt;Unknown=($s.LastDirty -lt 0);MountId=$s.Pid}
}
function Reset-AfterWake($s,$now){
    $s.Next=$now;$s.Miss=0;$s.Stable=0;$s.Pending='';$s.Quiet=0
    $s.Space='';$s.SpacePid=0;$s.MissingSince=[datetime]::MinValue
    if($s.Action -eq 'Recover'){$s.Action=''}
    # Preserve manual stop and restart requests. Re-evaluate recovery after a grace period.
}
try{
 [RcloneDrives.V2]::Listen()
 while(-not $Bus.Stop){
    if($Bus.Pause){$Bus.Idle=$true;Start-Sleep -Milliseconds 120;continue}
    $Bus.Idle=$false
    if($Bus.Pause){continue}
    try{
        $now=Get-Date
        $gen=[RcloneDrives.V2]::Changes
        $wake=($gen -ne $oldChange -or ($now-$lastTick).TotalSeconds -gt 18)
        $oldChange=$gen
        if($wake -and $lastTick -ne [datetime]::MinValue){Start-Sleep -Milliseconds 700}
        $net=$wake -or ($now-$lastNet).TotalSeconds -ge 15
        $drives=@(Read-DriveConfig)
        foreach($d in $drives){
            if(-not $states.ContainsKey($d.letter)){$states[$d.letter]=New-DriveState $d;$net=$true}
            if($wake){Reset-AfterWake $states[$d.letter] $now}
        }
        foreach($l in @($states.Keys)){if($l -notin $drives.letter){$states.Remove($l)}}
        $req=$null
        while($Bus.Requests.TryDequeue([ref]$req)){
            $net=$true
            if($req.Op -eq 'Reset'){$states=@{};foreach($d in $drives){$s=New-DriveState $d;$s.Want=[bool]$d.autoMount;$states[$d.letter]=$s};continue}
            if($req.Op -eq 'Check'){foreach($item in $states.Values){$item.Next=$now;$item.Reload=$true};continue}
            $s=$states[$req.Letter]; if(-not $s){continue}
            $s.First=$false;$s.Want=($req.Op -ne 'Stop');$s.Next=$now;$s.Attempt=0;$s.Quiet=0
            $s.Action=if($req.Op -eq 'Start'){''}else{$req.Op}
        }
        if($net){
            $lastNet=$now
            $v=Get-RemoteUrls
            $urls=$v
        }
        $procs=@(Get-CimInstance Win32_Process -Filter "Name='rclone.exe'" -OperationTimeoutSec 5 -ErrorAction Stop)
        $volumes=[IO.Directory]::GetLogicalDrives()
        $rows=foreach($d in $drives){
            try{
                $remoteId=Get-RemoteName $d
                if(@($drives|Where-Object {(Get-RemoteName $_) -eq $remoteId}).Count -gt 1){throw 'DuplicateRemote'}
                Read-DriveRow $d $states[$d.letter] $procs $now $net $volumes}
            catch{[pscustomobject]@{Drive=$d;On=$false;Code=$(if($_.Exception.Message -eq 'DuplicateRemote'){'DuplicateRemote'}else{'Error'});Unknown=$true;Live=$true;Latency=-2;Pending=0;Diagnostic=($_.Exception.GetType().Name+' '+$_.InvocationInfo.ScriptLineNumber)}}
        }
        $disk=Get-CacheVolume
        $Bus.Snapshot=[pscustomobject]@{Rows=@($rows);Free=$disk.AvailableFreeSpace;Budget=(Get-CacheBudget $disk.AvailableFreeSpace $disk.TotalSize $drives.Count);Stamp=(Get-Date)}
        $Bus.Fault=''
    }catch{$Bus.Fault=$_.Exception.GetType().Name+' '+$_.InvocationInfo.ScriptLineNumber}
    $lastTick=Get-Date
    $Bus.Idle=$true
    $delay=if($Bus.Visible){14}else{32}
    for($j=0;$j -lt $delay -and -not $Bus.Stop -and $Bus.Requests.IsEmpty -and -not $Bus.Pause;$j++){Start-Sleep -Milliseconds 100}
 }
}finally{[RcloneDrives.V2]::Unlisten();$Bus.Idle=$true}



