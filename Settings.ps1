function Read-BackupPassword($save){
    $dialog=[Windows.Forms.Form]::new()
    $dialog.AutoScaleMode='None';$dialog.ClientSize=[Drawing.Size]::new((S 480),(S 292))
    $dialog.StartPosition='CenterParent';$dialog.FormBorderStyle='FixedDialog';$dialog.MaximizeBox=$false;$dialog.MinimizeBox=$false
    $dialog.Text=L 'Backup';$dialog.Icon=$appIcon;$dialog.BackColor=$cBg;$dialog.ForeColor=$cText;$dialog.Font=$fontUI
    $dialog.Add_HandleCreated({Set-DarkTitle $this})
    $hint=if($save){L 'PassInfo'}else{L 'PassRead'}
    [void](New-Text $dialog $hint 24 12 435 71 $fontUI $cMuted)
    $fields=@()
    foreach($k in 'Password','ConfirmPass'){
        $y=95+($fields.Count*53)
        [void](New-Text $dialog (L $k) 24 $y 148 30)
        $box=New-Part $dialog ([Windows.Forms.TextBox]::new()) 176 $y 279 30
        Set-InputStyle $box;$box.UseSystemPasswordChar=$true;$box.AccessibleName=L $k
        $fields+=$box
        if(-not $save){break}
    }
    $ok=New-Part $dialog ([Windows.Forms.Button]::new()) 204 232 124 36
    $back=New-Part $dialog ([Windows.Forms.Button]::new()) 340 232 115 36
    Set-ButtonStyle $ok 'primary';Set-ButtonStyle $back ''
    $ok.Text=if($save){L 'Save'}else{'OK'};$back.Text=L 'Cancel'
    $ok.Add_Click({
        if($fields[0].Text.Length -lt 10 -or [string]::IsNullOrWhiteSpace($fields[0].Text) -or ($save -and $fields[0].Text -cne $fields[1].Text)){
            [void][Windows.Forms.MessageBox]::Show($dialog,(L 'PassInvalid'),$dialog.Text,'OK','Warning')
        }else{$dialog.DialogResult='OK'}
    })
    $back.DialogResult='Cancel';$dialog.CancelButton=$back;$dialog.AcceptButton=$ok
    try{if($dialog.ShowDialog($form) -eq 'OK'){return $fields[0].Text}}
    finally{foreach($box in $fields){$box.Clear()};$dialog.Dispose()}
}
function Test-SettingsIdle($Drives){
    $procs=@(Get-CimInstance Win32_Process -Filter "Name='rclone.exe'" -OperationTimeoutSec 5 -ErrorAction Stop)
    foreach($d in $Drives){
        if((Find-MountProcess $d.letter $procs).Count -or (Get-SafeDirty $d $null) -ne 0){return $false}
        foreach($r in $bus.Snapshot.Rows){if($r.Drive.letter -eq $d.letter -and ($r.Live -or $r.Goal)){return $false}}
    }
    return $bus.Requests.IsEmpty
}
function Invoke-PortableSettings($save){
    $picker=if($save){[Windows.Forms.SaveFileDialog]::new()}else{[Windows.Forms.OpenFileDialog]::new()}
    $picker.Filter=(L 'Backup')+' (*.nhbackup)|*.nhbackup';$picker.DefaultExt='nhbackup';$picker.AddExtension=$true
    $picker.RestoreDirectory=$true
    if($save){$picker.FileName='NAS-Hopper-'+(Get-Date -Format yyyyMMdd)+'.nhbackup'}
    try{
        if($picker.ShowDialog($form) -ne 'OK'){return}
        $path=$picker.FileName
        if([IO.Path]::GetExtension($path) -ine '.nhbackup'){throw 'Wrong extension'}
        $pass=Read-BackupPassword $save
        if(-not $pass){return}
        $form.UseWaitCursor=$true
        if($save){
            $raw=Get-PortableDriveBytes
            $ini=[IO.File]::ReadAllBytes($env:RCLONE_CONFIG)
            if(-not $ini.Length){$ini=[Text.Encoding]::UTF8.GetBytes([Environment]::NewLine)}
            $null=Test-SettingsPair $raw $ini
            $package=Wait-PortableOperation ([RcloneDrives.PortableSettings]::PackAsync($raw,$ini,$pass))
            [RcloneDrives.V2]::Save($path,$package)
            $form.UseWaitCursor=$false
            Show-Note (L 'Saved')
        }else{
            if([IO.FileInfo]::new($path).Length -gt 8500000){throw 'Backup too large'}
            $pair=Wait-PortableOperation ([RcloneDrives.PortableSettings]::UnpackAsync([IO.File]::ReadAllBytes($path),$pass))
            $count=Test-SettingsPair $pair[0] $pair[1]
            $new=ConvertFrom-Json -InputObject ([Text.Encoding]::UTF8.GetString($pair[0]).TrimStart([char]0xfeff))
            $labels=foreach($d in $new){
                $login=if($d.autoMount){L 'Yes'}else{L 'No'}
                $endpoint=if($d.wanUrl){([uri]$d.wanUrl).Authority}else{Get-RemoteName $d}
                $d.letter+'  '+$d.name+'  ·  '+$endpoint+'  ·  '+$login
            }
            $form.UseWaitCursor=$false
            $nl=[Environment]::NewLine
            if(-not (Confirm-Action ((L 'Replace')+$nl+$nl+"$count "+(L 'Drives')+$nl+($labels -join $nl)))){return}
            if(-not (Test-SettingsIdle @(Read-DriveConfig))){Show-Note (L 'Busy') 'Warning';return}
            $form.UseWaitCursor=$true
            try{$backup=Save-SettingsPair $pair[0] $pair[1] $pass}
            catch{
                if($_.Exception.Message -ne 'RepairRequired'){throw}
                $form.UseWaitCursor=$false
                if(-not (Confirm-Action (L 'RepairPrompt'))){return}
                if(-not (Test-SettingsIdle @(Read-DriveConfig))){Show-Note (L 'Busy') 'Warning';return}
                $form.UseWaitCursor=$true
                $backup=Save-SettingsPair $pair[0] $pair[1] $pass -AllowRepair
            }
            Send-Request 'Reset'
            $form.UseWaitCursor=$false
            $key=if($backup.EndsWith('.nhrecovery')){'Repaired'}else{'Replaced'}
            Show-Note ((L $key)+$nl+$backup)
        }
    }catch{
        if($_.Exception.Message -in 'DuplicateRemote','Busy','SettingsChanged'){Show-Note (L $_.Exception.Message) 'Warning'}
        elseif($save){Show-Note (L 'Failed') 'Warning'}
        else{Show-Note (L 'BadBackup') 'Warning'}
    }
    finally{$pass=$null;$pair=$null;$form.UseWaitCursor=$false;$picker.Dispose()}
}
function Invoke-SettingsAction($op,$r){
    $bus.Pause=$true
    try{
        $form.UseWaitCursor=$true
        $deadline=[datetime]::UtcNow.AddSeconds(5)
        while(-not $bus.Idle -and [datetime]::UtcNow -lt $deadline){Start-Sleep -Milliseconds 60}
        $form.UseWaitCursor=$false
        if(-not $bus.Idle -or -not $bus.Requests.IsEmpty){Show-Note (L 'Busy') 'Warning';return}
        $all=@(Read-DriveConfig)
        if($op -eq 'Import' -and -not (Test-SettingsIdle $all)){Show-Note (L 'Busy') 'Warning';return}
        if($op -in 'Export','Import'){Invoke-PortableSettings ($op -eq 'Export');return}
        if($op -ne 'Add' -and (-not $r -or -not (Test-SettingsIdle @($r.Drive)))){Show-Note (L 'Busy') 'Warning';return}
        if($op -eq 'Remove'){
            if(Confirm-Action ((L 'RemoveAsk')+[Environment]::NewLine+$r.Drive.letter+'  '+$r.Drive.name)){
                Write-DriveConfig @($all|Where-Object {$_.letter -ne $r.Drive.letter})
                Send-Request 'Check'
            }
            return
        }
        $old=if($op -eq 'Edit'){$r.Drive}else{$null}
        $prior=[IO.File]::ReadAllBytes($env:RCLONE_CONFIG)
        $changed=Show-AddDialog $old
        if(-not $changed){return}
        try{
            $list=@($all | Where-Object {$_.letter -ne $old.letter})+@($changed)
            $raw=[Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $list -Depth 6))
            [void](Test-SettingsPair $raw ([IO.File]::ReadAllBytes($env:RCLONE_CONFIG)))
            if($old.lanUrl -and -not $changed.lanUrl -and $changed.wanUrl -and (Get-RemoteName $old) -eq (Get-RemoteName $changed)){
                if(-not (Set-RemoteUrl -Name (Get-RemoteName $changed) -Url $changed.wanUrl)){throw 'Could not restore external route'}
            }
            Write-DriveConfig $list
        }catch{
            [RcloneDrives.V2]::Save($env:RCLONE_CONFIG,$prior)
            if($_.Exception.Message -eq 'DuplicateRemote'){Show-Note (L 'DuplicateRemote') 'Warning';return}
            throw
        }
        Send-Request 'Start' $changed.letter
    }finally{$form.UseWaitCursor=$false;$bus.Pause=$false}
}



# Manage only this installation's sign-in link. Leave the drive preferences untouched.
function Get-StartupDirectory {
    $path=[Environment]::GetFolderPath([Environment+SpecialFolder]::Startup)
    if(-not $path -or -not [IO.Directory]::Exists($path)){throw 'Startup folder unavailable'}
    return $path
}
function Test-StartupBlocked([string]$fileName){
    $key=[Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder')
    if(-not $key){return $false}
    try{
        $data=$key.GetValue($fileName)
        return ($data -is [byte[]] -and $data.Length -gt 0 -and $data[0] -in 3,7)
    }finally{$key.Dispose()}
}
function Find-LoginLink($folder){
    if(-not [IO.Directory]::Exists($folder)){return}
    $shell=New-Object -ComObject WScript.Shell
    $exe=Join-Path $script:Root 'RcloneDrivesLauncher.exe'
    try{
        foreach($path in [IO.Directory]::EnumerateFiles($folder,'*.lnk')){
            if([IO.Path]::GetExtension($path) -ine '.lnk' -or ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint)){continue}
            $link=$null
            try{
                $link=$shell.CreateShortcut($path)
                if($link.TargetPath -eq $exe -and $link.Arguments.Trim() -ceq '--auto-mount'){$path}
            }finally{if($link){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($link)}}
        }
    }finally{[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)}
}
function Get-LoginStatus {
    $folder=Get-StartupDirectory
    $links=@(Find-LoginLink $folder)
    if($links.Count -gt 1){throw 'Multiple matching startup shortcuts'}
    $blocked=($links.Count -eq 1 -and (Test-StartupBlocked ([IO.Path]::GetFileName($links[0]))))
    return @{Enabled=($links.Count -eq 1 -and -not $blocked);Blocked=$blocked;Path=$links[0];Folder=$folder}
}
function New-LoginLink($path){
    $shell=New-Object -ComObject WScript.Shell
    $link=$null
    try{
        if([IO.File]::Exists($path)){throw 'Shortcut path occupied'}
        $link=$shell.CreateShortcut($path)
        $link.TargetPath=Join-Path $script:Root 'RcloneDrivesLauncher.exe'
        $link.Arguments='--auto-mount'
        $link.WorkingDirectory=$script:Root
        $link.IconLocation=(Join-Path $script:Root 'NASHopper.ico')+',0'
        $link.Description='NAS Hopper'
        $link.Save()
        [RcloneDrives.TaskbarIdentity]::SetShortcutId($path)
    }finally{
        if($link){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($link)}
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
    }
}
function Set-LoginEnabled([bool]$enabled){
    $state=Get-LoginStatus
    if($state.Blocked){throw 'StartupBlocked'}
    if($state.Enabled -eq $enabled){return}
    $saved=Join-Path $script:Root 'DisabledStartup'
    [void][IO.Directory]::CreateDirectory($saved)
    if(([IO.File]::GetAttributes($saved) -band [IO.FileAttributes]::ReparsePoint)){throw 'Unexpected directory link'}
    if($enabled){
        $prior=@(Find-LoginLink $saved)
        if($prior.Count -gt 1){throw 'Multiple saved shortcuts'}
        $name=if($prior.Count){[IO.Path]::GetFileName($prior[0])}else{'NAS Hopper.lnk'}
        if(Test-StartupBlocked $name){throw 'StartupBlocked'}
        $from=Join-Path $saved $name
        $to=Join-Path $state.Folder $name
        if([IO.File]::Exists($to)){throw 'Startup link name already in use'}
        if(-not $prior.Count){New-LoginLink $from}
    }else{
        $from=$state.Path
        $to=Join-Path $saved ([IO.Path]::GetFileName($from))
    }
    # Moving the existing link preserves its app identity and original filename.
    # File.Move never overwrites an unrelated link.
    [IO.File]::Move($from,$to)
    try{
        $after=Get-LoginStatus
        if($after.Enabled -ne $enabled){throw 'Startup verification failed'}
    }catch{
        if([IO.File]::Exists($to) -and -not [IO.File]::Exists($from)){[IO.File]::Move($to,$from)}
        throw
    }
}

