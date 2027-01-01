function Start-AppUpdate([bool]$manual){
    if($ui.Update){if($manual){$ui.Manual=$true};return}
    $ui.NextCheck=(Get-Date).Date.AddDays(1)
    $job=[PowerShell]::Create()
    $null=$job.AddCommand((Join-Path $script:Root 'Update-Package.ps1')).AddParameter('Current',$script:version)
    if($ui.Plan -and $manual){
        if(-not (Confirm-Action ('NAS Hopper '+$ui.Plan.Target+[Environment]::NewLine+(L 'Install')))){$job.Dispose();return}
        $null=$job.AddParameter('Mode','Download').AddParameter('Asset',$ui.Plan.Asset).AddParameter('Digest',$ui.Plan.Digest).AddParameter('Target',$ui.Plan.Target)
        $ui.UpdateText='Installing'
    }else{
        $ui.Plan=$null;$ui.PendingVersion=''
        $null=$job.AddParameter('Mode','Check')
        $ui.UpdateText='Checking'
    }
    $ui.Manual=$manual
    $ui.Handle=$job.BeginInvoke();$ui.Update=$job
    Update-Labels
}
function Receive-AppUpdate{
    if(-not $ui.Update -or -not $ui.Handle.IsCompleted){return}
    $ui.Working=$true
    $job=$ui.Update
    $ui.Update=$null
    try{
        $result=$job.EndInvoke($ui.Handle)
        # Windows PowerShell also marks a caught HTTP error as HadErrors.
        if($job.Streams.Error.Count -or $result.Count -ne 1){throw 'Update check failed'}
        $plan=$result[0]
        $ui.UpdateText='Updates'
        switch($plan.Result){
            'Available'{
                $ui.Plan=$plan;$ui.PendingVersion=$plan.Target;$ui.UpdateText='Available'
                $tray.ShowBalloonTip(5000,'NAS Hopper',((L 'Available')+'  '+$plan.Target),'Info')
                $script:Prefs.LastCheck=Get-Date -Format 'yyyy-MM-dd';Save-Preferences
                if($ui.Manual){Start-AppUpdate $true}
            }
            'Ready'{
                $argsLine='-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "'+(Join-Path $script:Root 'Update-Package.ps1')+'" -Mode Apply -Current '+$script:version+' -Target '+$ui.Plan.Target+' -Digest '+$ui.Plan.Digest+' -Ticket '+$plan.Ticket+' -ParentId '+$PID
                $si=[Diagnostics.ProcessStartInfo]::new()
                $si.FileName=Join-Path $PSHOME 'powershell.exe'
                $si.Arguments=$argsLine;$si.UseShellExecute=$false;$si.CreateNoWindow=$true
                $helper=[Diagnostics.Process]::Start($si)
                if(-not $helper){throw 'Could not start installer'}
                $ui.Quitting=$true;$form.Close()
            }
            'Current'{
                $script:Prefs.LastCheck=Get-Date -Format 'yyyy-MM-dd';Save-Preferences
                if($ui.Manual){Show-Note (L 'Current')}
            }
            'NoRelease'{if($ui.Manual){Show-Note (L 'NoRelease')}}
            default{throw 'Release check failed'}
        }
    }catch{
        $ui.Plan=$null;$ui.UpdateText='Updates';$ui.PendingVersion=''
        if($ui.Manual){Show-Note (L 'UpdateFailed') 'Warning'}
    }finally{$job.Dispose();$ui.Working=$false;if(-not $ui.Quitting){Update-Labels}}
}



