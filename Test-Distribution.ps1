param([string]$OutputDirectory)
$ErrorActionPreference='Stop'
$version=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'version.txt')).Trim()
if($version -cnotmatch '^[0-9]+\.[0-9]+\.[0-9]+$'){throw 'Invalid version'}
$stem="NAS-Hopper-$version"
$exe=Join-Path $PSScriptRoot "dist\$stem-setup-x64.exe"
$zip=Join-Path $PSScriptRoot "dist\$stem-setup-x64.zip"
$update=Join-Path $PSScriptRoot "$stem-win-x64.zip"
. (Join-Path $PSScriptRoot 'Update-Package.ps1') -Mode Library
if($apiRoot -cne 'https://api.github.com/repos/whatsphone-creator/NAS-Hopper/releases/'){
    throw 'Unexpected update repository'
}
$digest=(Get-FileHash -LiteralPath $update -Algorithm SHA256).Hash
$app=Test-Archive ([IO.File]::ReadAllBytes($update)) $digest $version
if(Compare-Object -ReferenceObject $packageFiles -DifferenceObject @($app.Keys) -CaseSensitive){throw 'Unexpected update contents'}
$release=@{tag_name="v$version";draft=$false;prerelease=$false;assets=@(@{
    name=[IO.Path]::GetFileName($update);state='uploaded';id=1;size=(Get-Item -LiteralPath $update).Length
    digest='sha256:'+$digest.ToLowerInvariant()
})}
if((Get-ReleasePlan $release ([version]'0.0.0')).Result -ne 'Available' -or
   (Get-ReleasePlan $release ([version]$version)).Result -ne 'Current'){throw 'Update selection failed'}
$newer=[version]::new(([version]$version).Major+1,1,0)
if((Get-ReleasePlan $release $newer).Result -ne 'Current'){throw 'An older release must not be offered'}
'PASS no downgrade for a newer installed build'
foreach($file in @($exe,'DrivesV2.dll','RcloneTaskbar.dll','RcloneDrivesLauncher.exe')){
    $path=if($file -eq $exe){$file}else{Join-Path $PSScriptRoot $file}
    $info=[Diagnostics.FileVersionInfo]::GetVersionInfo($path)
    if($info.ProductName -cne 'NAS Hopper' -or $info.ProductVersion -cne $version -or $info.FileVersion -cne "$version.0"){
        throw "Wrong Windows product metadata for $file"
    }
}
'PASS Windows product names and versions, update selection and digest'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive=[IO.Compression.ZipFile]::OpenRead($zip)
try{
    $expected=@($packageFiles)+@('Install.ps1','Setup.cmd','README.txt','LICENSE','PRIVACY.md')
    if($packageFiles.Count -ne 16){throw 'Archive incompatible with older updaters'}
    $notice=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'LICENSE')).Trim().Replace("`r","")
    if(-not [Text.Encoding]::UTF8.GetString($app['Launch.ps1']).Replace("`r","").Contains($notice)){throw 'Missing license in update'}
    if(Compare-Object -ReferenceObject $expected -DifferenceObject @($archive.Entries.FullName) -CaseSensitive){throw 'Unexpected setup contents'}
    foreach($name in $packageFiles){
        $stream=$archive.GetEntry($name).Open()
        try{$bytes=Read-Limited $stream 2097152}finally{$stream.Dispose()}
        $eq=[Collections.StructuralComparisons]::StructuralEqualityComparer
        if(-not $eq.Equals($bytes,$app[$name]) -or -not $eq.Equals($bytes,[IO.File]::ReadAllBytes((Join-Path $PSScriptRoot $name)))){
            throw "Different build input or payload for $name"
        }
    }
}finally{$archive.Dispose()}
$setup=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes($exe))
$resource=$setup.GetManifestResourceStream('Setup.zip')
try{$embedded=Read-Limited $resource 8388608}finally{$resource.Dispose()}
if(-not $eq.Equals($embedded,[IO.File]::ReadAllBytes($zip))){throw 'Different installer payloads'}
'PASS setup EXE, setup ZIP and update ZIP carry the same application'
if($OutputDirectory){
    $out=[IO.Path]::GetFullPath($OutputDirectory)
    if(Test-Path -LiteralPath $out){throw 'Choose a new output directory'}
    [void][IO.Directory]::CreateDirectory($out)
    $checks=foreach($path in @($exe,$zip,$update)){
        $name=[IO.Path]::GetFileName($path)
        $dest=Join-Path $out $name
        [IO.File]::Copy($path,$dest)
        (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash.ToLowerInvariant()+'  '+$name
    }
    [IO.File]::WriteAllLines((Join-Path $out 'SHA256SUMS.txt'),[string[]]$checks,[Text.Encoding]::ASCII)
    'PASS staged three archives and checksums'
}
