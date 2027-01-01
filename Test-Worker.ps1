# Exercise the worker with an in-memory clock, process list and drive fixtures.
$ErrorActionPreference='Stop'
class OfflineV2 {
    static [int]$Changes
    static [string[]]$Volumes
    static [object]$Task
    static [int]$Queries
    static [int]$Wan
    static [int]$Lan
    static [void] Listen(){}
    static [void] Unlisten(){}
    static [string[]] GetLogicalDrives(){return [OfflineV2]::Volumes}
    static [object] SpaceAsync([string]$unused) {
        [OfflineV2]::Queries++
        [OfflineV2]::Task=@{IsCompleted=$false;Status='';Result=''}
        return [OfflineV2]::Task
    }
    static [int] Probe([string]$url){
        if($url -like '*lan.*'){return [OfflineV2]::Lan}
        if($url -like '*wan.*'){return [OfflineV2]::Wan}
        return -2
    }
}
$script:RcloneExe='synthetic.exe'
foreach($name in 'RcloneDrives.ps1','DrivesV2.Core.ps1'){
  $src=Get-Content -LiteralPath (Join-Path $PSScriptRoot $name) -Raw
  $ast=[scriptblock]::Create($src).Ast
  foreach($def in $ast.FindAll({param($t) $t -is [Management.Automation.Language.FunctionDefinitionAst] -and $t.Name -in @('Get-RemountDelay','Get-MountMode','Get-DriveProp','Get-RemoteName','Find-MountProcess','Test-ClearToStop','Get-CacheBudget')},$false)){
      . ([scriptblock]::Create($def.Extent.Text))
  }
}
$source=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'DrivesV2.Worker.ps1') -Raw
$source=$source.Replace(". (Join-Path `$AppRoot 'RcloneDrives.ps1') -CoreOnly",'')
if ($source -match 'CoreOnly') { throw 'Unmocked entrypoint' }
$source=$source.Replace('RcloneDrives.V2','OfflineV2').Replace('[IO.Directory]::GetLogicalDrives()', '[OfflineV2]::GetLogicalDrives()')
$source=$source.Replace('while(-not $Bus.Stop){','while(-not $Bus.Stop){ Initialize-Frame')
$source=$source.Replace('$lastTick=Get-Date','$lastTick=Get-Date; Save-Frame')
$worker=[scriptblock]::Create($source)
function Get-Date {return ([datetime]'2026-12-30').AddSeconds($script:f.T)}
function Start-Sleep {}
function Get-CacheVolume {return @{AvailableFreeSpace=100GB;TotalSize=500GB}}
function Read-DriveConfig {return $script:drive}
function Get-RemoteUrls {return @{fake=$script:drive.($script:f.Mode+'Url')}}
function Get-CimInstance {
    if ($script:f.P -gt 0) {return [pscustomobject]@{CommandLine='synthetic.exe mount fake: Q:';ExecutablePath=$script:RcloneExe;ProcessId=$script:f.P}}
}
function Get-RcloneProcesses {throw 'Unmocked process request'}
function Test-OwnLan {return $script:f.Own}
function Get-SafeDirty {return $script:f.Dirty}
function Get-Activity {if($script:f.NoStats){throw 'No stats'};return @{Queue=0;Busy=$script:f.Busy}}
function Request-SafeStop {$script:stops+=$script:f.T;return $true}
function Get-DriveLogPath {return 'synthetic'}
function Read-LogErrors {return @()}
function Test-RcloneVersion {return -not $script:f.Old}
function Clear-Listing {$script:clears+=$script:f.T}
function Start-ManagedMount {$script:starts+=$script:f.T;if($script:f.Fail){throw 'startup failed'}}
function Initialize-Frame {
    $script:f=$script:frames[$script:ix]
    if ($script:f.Wake) {[OfflineV2]::Changes++}
    if ($script:f.Op){$Bus.Requests.Enqueue(@{Letter='Q:';Op=$script:f.Op})}
    [OfflineV2]::Volumes=@()
    if ($script:f.Attached){[OfflineV2]::Volumes=@('Q:\')}
    [OfflineV2]::Wan=$script:f.Wan
    [OfflineV2]::Lan=$script:f.Lan
    if ($script:f.Complete){
        [OfflineV2]::Task.IsCompleted=$true
        [OfflineV2]::Task.Status='RanToCompletion'
        [OfflineV2]::Task.Result=$script:f.Complete
    }
}
function Save-Frame {
    if ($Bus.Fault){throw "Worker error $($Bus.Fault)"}
    $r=$Bus.Snapshot.Rows[0]
    if ($r.Code -eq 'Error'){throw "Row error $($r.Diagnostic)"}
    $script:results+=$r
    $script:ix++
    if($script:ix -ge $script:frames.Count){$Bus.Stop=$true}
}
function Frame([int]$T,[hashtable]$opts=@{}){
    $v=@{T=$T;P=11;Attached=$true;Wan=10;Lan=10;Mode='wan';Own='down';Dirty=0;Busy=$false}
    foreach($k in $opts.Keys){$v[$k]=$opts[$k]}
    return $v
}
$script:drive=[pscustomobject]@{autoMount=$true;remote='fake:';letter='Q:';lanUrl='http://lan.invalid';wanUrl='https://wan.invalid'}
$script:failed=0
function Scenario([string]$title,[array]$sample,[scriptblock]$check){
    $script:frames=$sample;$script:ix=0;$script:results=@();$script:stops=@();$script:starts=@();$script:clears=@()
    [OfflineV2]::Changes=0;[OfflineV2]::Queries=0;[OfflineV2]::Task=$null
    $testbus=@{Stop=$false;Pause=$false;Messages=[Collections.Concurrent.ConcurrentQueue[object]]::new();Requests=[Collections.Concurrent.ConcurrentQueue[object]]::new()}
    try{
        & $worker $testbus '' $true
        $codes=$script:results.Code -join ','
        $space=$script:results.Space -join ','
        if(-not (& $check)){throw 'assertion failed'}
        "PASS $title, starts=[$starts] stops=[$stops] spaceQueries=$([OfflineV2]::Queries)"
    }catch{
        $script:failed++
        "FAIL $title $($_.Exception.Message) $($_.ScriptStackTrace), starts=[$starts] stops=[$stops] codes=[$codes] space=[$space]"
    }
}
Scenario 'backoff after start error' (0..520|ForEach-Object {Frame $_ @{P=0;Attached=$false;Fail=$true}}) {"$starts" -eq '0 30 90 210 510' -and $testbus.Messages.Count -eq 1}
Scenario 'occupied drive' ((Frame 0 @{P=0}),(Frame 15 @{P=0})){!$starts -and $codes -eq 'Occupied,Occupied'}
Scenario 'wake during retry' ((Frame 0 @{P=0;Attached=$false}),(Frame 5 @{Wake=$true;P=0;Attached=$false})){ "$starts" -eq '0 5' }
Scenario 'manual stop and wake' ((Frame 0 @{Op='Stop'}),(Frame 2 @{Wake=$true}),(Frame 4),(Frame 90 @{P=0;Attached=$false}),(Frame 91 @{Op='Check';P=0;Attached=$false})){ "$stops" -eq '4' -and !$starts -and !$results[-1].Goal }
Scenario 'restart preserved on wake' ((Frame 0 @{Op='Restart'}),(Frame 2 @{Wake=$true}),(Frame 4),(Frame 6 @{P=0;Attached=$false})){ "$stops" -eq '4' -and "$starts" -eq '6' }
Scenario 'stop waits on busy, dirty, unknown and missing activity' ((Frame 0 @{Op='Stop';Busy=$true}),(Frame 2 @{Dirty=1}),(Frame 4 @{Dirty=-1}),(Frame 6 @{NoStats=$true}),(Frame 8),(Frame 10)){ "$stops" -eq '10' }
Scenario 'missing volume, recovery at 40 seconds' (0..42 | ForEach-Object {Frame $_ @{Attached=$false;P=$(if($_ -gt 40){0}else{11})}}){"$stops" -eq '40' -and $results[-1].Next -eq 28}
Scenario 'missing volume, wake at 39 seconds' (0..79 | ForEach-Object {Frame $_ @{Attached=$false;Wake=($_ -eq 39)}}){"$stops" -eq '79'}
Scenario 'missing volume, blocked on dirty, volume returns' (0..60 | ForEach-Object {Frame $_ @{Attached=($_ -ge 45);Dirty=[int]($_ -lt 45)}}){!$stops -and $results[-1].On}
Scenario 'missing volume, failed network' (0..60 | ForEach-Object {Frame $_ @{Attached=$false;Wan=-1}}){!$stops -and $results[-1].Code -eq 'Unreachable'}
Scenario 'failed network twice, then returns' ((Frame 0),(Frame 15 @{Wan=-1}),(Frame 30 @{Wan=-1}),(Frame 45)){!$stops -and $codes -eq 'Online,Online,Unreachable,Online' -and !$results[2].On}
Scenario 'WAN to trusted LAN after stable polls' ((Frame 0 @{Own='ok'}),(Frame 2 @{Own='ok'}),(Frame 15 @{Own='ok'}),(Frame 17 @{P=0;Attached=$false;Own='ok'})){ "$stops" -eq '15' -and "$starts" -eq '17'}
Scenario 'LAN to unreachable WAN held' (0..3 | ForEach-Object {Frame ($_*15) @{Wan=-1;Mode='lan'}}){!$stops}
Scenario 'WAN to unreachable LAN held' (0..3 | ForEach-Object {Frame ($_*15) @{Lan=-1;Own='ok'}}){!$stops}
Scenario 'route change deferred on busy, then clean twice' ((Frame 0 @{Own='ok'}),(Frame 15 @{Own='ok';Busy=$true}),(Frame 17 @{Own='ok'}),(Frame 19 @{Own='ok'})){"$stops" -eq '19'}
Scenario 'route flaps, reset on wake' ((Frame 0 @{Own='ok'}),(Frame 15),(Frame 30 @{Own='ok'}),(Frame 45 @{Own='ok';Wake=$true})){!$stops}
Scenario 'space query hangs, one outstanding' (0..8|ForEach-Object {Frame ($_*15)}){[OfflineV2]::Queries -eq 1 -and !$results[-1].Space}
Scenario 'space query normal completion' ((Frame 0),(Frame 3 @{Complete='12|70'})){ $results[1].Space -eq '12|70' }
Scenario 'late space on wake' ((Frame 0),(Frame 3 @{Wake=$true;Complete='12|70'})){ !$results[1].Space }
Scenario 'late space after detach' ((Frame 0),(Frame 3 @{Attached=$false}),(Frame 6 @{Complete='12|70'})){ !$results[2].Space }
Scenario 'late space after process replaced' ((Frame 0),(Frame 3 @{P=20}),(Frame 6 @{P=20;Complete='12|70'})){ !$results[2].Space }
Scenario 'late space after probe fails' ((Frame 0),(Frame 15 @{Wan=-1}),(Frame 17 @{Complete='12|70';Wan=-1})){ !$results[2].Space }
Scenario 'cancel queued stop' ((Frame 0 @{Op='Stop';Busy=$true}),(Frame 2 @{Op='Start'}),(Frame 4),(Frame 6)){ !$stops -and $results[-1].Goal -and $results[-1].On }
Scenario 'missing volume, no stats' (0..5|ForEach-Object {Frame ($_*15) @{NoStats=$true;Attached=$false}}){!$stops}
Scenario 'switch blocked on dirty' (0..5|ForEach-Object {Frame ($_*15) @{Own='ok';Dirty=1}}){!$stops}
Scenario 'process gone while user eject pending' ((Frame 0 @{Op='Stop';Busy=$true}),(Frame 4 @{P=0;Attached=$false}),(Frame 90 @{P=0;Attached=$false})){ !$stops -and !$starts -and !$results[-1].Goal }
Scenario 'late space after process replaced twice, PID recycled' ((Frame 0),(Frame 3 @{P=20}),(Frame 6 @{P=11;Complete='12|70'})){ !$results[2].Space }
Scenario 'refresh reloads folder listings once' ((Frame 0),(Frame 2 @{Op='Check'}),(Frame 4),(Frame 20)){ "$clears" -eq '2' -and !$stops -and $results[-1].On }
Scenario 'refresh keeps the listing until the server answers' ((Frame 0),(Frame 2 @{Op='Check';Wan=-1}),(Frame 20)){ "$clears" -eq '20' }
Scenario 'outdated rclone is reported once, then replaced' ((Frame 0 @{P=0;Attached=$false;Old=$true}),(Frame 40 @{P=0;Attached=$false;Old=$true}),(Frame 42 @{P=0;Attached=$false})){ "$starts" -eq '42' -and $codes -eq 'RcloneOld,RcloneOld,Starting' -and $testbus.Messages.Count -eq 1 }
if($script:failed){throw "$script:failed failure(s)"}
