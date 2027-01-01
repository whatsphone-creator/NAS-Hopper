param([string]$UpdateZip,[string]$ExpectedSHA256)
$ErrorActionPreference='Stop'
if($PSVersionTable.PSVersion.Major -ne 5 -or -not [Environment]::Is64BitProcess){throw 'Use Windows PowerShell 5.1 x64'}
$build=-not $UpdateZip
if($build){
    & (Join-Path $PSScriptRoot 'Build.ps1') -Package
}
$version=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'version.txt')).Trim()
if($version -notmatch '^\d+\.\d+\.\d+$'){throw 'Invalid version'}
if($build){
    $UpdateZip=Join-Path $PSScriptRoot "NAS-Hopper-$version-win-x64.zip"
    $ExpectedSHA256=(Get-FileHash -LiteralPath $UpdateZip -Algorithm SHA256).Hash
}
if(-not $ExpectedSHA256){throw 'Supply the expected SHA-256 digest of the trusted update ZIP.'}
. (Join-Path $PSScriptRoot 'Update-Package.ps1') -Mode Library
$inputPath=(Resolve-Path -LiteralPath $UpdateZip).ProviderPath
$content=Test-Archive ([IO.File]::ReadAllBytes($inputPath)) $ExpectedSHA256 $version
# Refuse to mix an older prebuilt archive with incompatible setup scripts.
foreach($name in $packageFiles){
    if($name -match '\.(dll|exe)$'){continue}
    $source=[IO.File]::ReadAllBytes((Join-Path $PSScriptRoot $name))
    if(-not [Collections.StructuralComparisons]::StructuralEqualityComparer.Equals($source,$content[$name])){
        throw "Different release source for $name"
    }
}
$root=Join-Path $PSScriptRoot 'dist'
[void][IO.Directory]::CreateDirectory($root)
$stage=Join-Path $root ([guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($stage)
$stem="NAS-Hopper-$version-setup-x64"
$exe=Join-Path $stage "$stem.exe"
$zipPath=Join-Path $stage "$stem.zip"
$content['Install.ps1']=[IO.File]::ReadAllBytes((Join-Path $PSScriptRoot 'Install.ps1'))
$cmd=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Setup.cmd')).Replace(' -Guided',' -Guided -Prebuilt')
if($cmd -notmatch ' -Guided -Prebuilt'){throw 'Missing prebuilt entry point'}
$content['Setup.cmd']=[Text.Encoding]::ASCII.GetBytes(($cmd -replace '\r?\n',[Environment]::NewLine))
$guide=@'
NAS Hopper for Windows 10 and 11 x64

Extract all files together, then open Setup.cmd for a new installation.
Setup checks the included app and can use WinGet for missing dependencies
after confirmation. You can also select an official x64 rclone.exe.
The app requires WinFsp, Windows PowerShell 5.1 and .NET Framework 4.8.

If NAS Hopper is already installed, use Settings > Check for updates.
Keep your current drive settings and rclone.conf private.

https://github.com/whatsphone-creator/NAS-Hopper
'@
$content['README.txt']=[Text.Encoding]::ASCII.GetBytes($guide)
$names=@($packageFiles)+@('Install.ps1','Setup.cmd','README.txt','LICENSE','PRIVACY.md')
foreach($name in 'LICENSE','PRIVACY.md'){
    $content[$name]=[IO.File]::ReadAllBytes((Join-Path $PSScriptRoot $name))
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip=[IO.Compression.ZipFile]::Open($zipPath,'Create')
try{
    foreach($name in $names){
        $entry=$zip.CreateEntry($name)
        $entry.LastWriteTime=[DateTimeOffset]::new(2020,1,1,0,0,0,[TimeSpan]::Zero)
        $s=$entry.Open()
        try{$s.Write($content[$name],0,$content[$name].Length)}finally{$s.Dispose()}
    }
}finally{$zip.Dispose()}
$digest=(Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash
$manifest=@"
[assembly: System.Reflection.AssemblyVersion("$version.0")]
[assembly: System.Reflection.AssemblyFileVersion("$version.0")]
[assembly: System.Reflection.AssemblyInformationalVersion("$version")]
internal static class SetupInfo {
    public const string Sha256="$digest";
    public static readonly string[] Files={"$($names -join '","')"};
}
"@
$cs=Join-Path $stage 'SetupInfo.cs'
[IO.File]::WriteAllText($cs,$manifest)
$compile=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$icon=Join-Path $PSScriptRoot 'NASHopper.ico'
& $compile /nologo /platform:anycpu /target:winexe /optimize+ /r:System.IO.Compression.dll /r:System.Windows.Forms.dll "/win32icon:$icon" "/resource:$zipPath,Setup.zip" "/out:$exe" (Join-Path $PSScriptRoot 'Setup.cs') $cs
if($LASTEXITCODE){throw 'Bootstrapper compilation failed'}
$errorPath=Join-Path $stage 'setup-check.log'
$test=Start-Process -FilePath $exe -ArgumentList '--check' -WindowStyle Hidden -RedirectStandardError $errorPath -Wait -PassThru
if($test.ExitCode -ne 0){throw "Embedded self-test failed with code $($test.ExitCode). $([IO.File]::ReadAllText($errorPath))"}
$checks=foreach($file in $exe,$zipPath){
    $name=[IO.Path]::GetFileName($file)
    [IO.File]::Copy($file,(Join-Path $root $name),$true)
    (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()+'  '+$name
}
[IO.File]::WriteAllLines((Join-Path $root 'SHA256SUMS.txt'),[string[]]$checks,[Text.Encoding]::ASCII)
$checks
'PASS Windows x64 setup archive and embedded startup check'
