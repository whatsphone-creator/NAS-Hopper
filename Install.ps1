param([string]$RclonePath,[switch]$NoStartup,[switch]$Guided,[switch]$CheckOnly,[switch]$Prebuilt,[string]$PreviewPath)
$ErrorActionPreference='Stop'
if($PSVersionTable.PSVersion.Major -ne 5 -or -not [Environment]::Is64BitProcess){throw 'Use Windows PowerShell 5.1 x64'}
if($env:PROCESSOR_ARCHITECTURE -ne 'AMD64' -or $env:PROCESSOR_ARCHITEW6432 -eq 'ARM64'){
    throw 'NAS Hopper requires Windows x64 on an Intel or AMD processor.'
}
function Find-RcloneBinary {
    if($RclonePath){return (Resolve-Path -LiteralPath $RclonePath).ProviderPath}
    $found=@("$env:LOCALAPPDATA\Microsoft\WinGet\Links\rclone.exe","$env:ProgramFiles\WinGet\Links\rclone.exe",
             "$env:ProgramFiles\rclone\rclone.exe",(Join-Path $PSScriptRoot 'rclone.exe'))
    # WinGet adds no link when it lacks the right to create symbolic links. Look in its package folders too.
    $found+=@(Get-ChildItem -Path "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\Rclone.Rclone_*\*\rclone.exe",
                                  "$env:ProgramFiles\WinGet\Packages\Rclone.Rclone_*\*\rclone.exe" -ErrorAction SilentlyContinue |
              Sort-Object LastWriteTime -Descending | ForEach-Object {$_.FullName})
    foreach($file in $found){if(Test-RcloneBinary $file){return $file}}
}
function Test-WinFsp{return [bool](Get-Service -Name WinFsp.Launcher -ErrorAction SilentlyContinue)}
function Test-RcloneBinary($path){
    if(-not $path -or -not [IO.File]::Exists($path) -or [IO.Path]::GetFileName($path) -ine 'rclone.exe'){return $false}
    try{
        $metadata=[Diagnostics.FileVersionInfo]::GetVersionInfo($path)
        if($metadata.ProductName -ine 'rclone' -or $metadata.OriginalFilename -ine 'rclone.exe'){return $false}
        # Drives use options added in rclone 1.71.
        if([version]::new($metadata.FileMajorPart,$metadata.FileMinorPart) -lt [version]'1.71'){return $false}
        $reader=[IO.BinaryReader]::new([IO.File]::OpenRead($path))
        try{
            if($reader.ReadUInt16() -ne 0x5a4d){return $false}
            $reader.BaseStream.Position=60
            $reader.BaseStream.Position=$reader.ReadUInt32()
            return ($reader.ReadUInt32() -eq 0x4550 -and $reader.ReadUInt16() -eq 0x8664)
        }finally{$reader.Dispose()}
    }catch{return $false}
}
function Wait-Step($file,[string[]]$arguments,$style='Hidden'){
    $p=Start-Process -FilePath $file -ArgumentList $arguments -PassThru -WindowStyle $style
    $null=$p.Handle # Keep the exit code available.
    while(-not $p.WaitForExit(50)){[Windows.Forms.Application]::DoEvents()}
    return $p.ExitCode
}
function Install-Dependency([ValidateSet('WinFsp.WinFsp','Rclone.Rclone')]$id){
    if(-not [IO.File]::Exists($winget)){throw (L 'SetupNoWinget')}
    # The setup window lists the packages and their licenses before Install is selected.
    # Do not add --silent. A fully silent MSI cannot show the administrator prompt.
    $options=@('install','--id',$id,'--exact','--source','winget','--accept-package-agreements','--accept-source-agreements')
    if($id -eq 'Rclone.Rclone'){$options+=@('--architecture','x64')}
    $code=Wait-Step $winget ($options+'--disable-interactivity')
    # Older WinGet versions reject the last option. Show their window in case they ask something.
    if($code -eq 0x8A150002){$null=Wait-Step $winget $options 'Normal'}
    # The caller checks the result. WinGet also returns errors for a pending restart or an existing package.
}
$dest=Join-Path $env:LOCALAPPDATA 'NAS Hopper'
$winget=Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
$binary=Find-RcloneBinary
$fsp=Test-WinFsp
$existing=(Test-Path -LiteralPath $dest) -or [IO.File]::Exists((Join-Path $env:LOCALAPPDATA 'RcloneDrives-Transferred\RcloneDrivesLauncher.exe'))
$evt=$null
try{
    if([Threading.EventWaitHandle]::TryOpenExisting('Local\RcloneDrivesShow',[ref]$evt)){$evt.Dispose();$existing=$true}
}catch [UnauthorizedAccessException]{$existing=$true}
if($CheckOnly){
    [pscustomobject]@{ExistingInstallation=$existing;WinFsp=$fsp;RcloneX64=(Test-RcloneBinary $binary);WinGet=[IO.File]::Exists($winget);Startup=(-not $NoStartup)}
    return
}
if($existing -and -not $PreviewPath){throw 'An installation already exists. Use Check for updates inside NAS Hopper.'}
function Install-Application([string]$rclone,[bool]$startup,[bool]$updates){
    . "$PSScriptRoot\Update-Package.ps1" -Mode Library
    $stage=Join-Path $env:LOCALAPPDATA ('NAS-Hopper-Install-'+[guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($stage)
    foreach($n in @($packageFiles)+@('LICENSE','PRIVACY.md')){[IO.File]::Copy((Join-Path $PSScriptRoot $n),(Join-Path $stage $n))}
    [IO.File]::Copy($rclone,(Join-Path $stage 'rclone.exe'))
    if(-not (Test-RcloneBinary (Join-Path $stage 'rclone.exe'))){throw 'Copied rclone failed validation.'}
    [IO.File]::WriteAllText((Join-Path $stage 'drives.json'),'[]')
    [IO.File]::WriteAllText((Join-Path $stage 'rclone.conf'),[Environment]::NewLine)
    $initial=@{Check=$updates;TrayHint=$false;LastCheck=''}
    if($Guided){$initial.Language=$script:Language}
    [IO.File]::WriteAllText((Join-Path $stage 'preferences.json'),($initial|ConvertTo-Json))
    [IO.Directory]::Move($stage,$dest)
    Add-Type -Path (Join-Path $dest 'RcloneTaskbar.dll')
    $folders=@('Programs','DesktopDirectory')
    if($startup){$folders+='Startup'}
    foreach($dir in $folders){
        try{
            $shell=New-Object -ComObject WScript.Shell
            $link=Join-Path ([Environment]::GetFolderPath($dir)) 'NAS Hopper.lnk'
            if([IO.File]::Exists($link)){throw 'Shortcut already exists'}
            $sc=$shell.CreateShortcut($link)
            $sc.TargetPath=Join-Path $dest 'RcloneDrivesLauncher.exe'
            $sc.IconLocation=(Join-Path $dest 'NASHopper.ico')+',0'
            $sc.Description='NAS Hopper'
            $sc.WorkingDirectory=$dest
            if($dir -eq 'Startup'){$sc.Arguments='--auto-mount'}
            $sc.Save()
            [RcloneDrives.TaskbarIdentity]::SetShortcutId($link)
        }catch{
            $script:Skipped+=$dir
            Write-Warning ("Could not create shortcut in "+$dir)
        }
    }
}
$script:Skipped=@()
$launcher=Join-Path $dest 'RcloneDrivesLauncher.exe'
if(-not $Guided -and -not $PreviewPath){
    if(-not $fsp){throw 'Install WinFsp or restart Windows if requested, then run Setup again.'}
    if(-not (Test-RcloneBinary $binary)){throw 'Select an official rclone.exe for Windows x64 using -RclonePath or run Setup.cmd.'}
    if($Prebuilt){
        'Checking NAS Hopper and the three-language interface...'
        & "$PSHOME\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File (Join-Path $PSScriptRoot 'RcloneDrives.ps1') -SelfTest
        if($LASTEXITCODE){throw 'Application checks failed. Download a fresh installer.'}
    }else{
        'Building NAS Hopper and checking the interface...'
        & "$PSScriptRoot\Build.ps1"
    }
    Install-Application $binary (-not $NoStartup) $false
    "Installed. Open NAS Hopper with $launcher"
    return
}

# Guided setup. One window collects every choice before anything changes on this PC.
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type -Namespace NasHopperSetup -Name Native -MemberDefinition @"
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);
"@
[void][NasHopperSetup.Native]::SetProcessDPIAware()
[Windows.Forms.Application]::EnableVisualStyles()
$g=[Drawing.Graphics]::FromHwnd([IntPtr]::Zero);$script:Scale=$g.DpiX/96.0;$g.Dispose()
function S([int]$n){return [int][math]::Round($n*$script:Scale)}
$script:Root=$PSScriptRoot
. (Join-Path $PSScriptRoot 'Locales.ps1')
$script:Language=switch -Regex ([Globalization.CultureInfo]::CurrentUICulture.Name){
    '^zh-(TW|HK|MO|Hant)' {1;break}
    '^zh' {2;break}
    default {0}
}
$version=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'version.txt')).Trim()
$palette=if([Windows.Forms.SystemInformation]::HighContrast){
    @{Back=[Drawing.SystemColors]::Window;Text=[Drawing.SystemColors]::WindowText;Muted=[Drawing.SystemColors]::WindowText
      Link=[Drawing.SystemColors]::HotTrack;Error=[Drawing.SystemColors]::WindowText}
}else{
    $hex={param($value) [Drawing.ColorTranslator]::FromHtml($value)}
    @{Back=(& $hex '#15171A');Text=(& $hex '#F1F4F6');Muted=(& $hex '#ABB3BD');Link=(& $hex '#A9CDFB');Error=(& $hex '#FF9EAF')
      Button=(& $hex '#2A2E34');Primary=(& $hex '#3166B6')}
}
$fonts=@{Title=[Drawing.Font]::new('Segoe UI Semibold',16);Text=[Drawing.Font]::new('Segoe UI',10);Bold=[Drawing.Font]::new('Segoe UI Semibold',10);Small=[Drawing.Font]::new('Segoe UI',9)}
function Add-Line($control,$font,$color,[int]$top,[int]$left=0){
    $control.Font=$fonts[$font];$control.ForeColor=$palette[$color]
    $control.AutoSize=$true
    $control.MaximumSize=[Drawing.Size]::new((S (472-$left)),0)
    $control.Margin=[Windows.Forms.Padding]::new((S $left),(S $top),0,0)
    $win.Body.Controls.Add($control)
    return $control
}
function New-Label([string]$text){
    $label=[Windows.Forms.Label]::new();$label.Text=$text;$label.UseMnemonic=$false
    return $label
}
function New-Links([string]$text,$targets){
    $label=[Windows.Forms.LinkLabel]::new();$label.UseMnemonic=$false
    $label.LinkColor=$label.ActiveLinkColor=$label.VisitedLinkColor=$palette.Link
    $label.Links.Clear()
    foreach($target in $targets){
        if($text){$text+='  '}
        $at=$text.Length;$text+=$target[0]
        $label.Text=$text
        [void]$label.Links.Add($at,$target[0].Length,$target[1])
    }
    $label.Add_LinkClicked({param($sender,$evt) try{Start-Process $evt.Link.LinkData}catch{}})
    return $label
}
function New-Choice([string]$text,[bool]$on){
    $box=[Windows.Forms.CheckBox]::new();$box.Text=$text;$box.UseMnemonic=$false;$box.Checked=$on
    return $box
}
function New-SetupButton([string]$text,[string]$color){
    $button=[Windows.Forms.Button]::new();$button.Text=$text;$button.Font=$fonts.Bold
    $button.Size=[Drawing.Size]::new((S 116),(S 36));$button.Margin=[Windows.Forms.Padding]::new((S 10),0,0,0)
    if($palette[$color]){
        $button.FlatStyle='Flat';$button.FlatAppearance.BorderSize=0
        $button.BackColor=$palette[$color];$button.ForeColor=[Drawing.Color]::White
    }
    return $button
}
function Update-Components{
    $win.Fsp.Text='WinFsp: '+$(if($win.HasFsp){L 'SetupReady'}else{L 'SetupGet'})
    $win.Rclone.Text='rclone: '+$(if($win.Binary){$win.Binary}else{L 'SetupGet'})
    $terms=@()
    if(-not $win.HasFsp){$terms+=,@(('WinFsp '+(L 'SetupLicense')),'https://github.com/winfsp/winfsp/blob/master/License.txt')}
    if(-not $win.Binary){$terms+=,@(('rclone '+(L 'SetupLicense')),'https://rclone.org/licence/')}
    $win.Terms.Visible=$win.Licenses.Visible=[bool]$terms.Count
    $win.Terms.Text=(L 'SetupTerms')+$(if(-not $win.HasFsp){' '+(L 'SetupAdmin')})
    $win.Licenses.Links.Clear()
    $text=''
    $ranges=@(foreach($term in $terms){
        if($text){$text+='    '}
        ,@($text.Length,$term[0].Length,$term[1])
        $text+=$term[0]
    })
    $win.Licenses.Text=$text
    foreach($range in $ranges){[void]$win.Licenses.Links.Add($range[0],$range[1],$range[2])}
}
function Set-SetupStatus([string]$text,[string]$color='Text'){
    $win.Status.ForeColor=$palette[$color];$win.Status.Text=$text;$win.Status.Visible=[bool]$text
    $win.Form.Refresh();[Windows.Forms.Application]::DoEvents()
}
function Set-SetupBusy([bool]$busy){
    $win.Busy=$busy
    # Windows draws disabled text poorly on a dark background. Hide the buttons and lock the choices instead.
    foreach($button in $win.Go,$win.Cancel){$button.Visible=-not $busy}
    foreach($box in $win.Startup,$win.Daily){$box.AutoCheck=-not $busy}
    $win.Progress.Visible=$busy
}
function Start-GuidedInstall{
    Set-SetupBusy $true
    try{
        $win.HasFsp=Test-WinFsp
        if(-not $win.Binary){$win.Binary=Find-RcloneBinary}
        if(-not $win.HasFsp){
            Set-SetupStatus (L 'SetupFsp')
            Install-Dependency 'WinFsp.WinFsp'
            $win.HasFsp=Test-WinFsp
            if(-not $win.HasFsp){throw (L 'SetupNeedFsp')}
        }
        if(-not $win.Binary){
            Set-SetupStatus (L 'SetupRclone')
            Install-Dependency 'Rclone.Rclone'
            $win.Binary=Find-RcloneBinary
            if(-not $win.Binary){throw (L 'SetupNeedRclone')}
        }
        if(-not (Test-RcloneBinary $win.Binary)){$win.Binary=$null;throw (L 'SetupBadRclone')}
        Set-SetupStatus (L 'SetupVerify')
        $check=if($Prebuilt){@('RcloneDrives.ps1','-SelfTest')}else{@('Build.ps1')}
        $arguments=@('-NoProfile','-NonInteractive','-ExecutionPolicy','RemoteSigned','-File',('"'+(Join-Path $PSScriptRoot $check[0])+'"'))+@($check|Select-Object -Skip 1)
        if((Wait-Step "$PSHOME\powershell.exe" $arguments) -ne 0){throw (L 'SetupBadApp')}
        Set-SetupStatus (L 'SetupCopy')
        Install-Application $win.Binary $win.Startup.Checked $win.Daily.Checked
        if($script:Skipped.Count){
            $text=(L 'SetupLinks')+"`n"+($script:Skipped -join ', ')+"`n"+$launcher
            [void][Windows.Forms.MessageBox]::Show($win.Form,$text,$win.Form.Text,'OK','Information')
        }
        Start-Process -FilePath $launcher -WindowStyle Hidden
        $win.Busy=$false
        $win.Form.Close()
    }catch{
        $message=$_.Exception.Message
        Set-SetupBusy $false
        Update-Components
        Set-SetupStatus $message 'Error'
        $win.Go.Select()
    }
}
function New-SetupWindow{
    $form=[Windows.Forms.Form]::new()
    $win.Form=$form
    $form.Text='NAS Hopper   '+$version
    $form.AutoScaleMode='None'
    $form.FormBorderStyle='FixedDialog';$form.MaximizeBox=$false;$form.StartPosition='CenterScreen'
    $form.BackColor=$palette.Back;$form.ForeColor=$palette.Text
    $form.Icon=[Drawing.Icon]::new((Join-Path $PSScriptRoot 'NASHopper.ico'))
    $form.AutoSize=$true;$form.AutoSizeMode='GrowAndShrink'
    $body=[Windows.Forms.FlowLayoutPanel]::new()
    $win.Body=$body
    $body.FlowDirection='TopDown';$body.WrapContents=$false;$body.AutoSize=$true;$body.AutoSizeMode='GrowAndShrink'
    $body.Padding=[Windows.Forms.Padding]::new((S 24),(S 18),(S 24),(S 20))
    $form.Controls.Add($body)
    $null=Add-Line (New-Label (L 'SetupTitle')) Title Text 0
    $null=Add-Line (New-Label ((L 'SetupWhere')+"`n"+$dest)) Small Muted 4
    $win.Fsp=Add-Line (New-Label '') Text Text 18
    $win.Rclone=Add-Line (New-Label '') Text Text 6
    $browse=[Windows.Forms.LinkLabel]::new();$browse.Text=L 'SetupBrowse';$browse.UseMnemonic=$false
    $browse.LinkColor=$browse.ActiveLinkColor=$palette.Link
    $win.Browse=Add-Line $browse Small Link 4
    $browse.Add_LinkClicked({
        if($win.Busy){return}
        $picker=[Windows.Forms.OpenFileDialog]::new()
        $picker.Filter='rclone.exe|rclone.exe'
        try{
            if($picker.ShowDialog($win.Form) -ne 'OK'){return}
            if(Test-RcloneBinary $picker.FileName){$win.Binary=$picker.FileName;Set-SetupStatus '';Update-Components}
            else{Set-SetupStatus (L 'SetupBadRclone') 'Error'}
        }finally{$picker.Dispose()}
    })
    $win.Startup=Add-Line (New-Choice (L 'Startup') (-not $NoStartup)) Text Text 18
    $win.Daily=Add-Line (New-Choice (L 'SetupDaily') $false) Text Text 6
    $null=Add-Line (New-Label (L 'SetupDailyNote')) Small Muted 2 18
    $win.Terms=Add-Line (New-Label '') Small Muted 16
    $win.Licenses=Add-Line (New-Links '' @()) Small Muted 2
    $null=Add-Line (New-Links (L 'SetupPrivacy') @(,@((L 'SetupPolicy'),'https://github.com/whatsphone-creator/NAS-Hopper/blob/main/PRIVACY.md'))) Small Muted 10
    $win.Status=Add-Line (New-Label '') Text Text 16
    $win.Status.Visible=$false
    $progress=[Windows.Forms.ProgressBar]::new();$progress.Style='Marquee'
    $progress.Size=[Drawing.Size]::new((S 472),(S 6));$progress.Margin=[Windows.Forms.Padding]::new(0,(S 8),0,0)
    $progress.Visible=$false
    $win.Progress=$progress
    $body.Controls.Add($progress)
    $row=[Windows.Forms.FlowLayoutPanel]::new()
    $row.FlowDirection='RightToLeft';$row.WrapContents=$false
    $row.Size=[Drawing.Size]::new((S 472),(S 36));$row.Margin=[Windows.Forms.Padding]::new(0,(S 20),0,0)
    $win.Cancel=New-SetupButton (L 'Cancel') Button
    $win.Go=New-SetupButton (L 'SetupGo') Primary
    $row.Controls.Add($win.Cancel);$row.Controls.Add($win.Go)
    $win.Go.TabIndex=0;$win.Cancel.TabIndex=1
    $body.Controls.Add($row)
    $form.AcceptButton=$win.Go;$form.CancelButton=$win.Cancel
    $win.Go.Add_Click({Start-GuidedInstall})
    $win.Cancel.Add_Click({$win.Form.Close()})
    $form.Add_FormClosing({param($sender,$evt) if($win.Busy -and $evt.CloseReason -eq 'UserClosing'){$evt.Cancel=$true}})
    $form.Add_Shown({$win.Form.Activate();$win.Go.Select()})
    $dark=1
    if($palette.Button){try{[void][NasHopperSetup.Native]::DwmSetWindowAttribute($form.Handle,20,[ref]$dark,4)}catch{}}
    Update-Components
}
if($PreviewPath){
    # Draw every language with sample data. Nothing is installed or downloaded.
    $out=(Resolve-Path -LiteralPath $PreviewPath).ProviderPath
    foreach($lang in 0..2){
        $script:Language=$lang
        foreach($state in 'missing','ready','busy'){
            $ready=$state -eq 'ready'
            $win=@{Busy=$false;HasFsp=$ready;Binary=$(if($ready){'C:\Program Files\rclone\rclone.exe'})}
            New-SetupWindow
            $form=$win.Form
            $form.ShowInTaskbar=$false;$form.StartPosition='Manual';$form.Location=[Drawing.Point]::new(-20000,-20000)
            $form.Show()
            if($state -eq 'busy'){Set-SetupBusy $true;Set-SetupStatus (L 'SetupFsp')}
            $form.Refresh();[Windows.Forms.Application]::DoEvents()
            foreach($control in $win.Body.Controls){
                if($control.Visible -and -not $win.Body.ClientRectangle.Contains($control.Bounds)){throw "Setup text does not fit: $($control.Text)"}
            }
            if($win.Terms.Visible -eq $ready){throw 'Setup must show the licenses only when it downloads something'}
            $pic=[Drawing.Bitmap]::new($form.Width,$form.Height)
            $form.DrawToBitmap($pic,[Drawing.Rectangle]::new(0,0,$pic.Width,$pic.Height))
            $pic.Save((Join-Path $out "Setup-$lang-$state.png"),[Drawing.Imaging.ImageFormat]::Png)
            $pic.Dispose()
            $win.Busy=$false
            $form.Dispose()
        }
    }
    'PASS setup window in three languages'
    return
}
$win=@{Busy=$false;HasFsp=$fsp;Binary=$binary}
if($binary -and -not (Test-RcloneBinary $binary)){$win.Binary=$null}
New-SetupWindow
[void]$win.Form.ShowDialog()
$win.Form.Dispose()
