param([switch]$Package)
$ErrorActionPreference='Stop'
if($PSVersionTable.PSVersion.Major -ne 5 -or -not [Environment]::Is64BitProcess){throw 'Use Windows PowerShell 5.1 x64'}
$compile=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
Push-Location -LiteralPath $PSScriptRoot
$metadata=Join-Path $PSScriptRoot ('BuildInfo-'+[guid]::NewGuid().ToString('N')+'.cs')
try{
    $v=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'version.txt')).Trim()
    if($v -cnotmatch '^[0-9]+\.[0-9]+\.[0-9]+$'){throw 'Invalid version'}
    [IO.File]::WriteAllText($metadata,@"
[assembly: System.Reflection.AssemblyProduct("NAS Hopper")]
[assembly: System.Reflection.AssemblyVersion("$v.0")]
[assembly: System.Reflection.AssemblyFileVersion("$v.0")]
[assembly: System.Reflection.AssemblyInformationalVersion("$v")]
"@)
    & $compile /nologo /target:library /platform:x64 /optimize+ /r:System.Management.dll /r:System.Security.dll /r:System.Web.Extensions.dll /out:DrivesV2.dll DrivesV2.cs $metadata
    if($LASTEXITCODE){throw 'Core compilation failed'}
    & $compile /nologo /target:library /platform:x64 /optimize+ /r:System.Drawing.dll /r:System.Windows.Forms.dll /out:RcloneTaskbar.dll RcloneTaskbar.cs MenuStyle.cs DriveEditor.cs ActivityChart.cs $metadata
    if($LASTEXITCODE){throw 'Taskbar compilation failed'}
    & $compile /nologo /target:winexe /platform:x64 /optimize+ /r:System.Windows.Forms.dll /win32icon:NASHopper.ico /out:RcloneDrivesLauncher.exe RcloneDrivesLauncher.cs $metadata
    if($LASTEXITCODE){throw 'Launcher compilation failed'}
    & "$PSHOME\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\RcloneDrives.ps1 -SelfTest -TestBackup
    if($LASTEXITCODE){throw 'Checks failed'}
    if($Package){
        . "$PSScriptRoot\Update-Package.ps1" -Mode Library
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $out=Join-Path $PSScriptRoot "NAS-Hopper-$v-win-x64.zip"
        $tmp=$out+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
        $zip=[IO.Compression.ZipFile]::Open($tmp,'Create')
        try{
            foreach($n in $packageFiles){
                $e=[IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,(Join-Path $PSScriptRoot $n),$n)
            }
        }finally{$zip.Dispose()}
        $hash=(Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash
        $null=Test-Archive ([IO.File]::ReadAllBytes($tmp)) $hash $v
        if([IO.File]::Exists($out)){[IO.File]::Replace($tmp,$out,[NullString]::Value)}else{[IO.File]::Move($tmp,$out)}
        "Verified $out $hash"
    }
}finally{Pop-Location;[IO.File]::Delete($metadata)}



