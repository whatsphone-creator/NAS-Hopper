$bus=[hashtable]::Synchronized(@{Stop=$false;Visible=$true;Idle=$true;Pause=$false;Fault='';Snapshot=$null;Requests=[Collections.Concurrent.ConcurrentQueue[object]]::new();Messages=[Collections.Concurrent.ConcurrentQueue[object]]::new()})
$script:ui=@{Quitting=$false;Drawing=$false;Working=$false;Last=$null;TrayKey='';Update=$null;Stage='';UpdateText='Updates';PendingVersion='';Selected=''}
$script:version=[IO.File]::ReadAllText((Join-Path $script:Root 'version.txt')).Trim()
$mint=$cGreen
$violet=C '#A9CDFB'
$gold=C '#FFD586'
$iconPath=Join-Path $script:Root 'NASHopper.ico'
$iconBytes=[IO.File]::ReadAllBytes($iconPath)
$lastEntry=6+16*([BitConverter]::ToUInt16($iconBytes,4)-1)
$imageStream=[IO.MemoryStream]::new($iconBytes,[BitConverter]::ToInt32($iconBytes,$lastEntry+12),[BitConverter]::ToInt32($iconBytes,$lastEntry+8))
$fontBrand=[Drawing.Font]::new('Segoe UI Semibold',19)
$fontValue=[Drawing.Font]::new('Segoe UI Semibold',14)
$fontGrid=[Drawing.Font]::new('Segoe UI Semibold',10.5)
function New-Part($parent,$item,$x,$y,$w,$h,$anchor='Top, Left'){
    $item.SetBounds((S $x),(S $y),(S $w),(S $h))
    $item.Anchor=$anchor
    $parent.Controls.Add($item)
    return $item
}
function New-Text($parent,$caption,$x,$y,$w,$h,$font=$fontUI,$color=$cText,$anchor='Top, Left'){
    $ctrl=[Windows.Forms.Label]::new()
    $ctrl.Text=$caption;$ctrl.UseMnemonic=$false;$ctrl.ForeColor=$color;$ctrl.Font=$font
    $ctrl.AutoEllipsis=$true;$ctrl.TextAlign='MiddleLeft'
    New-Part $parent $ctrl $x $y $w $h $anchor
}
function New-Action($parent,$key,$x,$y,$w,$kind='',$anchor='Top, Left'){
    $ctrl=[Windows.Forms.Button]::new()
    Set-ButtonStyle $ctrl $kind
    $ctrl.Text=L $key;$ctrl.Tag=$key
    $ctrl.Add_Click({Invoke-ManagerAction $this.Tag})
    $ctrl.Add_Paint({
        param($sender,$argsPaint)
        if(-not $sender.Enabled){
            $argsPaint.Graphics.Clear((C '#22262B'))
            [Windows.Forms.TextRenderer]::DrawText($argsPaint.Graphics,$sender.Text,$sender.Font,$sender.ClientRectangle,(C '#969FA9'),[Windows.Forms.TextFormatFlags]'HorizontalCenter, VerticalCenter, SingleLine')
        }
    })
    $ctrl.Add_Resize({
        $rad=S 14;$w=$this.Width;$h=$this.Height
        $p=[Drawing.Drawing2D.GraphicsPath]::new()
        $p.AddArc(0,0,$rad,$rad,180,90);$p.AddArc(($w-$rad),0,$rad,$rad,270,90)
        $p.AddArc(($w-$rad),($h-$rad),$rad,$rad,0,90);$p.AddArc(0,($h-$rad),$rad,$rad,90,90);$p.CloseFigure()
        $this.Region=[Drawing.Region]::new($p);$p.Dispose()
    })
    New-Part $parent $ctrl $x $y $w 36 $anchor
}
function New-Strip($parent,$x,$y,$w,$h,$bg,$anchor){
    $ctrl=[Windows.Forms.Panel]::new()
    $ctrl.BackColor=$bg
    New-Part $parent $ctrl $x $y $w $h $anchor
}
function Format-Amount([double]$bytes){
    if($bytes -ge 1TB){return ('{0:0.##} TB' -f ($bytes/1TB))}
    if($bytes -ge 1GB){return ('{0:0.#} GB' -f ($bytes/1GB))}
    if($bytes -ge 1MB){return ('{0:0.#} MB' -f ($bytes/1MB))}
    if($bytes -ge 1KB){return ('{0:0.#} KB' -f ($bytes/1KB))}
    return ('{0:0} B' -f $bytes)
}
function Show-Note($message,$style='Information'){
    [void][Windows.Forms.MessageBox]::Show($form,$message,'NAS Hopper','OK',$style)
}
function Confirm-Action($message){return [Windows.Forms.MessageBox]::Show($form,$message,'NAS Hopper','YesNo','Question','Button2') -eq 'Yes'}
function Show-Manager{
    $form.Show()
    if($form.WindowState -eq 'Minimized'){$form.WindowState='Normal'}
    $form.Activate();$bus.Visible=$true
}
function Send-Request($op,$letter=''){
    $bus.Requests.Enqueue(@{Op=$op;Letter=$letter})
}
$form.SuspendLayout()
$logo=New-Part $form ([Windows.Forms.PictureBox]::new()) 22 17 60 60
$logo.SizeMode='Zoom';$logo.Image=[Drawing.Image]::FromStream($imageStream)
$brand=New-Text $form 'NAS Hopper' 92 13 235 37 $fontBrand
$sub=New-Text $form '' 94 49 290 23 $fontSmall $cMuted
$buttons=@{}
$buttons.Refresh=New-Action $form 'Refresh' 508 28 99 '' 'Top, Right'
$buttons.More=New-Action $form 'More' 617 28 108 '' 'Top, Right'
$languageNames=@('English','繁體中文','简体中文')
$langButton=New-Action $form 'Language' 735 28 124 '' 'Top, Right'
foreach($drop in $buttons.More,$langButton){
    $drop.Padding=[Windows.Forms.Padding]::new(0,0,(S 18),0)
    $drop.AccessibleRole='ButtonDropDown'
    $drop.Add_Paint({
        param($source,$paint)
        $isOpen=if($source.Tag -eq 'Language'){$languageMenu.Visible}else{$menu.Visible}
        [RcloneDrives.GraphiteMenu]::DrawChevron($paint.Graphics,$source,$script:Scale,$isOpen,$cMuted)
    })
    $drop.Add_KeyDown({
        param($source,$evt)
        if($evt.KeyCode -in 'Down','F4'){$evt.SuppressKeyPress=$true;Invoke-ManagerAction $source.Tag}
    })
}
$buttons.Add=New-Action $form 'Add' 869 28 125 'primary' 'Top, Right'
$table=New-Part $form ([Windows.Forms.DataGridView]::new()) 26 94 968 223 'Top, Bottom, Left, Right'
$table.BackgroundColor=$cSurface;$table.GridColor=$cRaised;$table.BorderStyle='None';$table.CellBorderStyle='SingleHorizontal'
$table.ColumnHeadersBorderStyle='None';$table.RowHeadersVisible=$false;$table.EnableHeadersVisualStyles=$false
$table.ColumnHeadersHeightSizeMode='DisableResizing';$table.ColumnHeadersHeight=S 36
$table.ReadOnly=$true;$table.AllowUserToAddRows=$false;$table.AllowUserToDeleteRows=$false
$table.AllowUserToResizeRows=$false;$table.AllowUserToResizeColumns=$false;$table.MultiSelect=$false
$table.SelectionMode='FullRowSelect';$table.AutoSizeColumnsMode='Fill';$table.RowTemplate.Height=S 52
$table.DefaultCellStyle.BackColor=$cSurface;$table.DefaultCellStyle.ForeColor=$cText
$table.DefaultCellStyle.SelectionBackColor=$cSel;$table.DefaultCellStyle.SelectionForeColor=$cText
$table.DefaultCellStyle.Font=$fontGrid;$table.DefaultCellStyle.Padding=[Windows.Forms.Padding]::new((S 12),0,0,0)
$table.ColumnHeadersDefaultCellStyle.BackColor=$cRaised;$table.ColumnHeadersDefaultCellStyle.ForeColor=$cMuted
$table.ColumnHeadersDefaultCellStyle.SelectionBackColor=$cRaised;$table.ColumnHeadersDefaultCellStyle.SelectionForeColor=$cText
$table.ColumnHeadersDefaultCellStyle.Padding=$table.DefaultCellStyle.Padding
$table.ColumnHeadersDefaultCellStyle.Font=$fontSmall
$table.ScrollBars='Vertical'
$table.GetType().GetProperty('DoubleBuffered',[Reflection.BindingFlags]'Instance,NonPublic').SetValue($table,$true,$null)
foreach($pair in @(@('Drives',27),@('Status',22),@('Route',14),@('Latency',11),@('Free',14),@('AtLogin',12))){
    $index=$table.Columns.Add($pair[0],$pair[0])
    $table.Columns[$index].SortMode='NotSortable'
    $table.Columns[$index].FillWeight=$pair[1]
}
$table.Columns[0].DefaultCellStyle.Font=$fontBold
[RcloneDrives.SpaceMeter]::Attach($table,$script:Scale)
$empty=New-Text $table (L 'Loading') 12 60 940 75 $fontGrid $cMuted 'Top, Left, Right'
$empty.TextAlign='MiddleCenter';$empty.BackColor=$cSurface
$actionBar=New-Strip $form 26 327 968 36 $cBg 'Bottom, Left, Right'
$buttons.Open=New-Action $actionBar 'Open' 0 0 92 ''
$buttons.Start=New-Action $actionBar 'Start' 101 0 125
$buttons.Stop=New-Action $actionBar 'Stop' 235 0 117
$buttons.Restart=New-Action $actionBar 'Restart' 361 0 119
$buttons.Logs=New-Action $actionBar 'Logs' 645 0 107 '' 'Top, Right'
$buttons.Edit=New-Action $actionBar 'Edit' 761 0 88 '' 'Top, Right'
$buttons.Remove=New-Action $actionBar 'Remove' 858 0 110 'danger' 'Top, Right'
$metrics=New-Strip $form 26 384 968 140 $cSurface 'Bottom, Left, Right'
$heading=New-Text $metrics '' 20 10 445 30 $fontBold $cText 'Top, Left, Right'
$activity=New-Text $metrics '' 470 10 475 30 $fontUI $mint 'Top, Right'
$activity.TextAlign='MiddleRight'
$track=New-Strip $metrics 21 47 925 4 $cBorder 'Top, Left, Right'
$bar=New-Strip $track 0 0 0 4 (C '#5CBA9A') 'Top, Left'
$captions=@{};$values=@{};$histories=@{}
foreach($key in 'Upload','Download','Queued','Cache'){
    $x=@(20,204,690,810)[$captions.Count]
    $width=@(180,180,115,145)[$captions.Count]
    $anchor=if($captions.Count -lt 2){'Top, Left'}else{'Top, Right'}
    $captions[$key]=New-Text $metrics '' $x 61 $width 23 $fontSmall $cMuted $anchor
    $values[$key]=New-Text $metrics '—' $x 84 $width 38 $fontValue $cText $anchor
}
$chartLabel=New-Text $metrics '' 390 61 120 23 $fontSmall $cMuted
$peak=New-Text $metrics '' 560 61 100 23 $fontSmall $cMuted 'Top, Right'
$peak.TextAlign='MiddleRight'
$chart=New-Part $metrics ([RcloneDrives.ActivityChart]::new()) 392 87 266 36 'Top, Left, Right'
$values.Upload.ForeColor=$violet;$values.Download.ForeColor=$mint
$footer=New-Text $form '' 26 535 605 30 $fontSmall $cMuted 'Bottom, Left, Right'
$updateLink=New-Part $form ([Windows.Forms.Button]::new()) 646 535 348 30 'Bottom, Right'
$updateLink.FlatStyle='Flat';$updateLink.FlatAppearance.BorderSize=0
$updateLink.ForeColor=$violet;$updateLink.Font=$fontSmall
$updateLink.FlatAppearance.MouseOverBackColor=$cSurface
$updateLink.FlatAppearance.MouseDownBackColor=$cRaised
$updateLink.TextAlign='MiddleRight';$updateLink.Cursor='Hand'
$updateLink.Add_Click({Invoke-ManagerAction 'Updates'})
$metrics.Add_Resize({
    $chartLabel.Width=[math]::Min((S 120),[math]::Max(1,$peak.Left-$chartLabel.Left))
    if($table.CurrentRow){Update-Details}
})
$form.ResumeLayout($true)
function Record-Speeds($snap){
    $live=@{}
    foreach($r in $snap.Rows){
        if(-not $r.Live -or -not $r.Stats -or -not $r.On){continue}
        $id=$r.Drive.letter+[string]$r.MountId
        if(-not $histories.ContainsKey($id)){$histories[$id]=[RcloneDrives.SpeedHistory]::new()}
        $histories[$id].Record($snap.Stamp,$r.Stats.Up,$r.Stats.Down)
        $live[$id]=$true
    }
    foreach($id in @($histories.Keys)){if(-not $live[$id]){$histories.Remove($id)}}
}
function Get-Selection{
    if($table.CurrentRow){return $table.CurrentRow.Tag}
}
function Update-Details{
    if($ui.Drawing){return}
    $r=Get-Selection
    $buttons.Open.Enabled=[bool]$r.On
    $buttons.Start.Enabled=[bool]($r -and (-not $r.Live -or $r.Action) -and $r.Code -ne 'Occupied')
    $buttons.Start.Text=if($r.Action -eq 'Stop'){L 'CancelOp'}elseif($r.Action){L 'Cancel'}else{L 'Start'}
    $buttons.Stop.Enabled=[bool]($r -and ($r.Live -or $r.Goal) -and $r.Action -ne 'Stop')
    $buttons.Restart.Enabled=[bool]($r.Live -and -not $r.Action)
    $buttons.Logs.Enabled=[bool]$r
    $buttons.Edit.Enabled=$buttons.Remove.Enabled=[bool]($r -and -not $r.Live -and -not $r.Goal)
    $heading.Text=L 'Activity'
    if($r){$heading.Text+='   /   '+$r.Drive.letter+'  '+$r.Drive.name}
    $st=$r.Stats
    $chart.History=if($r){$histories[$r.Drive.letter+[string]$r.MountId]}
    $chart.Invalidate()
    $peak.Text=if($chart.History.Peak -gt 0){(Format-Amount $chart.History.Peak)+'/s'}else{''}
    $chart.AccessibleDescription=$peak.Text
    $activity.ForeColor=$cMuted;$activity.Text='—'
    foreach($key in $values.Keys){$values[$key].Text='—'}
    $bar.Width=0
    $hint=switch($r.Code){
        'Unreachable' {'HintNetwork'}
        'NoStats' {'HintStats'}
        'Occupied' {'HintLetter'}
        'CacheError' {'HintCache'}
        'Stalled' {'HintStall'}
        'Retry' {'HintRetry'}
        'RcloneOld' {'HintRclone'}
        'DuplicateRemote' {'DuplicateRemote'}
    }
    if($hint){$activity.Text=L $hint;$activity.ForeColor=$gold}
    if(-not $st){if($r -and -not $hint){$activity.Text=L $r.Code};return}
    $values.Upload.Text='↑  '+(Format-Amount $st.Up)+'/s'
    $values.Download.Text='↓  '+(Format-Amount $st.Down)+'/s'
    $values.Queued.Text=if($r.Unknown){'?'}else{[string]$r.Pending}
    $values.Cache.Text=Format-Amount $st.Cache
    if($st.Full -or $st.Errors){$activity.Text=L 'HintCache';$activity.ForeColor=$cDanger}
    elseif($hint){return}
    elseif($r.Unknown){$activity.Text=L 'HintUnknown';$activity.ForeColor=$gold}
    elseif($st.Busy -or $r.Pending){
        $activity.Text=L 'Active';$activity.ForeColor=$mint
        if($st.Other){$activity.Text+='  '+(Format-Amount $st.Other)+'/s'}
        if($st.Pct -ge 0){$activity.Text+='    '+$st.Pct+'%';$bar.Width=[int]($track.Width*$st.Pct/100)}
        if($st.ETA -ge 0){$activity.Text+='    '+(L 'ETA')+' '+[timespan]::FromSeconds($st.ETA).ToString('g')}
    }else{$activity.Text=L 'Idle'}
}
function Add-CommandItem($popup,$key,$label='',$letter=''){
    $caption=if($label){$label}else{L $key}
    $detail=if($key -eq 'Exit'){L 'KeepMounted'}else{''}
    $item=$popup.AddAction($key,$caption,$detail)
    $item.Tag=@{Op=$key;Letter=$letter}
    $item.Add_Click({Invoke-ManagerAction $this.Tag.Op $this.Tag.Letter})
    return $item
}
function Update-LoginCheck{
    $entry=$menu.Items['Startup']
    if(-not $entry){return}
    if($Preview){$entry.Checked=$true;return}
    try{
        $entry.Checked=(Get-LoginStatus).Enabled
        $entry.Enabled=$true
        $entry.AccessibleDescription=''
    }catch{
        $entry.Checked=$false;$entry.Enabled=$false
        $entry.AccessibleDescription=L 'StartupUnknown'
    }
}
function Show-PopupMenu($popup,$anchor){
    $x=[math]::Min(0,$form.ClientSize.Width-(S 26)-$anchor.Left-$popup.PreferredSize.Width)
    $popup.Show($anchor,$x,($anchor.Height+(S 6)))
}
function Update-Menus{
    if($menu.Visible -or $trayMenu.Visible -or $languageMenu.Visible){return}
    foreach($popup in $menu,$trayMenu,$languageMenu){$popup.SuspendLayout();$popup.ResetItems()}
    try{
        [void](Add-CommandItem $trayMenu 'Show')
        foreach($r in $ui.Last.Rows){
            if($r.On){[void](Add-CommandItem $trayMenu 'Open' ($r.Drive.letter+'  '+$r.Drive.name) $r.Drive.letter)}
        }
        $trayMenu.Divide()
        foreach($popup in $menu,$trayMenu){
            foreach($op in 'StartAll','StopAll'){[void](Add-CommandItem $popup $op)}
        }
        $menu.Divide()
        foreach($op in 'Export','Import'){[void](Add-CommandItem $menu $op)}
        $menu.Divide()
        [void](Add-CommandItem $menu 'Startup')
        $daily=Add-CommandItem $menu 'Daily';$daily.Checked=$script:Prefs.Check
        [void](Add-CommandItem $menu 'Updates')
        foreach($popup in $menu,$trayMenu){$popup.Divide();[void](Add-CommandItem $popup 'Exit')}
        for($i=0;$i -lt $languageNames.Count;$i++){
            $choice=$languageMenu.AddAction('Lang'+$i,$languageNames[$i],'')
            $choice.Tag=$i;$choice.Checked=($script:Language -eq $i)
            $choice.Add_Click({Set-UiLanguage ([int]$this.Tag)})
        }
    }finally{foreach($popup in $menu,$trayMenu,$languageMenu){$popup.ResumeLayout($true)}}
}
function Set-UiLanguage([int]$index){
    if($index -lt 0 -or $index -ge $languageNames.Count){return}
    $script:Language=$index
    if($Preview){Update-Labels;return}
    try{Save-Preferences}catch{Show-Note (L 'Failed') 'Warning'}
    # Refresh items after the command has returned to the message loop.
    [void]$form.BeginInvoke([Action]{Update-Labels})
}
function Update-Overview{
    $snap=$ui.Last
    if(-not $snap){return}
    $ui.Drawing=$true
    try{
        $rows=@($snap.Rows)
        $empty.Visible=($rows.Count -eq 0);$empty.Text=L 'Empty'
        if($table.Rows.Count -ne $rows.Count){
            $table.Rows.Clear()
            if($rows.Count){[void]$table.Rows.Add([int]$rows.Count)}
        }
        $i=0;$count=0;$key=''
        foreach($r in $rows){
            $row=$table.Rows[$i];$i++
            $row.Tag=$r
            $d=$r.Drive
            if($r.On){$count++;$key+=$d.letter+$d.name}
            $color=switch($r.Code){
                'Online' {$mint}
                'Off' {$cMuted}
                {$_ -in 'Error','Occupied','Unreachable','CacheError','Stalled','RcloneOld'} {$cDanger}
                default {$gold}
            }
            $state='●  '+(L $r.Code)
            if($r.Code -eq 'Retry'){$state+=' '+$r.Next+'s'}
            $route=if(-not $r.Live){'—'}elseif($r.Mode -eq 'lan'){L 'Local'}elseif($r.Mode -eq 'wan'){L 'Remote'}else{L 'Direct'}
            $ping=if($r.Live -and $r.Latency -ge 0){"$($r.Latency) ms"}else{'—'}
            $cell=$row.Cells[4]
            $oldRatio=$cell.Tag
            $cell.Tag=$null;$cell.ToolTipText='';$free='—'
            if($r.On -and $r.Space -match '^(\d+)\|(\d+)$'){
                $bytes=[long]$Matches[1];$total=[long]$Matches[2]
                $free=Format-Amount $bytes
                if($total -gt 0 -and $bytes -le $total){
                    $cell.Tag=[double]$bytes/$total
                    $percent=if($bytes -gt 0 -and $cell.Tag -lt 0.001){'<0.1%'}else{'{0:0.#}%' -f ($cell.Tag*100)}
                    $cell.ToolTipText=(L 'Free')+'  '+$free+' / '+(Format-Amount $total)+'  ('+$percent+')'
                }
            }
            if($oldRatio -ne $cell.Tag){$table.InvalidateCell($cell)}
            $auto=if($d.autoMount){L 'Yes'}else{L 'No'}
            $fields=@(($d.letter+'    '+$d.name),$state,$route,$ping,$free,$auto)
            for($j=0;$j -lt 6;$j++){if($row.Cells[$j].Value -cne $fields[$j]){$row.Cells[$j].Value=$fields[$j]}}
            $row.Cells[1].Style.ForeColor=$color;$row.Cells[1].Style.SelectionForeColor=$color
        }
        if($rows.Count -and -not $table.CurrentCell){$table.CurrentCell=$table.Rows[0].Cells[0]}
        $footer.ForeColor=$cMuted
        $footer.Text="$count / $($rows.Count) "+(L 'Online')+'      •      '+(L 'CacheFree')+'   '+(Format-Amount $snap.Free)
        if($snap.Budget.Low){$footer.Text=L 'Limited';$footer.ForeColor=$gold}
        if($key -ne $ui.TrayKey -and -not $trayMenu.Visible -and -not $menu.Visible){Update-Menus;$ui.TrayKey=$key}
        if($tray){$tray.Text='NAS Hopper    '+$count+' / '+$rows.Count+' '+(L 'Online')}
    }finally{$ui.Drawing=$false}
    Update-Details
}
function Update-Labels{
    $langButton.Text=$languageNames[$script:Language]
    $langButton.AccessibleName=(L 'LangName')+'  '+$langButton.Text
    if(-not $ui.Last){$empty.Text=L 'Loading'}
    $sub.Text=L 'Subtitle'
    $chartLabel.Text=L 'LastMinute'
    $chart.AccessibleName=L 'SpeedHistory'
    foreach($b in $buttons.Values){$b.Text=L $b.Tag}
    foreach($col in $table.Columns){$col.HeaderText=L $col.Name}
    $table.AccessibleName=L 'Drives'
    foreach($k in $captions.Keys){$captions[$k].Text=L $k}
    $updateLink.Text='v'+$script:version+'     •     '+(L $ui.UpdateText)+'  '+$ui.PendingVersion
    Update-Menus;Update-Overview;Update-Details
}
function Invoke-ManagerAction($op,$letter=''){
    if($ui.Working -or $Preview){return}
    $ui.Working=$true
    try{
        $r=Get-Selection
        if(-not $letter){$letter=$r.Drive.letter}
        switch($op){
            'Show'{Show-Manager}
            'Open'{if($letter -cmatch '^[D-Z]:$' -and [IO.Directory]::GetLogicalDrives() -contains ($letter+'\')){Start-Process -FilePath (Join-Path $env:WINDIR 'explorer.exe') -ArgumentList ($letter+'\')}}
            'More'{Show-PopupMenu $menu $buttons.More}
            'Language'{Show-PopupMenu $languageMenu $langButton}
            'Startup'{
                try{Set-LoginEnabled (-not $menu.Items['Startup'].Checked)}
                catch{
                    $message=if($_.Exception.Message -eq 'StartupBlocked'){L 'StartupBlocked'}else{L 'StartupFailed'}
                    Show-Note $message 'Warning'
                }finally{Update-LoginCheck}
            }
            'Refresh'{Send-Request 'Check'}
            'Exit'{$ui.Quitting=$true;$form.Close()}
            'Logs'{
                $logPath=Get-DriveLogPath $r.Drive
                if([IO.File]::Exists($logPath)){Start-Process -FilePath (Join-Path $env:WINDIR 'System32\notepad.exe') -ArgumentList ('"'+$logPath+'"')}
                else{Show-Note (L 'NoLog')}
            }
            'StartAll'{foreach($one in $ui.Last.Rows){Send-Request 'Start' $one.Drive.letter}}
            'StopAll'{foreach($one in $ui.Last.Rows){Send-Request 'Stop' $one.Drive.letter}}
            {$_ -in 'Start','Stop','Restart'}{if($letter){Send-Request $op $letter}}
            {$_ -in 'Add','Edit','Remove','Export','Import'}{Invoke-SettingsAction $op $r}
            'Daily'{
                $script:Prefs.Check=-not $script:Prefs.Check
                try{Save-Preferences}catch{$script:Prefs.Check=-not $script:Prefs.Check;throw}
                $menu.Items['Daily'].Checked=$script:Prefs.Check
            }
            'Updates'{Start-AppUpdate $true}
        }
    }catch{Show-Note (L 'Failed') 'Warning'}finally{$ui.Working=$false}
}
function New-GraphiteMenu([bool]$languages){
    $popup=[RcloneDrives.GraphiteMenu]::new($script:Scale,$fontUI,$languages,(C '#23272D'),$cText,$cMuted,(C '#334454'),(C '#48515D'),$mint)
    return $popup
}
$trayMenu=New-GraphiteMenu $false
$menu=New-GraphiteMenu $false
$languageMenu=New-GraphiteMenu $true
$menu.Add_Opening({Update-LoginCheck})
foreach($popup in $menu,$languageMenu){
    $popup.Add_Opened({
        $trigger=if($this -eq $languageMenu){$langButton}else{$buttons.More}
        $trigger.BackColor=$cSel;$trigger.Invalidate()
    })
    $popup.Add_Closed({
        $trigger=if($this -eq $languageMenu){$langButton}else{$buttons.More}
        $trigger.BackColor=$cRaised;$trigger.Invalidate()
    })
}
$form.Add_Disposed({foreach($popup in $menu,$languageMenu,$trayMenu){if($popup){$popup.Dispose()}}})
$table.Add_CurrentCellChanged({Update-Details})
$table.Add_CellDoubleClick({param($sender,$evt) if($evt.RowIndex -ge 0 -and (Get-Selection).On){Invoke-ManagerAction 'Open'}})
$table.Add_KeyDown({param($sender,$evt) if($evt.KeyCode -eq 'Enter'){$evt.SuppressKeyPress=$true;if((Get-Selection).On){Invoke-ManagerAction 'Open'}}})
. (Join-Path $script:Root 'Settings.ps1')
. (Join-Path $script:Root 'Updates.ps1')
Update-Labels
if($Preview){
    $mock=foreach($a in @(@('V:','Studio archive','lan',9,485),@('X:','Team files','wan',32,736),@('Z:','Media library','lan',6,1920))){
        [pscustomobject]@{Drive=@{letter=$a[0];name=$a[1];autoMount=$true};On=$true;Live=$true;Code='Online';Mode=$a[2];Latency=$a[3];Space=([string]($a[4]*1GB)+'|'+[string](2TB));Pending=2;Stats=@{Up=12.7MB;Down=4.3MB;Pct=68;Busy=$true;ETA=24;Cache=241MB}}
    }
    $ui.Last=@{Rows=@($mock);Free=181.5GB;Budget=@{Low=$false};Stamp=(Get-Date)}
    $previewHistory=[RcloneDrives.SpeedHistory]::new()
    $histories['V:']=$previewHistory
    $random=[Random]::new(40)
    foreach($i in 0..29){
        $previewHistory.Record($ui.Last.Stamp.AddSeconds($i*2-60),(7+4*[math]::Sin($i*0.55)+$random.NextDouble()*5)*1MB,(2+1.8*[math]::Sin($i*0.83)+$random.NextDouble()*2)*1MB)
    }
    Record-Speeds $ui.Last
    function Initialize-Preview($control){$null=$control.Handle;foreach($item in $control.Controls){Initialize-Preview $item}}
    Initialize-Preview $form
    $form.ShowInTaskbar=$false;$form.StartPosition='Manual';$form.Location=[Drawing.Point]::new(-20000,-20000)
    $form.Show()
    [Windows.Forms.Application]::DoEvents()
    foreach($i in 0,1,2){
        Set-UiLanguage $i
        $form.PerformLayout();$table.PerformLayout();$form.Refresh();[Windows.Forms.Application]::DoEvents()
        if($UiCheck){
            if($table.Rows.Count -ne 3 -or $chart.History.Count -lt 2 -or -not $buttons.Add.Enabled -or
               $table.Rows[0].Cells[4].Tag -le 0 -or $menu.Items['Startup'].Text -ne (L 'Startup')){
                throw 'Manager startup check failed'
            }
            continue
        }
        $pic=[Drawing.Bitmap]::new($form.Width,$form.Height)
        $form.DrawToBitmap($pic,[Drawing.Rectangle]::new(0,0,$pic.Width,$pic.Height))
        $small=[Drawing.Bitmap]::new($pic,[Drawing.Size]::new([int]($pic.Width/$script:Scale),[int]($pic.Height/$script:Scale)))
        $small.Save((Join-Path $script:Root "Small-$i.png"),[Drawing.Imaging.ImageFormat]::Png)
        $small.Dispose()
        $pic.Save((Join-Path $script:Root "Preview-$i.png"),[Drawing.Imaging.ImageFormat]::Png)
        $pic.Dispose()
    }
    $form.Dispose()
    return
}
$tray=[Windows.Forms.NotifyIcon]::new()
$tray.Icon=$appIcon;$tray.Text='NAS Hopper';$tray.ContextMenuStrip=$trayMenu
$tray.Add_MouseClick({param($sender,$evt) if($evt.Button -eq 'Left'){Show-Manager}})
$tray.Visible=$true
$form.Add_FormClosing({param($sender,$evt)
    if($evt.CloseReason -eq 'UserClosing' -and -not $ui.Quitting){$evt.Cancel=$true;$form.Hide();$bus.Visible=$false
        if(-not $script:Prefs.TrayHint){
            $tray.ShowBalloonTip(6000,('NAS Hopper   '+(L 'CloseHint')),(L 'TrayHint'),'Info')
            $script:Prefs.TrayHint=$true
            try{Save-Preferences}catch{}
        }
    }
})
$form.Add_Shown({if($AutoMount){$form.Hide();$bus.Visible=$false}})
$engine=[PowerShell]::Create()
$null=$engine.AddCommand((Join-Path $script:Root 'DrivesV2.Worker.ps1')).AddArgument($bus).AddArgument($script:Root).AddArgument([bool]$AutoMount)
$async=$engine.BeginInvoke()
$timer=[Windows.Forms.Timer]::new();$timer.Interval=225
$timer.Add_Tick({
    if($showSignal.WaitOne(0)){Show-Manager}
    if($ui.Working){return}
    try{
        $snap=$bus.Snapshot
        if($snap -and $ui.Last -ne $snap){Record-Speeds $snap;$ui.Last=$snap;Update-Overview}
        if($bus.Fault -or $async.IsCompleted -or ($snap -and ((Get-Date)-$snap.Stamp).TotalSeconds -gt 60)){
            $footer.ForeColor=$cDanger;$footer.Text=L 'WorkerError'
            if(-not $ui.Fault){
                $tray.Text='NAS Hopper    !';$tray.ShowBalloonTip(5000,'NAS Hopper',(L 'WorkerError'),'Warning')
                $ui.Fault=$true
            }
        }else{$ui.Fault=$false}
        $msg=$null
        if($bus.Messages.TryDequeue([ref]$msg)){$tray.ShowBalloonTip(4000,('NAS Hopper   '+$msg.Drive),(L $msg.Text),'Warning')}
        Receive-AppUpdate
        if(-not $ui.Update -and $script:Prefs.Check -and (Get-Date) -gt $ui.NextCheck){Start-AppUpdate $false}
    }catch{
        $footer.Text=L 'Failed'
        if(-not $ui.Reported){$ui.Reported=$true;Add-Content -LiteralPath (Join-Path $script:Root 'ui-error.log') -Value ($_.Exception.GetType().Name+' '+$_.InvocationInfo.ScriptLineNumber) -ErrorAction SilentlyContinue}
    }
})
$timer.Start()
$ui.NextCheck=(Get-Date).Date.AddDays(1)
if([IO.File]::Exists((Join-Path $script:Root 'update-failed.log'))){
    $message=if([IO.File]::ReadAllText((Join-Path $script:Root 'update-failed.log')) -eq 'Restored'){'UpdateRestored'}else{'UpdateFailed'}
    $tray.ShowBalloonTip(6000,'NAS Hopper',(L $message),'Warning')
    [IO.File]::Delete((Join-Path $script:Root 'update-failed.log'))
}
if($script:Prefs.Check -and $script:Prefs.LastCheck -ne (Get-Date -Format 'yyyy-MM-dd')){Start-AppUpdate $false}

