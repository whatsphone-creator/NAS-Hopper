# Mount throwaway WebDAV folders with the real rclone and WinFsp.
# Everything stays in a temporary folder with its own configuration, cache and free drive letters.
# -TrustCertificate briefly adds the test certificate to the trusted roots of this computer. Use it only on a disposable machine.
param([Parameter(Mandatory=$true)][string]$RclonePath,[switch]$TrustCertificate)
$ErrorActionPreference='Stop'
function Assert-Result($ok,[string]$name){
    if(-not $ok){throw $name}
    'PASS '+$name
}
function Wait-Until([scriptblock]$test,[int]$seconds=30){
    for($i=0;$i -lt $seconds*4;$i++){
        if(& $test){return $true}
        Start-Sleep -Milliseconds 250
    }
    return $false
}
function Get-FreePort{
    $listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
    $listener.Start()
    try{return $listener.LocalEndpoint.Port}finally{$listener.Stop()}
}
$work=Join-Path ([IO.Path]::GetTempPath()) ('nas-hopper-mount-'+[guid]::NewGuid().ToString('N'))
$app=Join-Path $work 'app'
$files=Join-Path $work 'server'
foreach($dir in $app,(Join-Path $files 'Photos'),(Join-Path $files 'Archive')){[void][IO.Directory]::CreateDirectory($dir)}
foreach($name in 'RcloneDrives.ps1','DrivesV2.Core.ps1','DrivesV2.dll'){[IO.File]::Copy((Join-Path $PSScriptRoot $name),(Join-Path $app $name))}
[IO.File]::Copy((Resolve-Path -LiteralPath $RclonePath).ProviderPath,(Join-Path $app 'rclone.exe'))
[IO.File]::WriteAllText((Join-Path $app 'rclone.conf'),[Environment]::NewLine)
[IO.File]::WriteAllText((Join-Path $files 'Photos\first.txt'),'first')
$env:RCLONE_CACHE_DIR=Join-Path $work 'cache'
# Load the library from here, so that the temporary copy can be deleted afterwards.
Add-Type -Path (Join-Path $PSScriptRoot 'DrivesV2.dll')
# TEMPORARY: what rclone receives before the fix.
'     console input '+[Console]::InputEncoding.WebName+', preamble '+[Console]::InputEncoding.GetPreamble().Length
$psi=[Diagnostics.ProcessStartInfo]::new((Join-Path $app 'rclone.exe'),'obscure -')
$psi.UseShellExecute=$false;$psi.RedirectStandardInput=$true;$psi.RedirectStandardOutput=$true
$p=[Diagnostics.Process]::Start($psi)
$p.StandardInput.BaseStream.Write([Text.Encoding]::ASCII.GetBytes("sample-pass`n"),0,12);$p.StandardInput.Close()
'     obscured length before the fix '+$p.StandardOutput.ReadToEnd().Trim().Length+', 36 is correct'
. (Join-Path $app 'RcloneDrives.ps1') -CoreOnly
function L($key){$key}
function Start-Server([string]$kind,[string[]]$options){
    $port=Get-FreePort
    $line=@('serve',$kind,('"'+$files+'"'),'--addr',"127.0.0.1:$port",'--dir-cache-time','0s')+$options
    $null=Start-Process -FilePath $script:RcloneExe -ArgumentList $line -WindowStyle Hidden
    if(-not (Wait-Until {[RcloneDrives.V2]::Probe("http://127.0.0.1:$port") -ge 0})){throw "The $kind server did not start"}
    return $port
}
function Get-Problem([string]$url,[string]$password='sample-pass'){
    $name='check'+[guid]::NewGuid().ToString('N')
    if(-not (New-WebDavRemote $name $url 'sample' $password).Ok){throw 'Could not save the test connection'}
    $result=Test-Remote $name
    if($result.Ok){return ''}
    $script:said=$result.Err
    return Get-FriendlyError $result.Err
}
function Assert-Problem([string]$expected,[string]$name,[string]$url,[string]$password='sample-pass'){
    $script:said=''
    $actual=Get-Problem $url $password
    if($actual -cne $expected){Write-Host "     expected [$expected], got [$actual]: $script:said"}
    Assert-Result ($actual -ceq $expected) $name
}
$login=@('--user','sample','--pass','sample-pass')
try{
    Assert-Result (Test-RcloneVersion) 'Current rclone accepted'
    # A UTF-8 console must not change the password.
    [Console]::InputEncoding=[Text.Encoding]::UTF8
    # The result is 16 random bytes and the password in Base64. Reading it back would hide a byte order mark.
    Assert-Result ((Invoke-Rclone @('obscure','-') "sample-pass`n").Out.Trim().Length -eq 36) 'Password reaches rclone unchanged'
    $dav=Start-Server 'webdav' $login
    $base="http://127.0.0.1:$dav"

    # Connection messages, as this rclone release words them.
    Assert-Problem '' 'Connection accepted' "$base/Photos"
    Assert-Problem 'PathError' 'Wrong folder' "$base/Photoz"
    Assert-Problem 'AuthError' 'Wrong password' "$base/Photos" 'wrong-pass'
    $web=Start-Server 'http' @()
    Assert-Problem 'DavError' 'Web server without WebDAV' "http://127.0.0.1:$web/Photos"
    Assert-Problem 'NotHttps' 'HTTP port opened with HTTPS' "https://127.0.0.1:$dav/Photos"
    $openssl=Join-Path $env:ProgramFiles 'Git\usr\bin\openssl.exe'
    if([IO.File]::Exists($openssl)){
        $cert=Join-Path $work 'cert.pem';$key=Join-Path $work 'key.pem'
        $line='req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=localhost -addext subjectAltName=DNS:localhost -keyout "'+$key+'" -out "'+$cert+'"'
        $made=Start-Process -FilePath $openssl -ArgumentList $line -Wait -PassThru -WindowStyle Hidden
        if($made.ExitCode){throw 'Could not create the test certificate'}
        $tls=Start-Server 'webdav' ($login+@('--cert',('"'+$cert+'"'),'--key',('"'+$key+'"')))
        Assert-Problem 'CertTrust' 'Self-signed certificate' "https://localhost:$tls/Photos"
        if($TrustCertificate){
            $trusted=[Security.Cryptography.X509Certificates.X509Certificate2]::new($cert)
            $store=[Security.Cryptography.X509Certificates.X509Store]::new('Root','LocalMachine')
            $store.Open('ReadWrite')
            try{
                $store.Add($trusted)
                Assert-Problem '' 'Self-signed certificate accepted once Windows trusts it' "https://localhost:$tls/Photos"
                Assert-Problem 'CertName' 'Trusted certificate for another address' "https://127.0.0.1:$tls/Photos"
            }finally{$store.Remove($trusted);$store.Close()}
        }
    }

    # Three drives. Two share a Chinese name.
    $photos=-join [char[]](0x76F8,0x7C3F)
    $letters=@('Q','R','S','T','U','V','W' | Where-Object {[IO.Directory]::GetLogicalDrives() -notcontains "${_}:\"} | ForEach-Object {"${_}:"})
    $list=@(
        [pscustomobject]@{letter=$letters[0];name=$photos;remote='photos:';networkMode=$true;cacheMode='writes';autoMount=$false}
        [pscustomobject]@{letter=$letters[1];name=$photos;remote='archive:';networkMode=$true;cacheMode='writes';autoMount=$false}
        [pscustomobject]@{letter=$letters[2];name="Team, files";remote='team:';networkMode=$false;cacheMode='writes';autoMount=$false}
    )
    foreach($pair in @('photos','Photos'),@('archive','Archive'),@('team','Archive')){
        if(-not (New-WebDavRemote $pair[0] "$base/$($pair[1])" 'sample' 'sample-pass').Ok){throw 'Could not save a drive connection'}
    }
    Write-DriveConfig $list
    $urls=Get-RemoteUrls
    foreach($d in $list){
        Start-ManagedMount $d $urls
        if(-not (Wait-Until {[IO.Directory]::GetLogicalDrives() -contains ($d.letter+'\')})){
            $log=Get-DriveLogPath $d
            if([IO.File]::Exists($log)){Get-Content -LiteralPath $log | Write-Host}
            throw "Drive $($d.letter) did not appear"
        }
    }
    $disks=@{}
    foreach($disk in Get-CimInstance Win32_LogicalDisk){$disks[$disk.DeviceID]=$disk}
    foreach($d in $list){'     '+$d.letter+' label=['+$disks[$d.letter].VolumeName+'] network=['+$disks[$d.letter].ProviderName+']'}
    foreach($d in $list[0..1]){
        Assert-Result ($disks[$d.letter].ProviderName -ceq "\\server\$photos $($d.letter[0])") "Network name of $($d.letter)"
    }
    Assert-Result ($disks[$list[2].letter].VolumeName -ceq 'Team files') "Label of $($list[2].letter)"

    # Files added by another device appear after Refresh.
    $drive=$list[0]
    $root=$drive.letter+'\'
    $id=(Find-MountProcess $drive.letter)[0].ProcessId
    Assert-Result ([IO.File]::ReadAllText($root+'first.txt') -ceq 'first') 'Read through the drive'
    $null=[IO.Directory]::GetFiles($root)
    [IO.File]::WriteAllText((Join-Path $files 'Photos\second.txt'),'second')
    Start-Sleep -Seconds 3
    Assert-Result (-not [IO.File]::Exists($root+'second.txt')) 'New server file is hidden by the folder cache'
    Clear-Listing $drive $id
    Assert-Result (Wait-Until {[IO.Directory]::GetFiles($root) -contains ($root+'second.txt')} 5) 'Refresh shows the new server file'

    # Safe eject waits for the upload. Refresh must not drop it.
    $data=[byte[]]::new(3000000)
    [Random]::new(7).NextBytes($data)
    [IO.File]::WriteAllBytes($root+'upload.bin',$data)
    Assert-Result (-not (Request-SafeStop $drive $id)) 'Eject refused while a file is waiting to upload'
    Clear-Listing $drive $id
    Assert-Result ([IO.File]::Exists($root+'upload.bin')) 'Refresh keeps the waiting file'
    Assert-Result (Wait-Until {Request-SafeStop $drive $id} 40) 'Eject accepted after the upload'
    $sent=[IO.File]::ReadAllBytes((Join-Path $files 'Photos\upload.bin'))
    Assert-Result ([Collections.StructuralComparisons]::StructuralEqualityComparer.Equals($sent,$data)) 'Uploaded file is complete'
    Assert-Result (Wait-Until {[IO.Directory]::GetLogicalDrives() -notcontains $root} 5) 'Drive letter released'
}finally{
    Get-Process -Name rclone -ErrorAction SilentlyContinue | Where-Object {$_.Path -eq (Join-Path $app 'rclone.exe')} | Stop-Process -Force
    if(-not (Wait-Until {try{[IO.Directory]::Delete($work,$true);$true}catch{$false}} 10)){Write-Warning "Could not remove $work"}
}
