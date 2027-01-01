param([string]$RclonePath,[switch]$NoStartup,[switch]$Guided,[switch]$CheckOnly,[switch]$Prebuilt)
$ErrorActionPreference='Stop'
if($PSVersionTable.PSVersion.Major -ne 5 -or -not [Environment]::Is64BitProcess){throw 'Use Windows PowerShell 5.1 x64'}
if($env:PROCESSOR_ARCHITECTURE -ne 'AMD64' -or $env:PROCESSOR_ARCHITEW6432 -eq 'ARM64'){
    throw 'NAS Hopper requires Windows x64 on an Intel or AMD processor.'
}
function Find-RcloneBinary {
    if($RclonePath){return (Resolve-Path -LiteralPath $RclonePath).ProviderPath}
    foreach($file in "$env:LOCALAPPDATA\Microsoft\WinGet\Links\rclone.exe","$env:ProgramFiles\WinGet\Links\rclone.exe",
                     "$env:ProgramFiles\rclone\rclone.exe",(Join-Path $PSScriptRoot 'rclone.exe')){
        if([IO.File]::Exists($file)){return $file}
    }
}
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
function Install-Dependency([ValidateSet('WinFsp.WinFsp','Rclone.Rclone')]$id){
    if(-not [IO.File]::Exists($winget)){throw 'WinGet not found. Follow the manual installation steps in README.md.'}
    $options=if($id -eq 'Rclone.Rclone'){@('--architecture','x64')}else{@()}
    $argsList=@('install','--id',$id,'--exact','--source','winget')+@($options)
    # WinGet may require an interactive license or administrator prompt.
    $p=Start-Process -FilePath $winget -ArgumentList $argsList -PassThru -Wait -WindowStyle Normal
    if($p.ExitCode){throw "Could not install $id. Install it manually and run Setup again."}
}
$dest=Join-Path $env:LOCALAPPDATA 'NAS Hopper'
$winget=Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
$binary=Find-RcloneBinary
$fsp=[bool](Get-Service -Name WinFsp.Launcher -ErrorAction SilentlyContinue)
$existing=(Test-Path -LiteralPath $dest) -or [IO.File]::Exists((Join-Path $env:LOCALAPPDATA 'RcloneDrives-Transferred\RcloneDrivesLauncher.exe'))
$evt=$null
try{
    if([Threading.EventWaitHandle]::TryOpenExisting('Local\RcloneDrivesShow',[ref]$evt)){$evt.Dispose();$existing=$true}
}catch [UnauthorizedAccessException]{$existing=$true}
if($CheckOnly){
    [pscustomobject]@{ExistingInstallation=$existing;WinFsp=$fsp;RcloneX64=(Test-RcloneBinary $binary);WinGet=[IO.File]::Exists($winget);Startup=(-not $NoStartup)}
    return
}
if($existing){throw 'An installation already exists. Use Check for updates inside NAS Hopper.'}
$checkForUpdates=$false
if($Guided){
    Add-Type -AssemblyName System.Windows.Forms
    $script:Root=$PSScriptRoot
    . (Join-Path $PSScriptRoot 'Locales.ps1')
    $script:Language=switch -Regex ([Globalization.CultureInfo]::CurrentUICulture.Name){
        '^zh-(TW|HK|MO|Hant)' {1;break}
        '^zh' {2;break}
        default {0}
    }
    $title='NAS Hopper   '+[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'version.txt')).Trim()
    if(-not $binary){
        $choice=[Windows.Forms.MessageBox]::Show((L 'SetupPick'),$title,'YesNoCancel','Question')
        if($choice -eq 'Cancel'){return}
        if($choice -eq 'Yes'){
            $picker=[Windows.Forms.OpenFileDialog]::new()
            $picker.Filter='rclone.exe|rclone.exe'
            try{if($picker.ShowDialog() -ne 'OK'){return};$binary=$picker.FileName}finally{$picker.Dispose()}
        }
    }
    if($binary -and -not (Test-RcloneBinary $binary)){throw 'Select the official rclone.exe for Windows x64.'}
    $packages=@()
    if(-not $fsp){$packages+='WinFsp.WinFsp'}
    if(-not $binary){$packages+='Rclone.Rclone'}
    $description=(L 'SetupInstall')+"`n`n"+$dest
    if($binary){$description+="`n`nrclone`n"+$binary}
    if($packages.Count){$description+="`n`n"+(L 'SetupPackages')+"`n"+($packages -join "`n")}
    if(-not $NoStartup){$description+="`n`n"+(L 'Startup')}
    if([Windows.Forms.MessageBox]::Show($description,$title,'OKCancel','Question','Button2') -ne 'OK'){return}
    $notice=(L 'SetupChecks')+"`n`n"+(L 'SetupPrivacy')+"`nhttps://github.com/whatsphone-creator/NAS-Hopper/blob/main/PRIVACY.md"
    $answer=[Windows.Forms.MessageBox]::Show($notice,$title,'YesNoCancel','Question','Button2')
    if($answer -eq 'Cancel'){return}
    $checkForUpdates=($answer -eq 'Yes')
    foreach($package in $packages){Install-Dependency $package}
    if(-not $binary){$binary=Find-RcloneBinary}
    $fsp=[bool](Get-Service -Name WinFsp.Launcher -ErrorAction SilentlyContinue)
}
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
. "$PSScriptRoot\Update-Package.ps1" -Mode Library
$stage=Join-Path $env:LOCALAPPDATA ('NAS-Hopper-Install-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($stage)
foreach($n in $packageFiles){[IO.File]::Copy((Join-Path $PSScriptRoot $n),(Join-Path $stage $n))}
foreach($n in 'LICENSE','PRIVACY.md'){[IO.File]::Copy((Join-Path $PSScriptRoot $n),(Join-Path $stage $n))}
[IO.File]::Copy($binary,(Join-Path $stage 'rclone.exe'))
if(-not (Test-RcloneBinary (Join-Path $stage 'rclone.exe'))){throw 'Copied rclone failed validation.'}
[IO.File]::WriteAllText((Join-Path $stage 'drives.json'),'[]')
[IO.File]::WriteAllText((Join-Path $stage 'rclone.conf'),[Environment]::NewLine)
$initial=@{Check=$checkForUpdates;TrayHint=$false;LastCheck=''}
if($Guided){$initial.Language=$script:Language}
[IO.File]::WriteAllText((Join-Path $stage 'preferences.json'),($initial|ConvertTo-Json))
[IO.Directory]::Move($stage,$dest)
Add-Type -Path (Join-Path $dest 'RcloneTaskbar.dll')
$folders=@('Programs','DesktopDirectory')
if(-not $NoStartup){$folders+='Startup'}
$skipped=@()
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
        $skipped+=$dir
        Write-Warning ("Could not create shortcut in "+$dir)
    }
}
$launcher=Join-Path $dest 'RcloneDrivesLauncher.exe'
if($Guided){
    $message=L 'SetupDone'
    if($skipped.Count){$message=(L 'SetupLinks')+"`n"+($skipped -join ', ')+"`n"+$launcher+"`n`n"+$message}
    if([Windows.Forms.MessageBox]::Show($message,$title,'YesNo','Information') -eq 'Yes'){
        Start-Process -FilePath $launcher -WindowStyle Hidden
    }
}else{"Installed. Open NAS Hopper with $launcher"}

