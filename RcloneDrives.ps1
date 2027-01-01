param(
    [switch]$AutoMount,
    [switch]$Status,
    [switch]$SelfTest, [switch]$CoreOnly, [switch]$Preview, [switch]$UiCheck, [switch]$TestBackup
)

$ErrorActionPreference = 'Stop'
$script:Root = Split-Path -Parent $PSCommandPath

foreach ($v in 'HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY', 'http_proxy', 'https_proxy', 'all_proxy') { [Environment]::SetEnvironmentVariable($v, $null, 'Process') }
$script:ConfigPath = Join-Path $script:Root 'drives.json'

function Add-DriveObjects {

param($Node, [System.Collections.ArrayList]$Into)
    if ($null -eq $Node) { return }
    if ($Node -is [array]) { foreach ($x in $Node) { Add-DriveObjects -Node $x -Into $Into }; return }
    if ($Node.PSObject.Properties['letter']) { [void]$Into.Add($Node); return }
    if ($Node.PSObject.Properties['value']) { Add-DriveObjects -Node $Node.value -Into $Into }
}

function Read-DriveConfig {
    param([string]$Path = $script:ConfigPath)
    $list = New-Object System.Collections.ArrayList
    if (Test-Path $Path) {
        $raw = [IO.File]::ReadAllText($Path)
        if (-not [string]::IsNullOrWhiteSpace($raw)) { Add-DriveObjects -Node ($raw | ConvertFrom-Json) -Into $list }
    }
    
    return $list.ToArray()
}

function Write-DriveConfig {
    param($Drives, [string]$Path = $script:ConfigPath)
    $flat = New-Object System.Collections.ArrayList
    Add-DriveObjects -Node @($Drives) -Into $flat
    $json = ConvertTo-Json -InputObject $flat.ToArray() -Depth 5
    if ($json -notmatch '^\s*\[') { $json = "[`r`n$json`r`n]" }
    
    $full = [IO.Path]::GetFullPath($Path)
    $tmp = Join-Path (Split-Path -Parent $full) ('.' + [IO.Path]::GetFileName($full) + '.' + [guid]::NewGuid().ToString('N') + '.tmp')
    try {
        Set-Content -Path $tmp -Value $json -Encoding UTF8
        if (Test-Path -LiteralPath $full) { [IO.File]::Replace($tmp, $full, [NullString]::Value) }   
        else { [IO.File]::Move($tmp, $full) }
    }
    catch {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        throw
    }
}

$script:RcloneExe = Join-Path $script:Root 'rclone.exe'
$env:RCLONE_CONFIG = Join-Path $script:Root 'rclone.conf'

# ---------- rclone ----------

function Get-DriveLogPath {
    param($D)
    Join-Path $script:Root ('rclone-' + $D.letter.Substring(0, 1) + '.log')
}

function Get-LanPeerAddress {
    param([string]$Url, [int]$TimeoutMs = 700)
    if (-not $Url) { return $null }
    $c=$null
    try {
        $u = [uri]$Url
        $c = New-Object System.Net.Sockets.TcpClient
        if(-not $c.ConnectAsync($u.DnsSafeHost, $u.Port).Wait($TimeoutMs) -or -not $c.Connected){return $null}
        # Use the actual peer for the neighbor check. Do not perform a second DNS lookup.
        $peer=$c.Client.RemoteEndPoint.Address
        if($peer.IsIPv4MappedToIPv6){$peer=$peer.MapToIPv4()}
        return $peer.ToString()
    }
    catch { return $null }
    finally {if($c){$c.Dispose()}}
}

function Get-DriveProp($D, [string]$Name) { return [string]$D.PSObject.Properties[$Name].Value }

function Get-RemoteName($D) { return ("$($D.remote)" -split ':', 2)[0] }

function Get-RemoteUrls {
    
    param([string]$ConfigPath)
    $h = @{}
    $r = Invoke-Rclone -TimeoutSec 4 -ArgList (@('config', 'dump') + (Get-ConfigArgs $ConfigPath))
    try { $all = $r.Out | ConvertFrom-Json } catch { return $h }
    if ($all) { foreach ($p in $all.PSObject.Properties) { $h[$p.Name] = [string]$p.Value.url } }
    return $h
}

function Get-MountMode {
    
    param($Proc, $D, [hashtable]$Urls)
    if ($Proc -and $Proc.CommandLine -match '--webdav-url') { return 'lan' }
    $lan = Get-DriveProp $D 'lanUrl'
    if ($lan -and $Urls -and $Urls[(Get-RemoteName $D)] -ceq $lan) { return 'lan' }
    return 'wan'
}

$script:MacLookup = {
    param([string]$Ip)
    $n = Get-NetNeighbor -IPAddress $Ip -ErrorAction SilentlyContinue |
        Where-Object { $_.LinkLayerAddress -and $_.LinkLayerAddress -ne '00-00-00-00-00-00' -and @('Unreachable', 'Incomplete') -notcontains [string]$_.State } |
        Select-Object -First 1
    if ($n) { return [string]$n.LinkLayerAddress }
    return $null
}

function Get-LanMac {
    
    param([string]$LanUrl, [scriptblock]$MacLookup = $script:MacLookup)
    $peer=Get-LanPeerAddress $LanUrl
    if (-not $peer) { return $null }
    try { $mac = & $MacLookup $peer } catch { return $null }
    if ($mac) { return [string]$mac }
    return $null
}

function Test-OwnLan {
    
    param($D, [scriptblock]$MacLookup = $script:MacLookup)
    $lan = Get-DriveProp $D 'lanUrl'
    $peer=Get-LanPeerAddress $lan
    if (-not $peer) { return 'down' }
    $want = Get-DriveProp $D 'lanMac'
    $mac = $null
    try { $mac = & $MacLookup $peer } catch { }
    if ($want -and $mac -and $mac -eq $want) { return 'ok' }
    return 'mismatch'
}

function Get-VfsMetaDir($D) {
    $cache=if($env:RCLONE_CACHE_DIR){$env:RCLONE_CACHE_DIR}else{Join-Path $env:LOCALAPPDATA 'rclone'}
    Join-Path $cache ('vfsMeta\'+(Get-RemoteName $D))
}

function Set-RemoteUrl {
    
    param([string]$Name, [string]$Url, [string]$ConfigPath)
    $r = Invoke-Rclone -ArgList (@('config', 'update', $Name, "url=$Url", '--non-interactive') + (Get-ConfigArgs $ConfigPath))
    return ($r.Code -eq 0)
}

function Sync-RemoteUrl {

param($D, $UseLan = $null, [string]$ConfigPath, [hashtable]$Urls, [scriptblock]$MacLookup = $script:MacLookup)
    $lan = Get-DriveProp $D 'lanUrl'; $wan = Get-DriveProp $D 'wanUrl'
    if (-not $lan -or -not $wan) { return $null }
    if ($null -eq $UseLan) { $UseLan = ((Test-OwnLan $D $MacLookup) -eq 'ok') }
    $target = $wan; $mode = 'wan'
    if ($UseLan) { $target = $lan; $mode = 'lan' }
    $name = Get-RemoteName $D
    $cur = if ($Urls) { $Urls[$name] } else { (Get-RemoteInfo -Name $name -ConfigPath $ConfigPath)['url'] }
    if ($cur -cne $target -and (Set-RemoteUrl -Name $name -Url $target -ConfigPath $ConfigPath) -and $Urls) { $Urls[$name] = $target }
    return $mode
}

function Get-UrlPath([string]$Url) {
    try { return ([uri]$Url).AbsolutePath.TrimEnd('/') } catch { return '' }
}

function Get-RcloneProcesses {
    
    return , @(Get-CimInstance Win32_Process -Filter "Name='rclone.exe'" -ErrorAction SilentlyContinue)
}

function Find-MountProcess {
    param([string]$Letter, $Procs)
    if ($null -eq $Procs) { $Procs = Get-RcloneProcesses }
    $l = [regex]::Escape($Letter.Substring(0, 1))
    return , @($Procs | Where-Object {
            $_.CommandLine -and $_.CommandLine -match '\smount\s' -and $_.CommandLine -match ('\s' + $l + ':(\s|"|$)')
        })
}

function Wait-DriveState {
    param([string]$Letter, [bool]$Mounted, [int]$Seconds = 20)
    for ($i = 0; $i -lt ($Seconds * 4); $i++) {
        $now = (Test-Path ($Letter + '\'))
        if ($now -eq $Mounted) { return $true }
        Start-Sleep -Milliseconds 250
    }
    return ((Test-Path ($Letter + '\')) -eq $Mounted)
}

function Format-Arg([string]$a) {
    if ($a -match '[\s"]') { return '"' + ($a -replace '"', '\"') + '"' }
    return $a
}

function Invoke-Rclone {
    
    param([string[]]$ArgList, [string]$StdIn = $null, [int]$TimeoutSec = 30)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:RcloneExe
    $psi.Arguments = (($ArgList | ForEach-Object { Format-Arg $_ }) -join ' ')
    $psi.StandardOutputEncoding=[Text.Encoding]::UTF8
    $psi.StandardErrorEncoding=[Text.Encoding]::UTF8
    $psi.EnvironmentVariables.Remove('NAS_HOPPER_GITHUB_TOKEN')
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.RedirectStandardInput = $true
    # When the console uses UTF-8, .NET sends a byte order mark first and it becomes part of the password.
    try { [Console]::InputEncoding = [Text.UTF8Encoding]::new($false) } catch { }
    $p = [System.Diagnostics.Process]::Start($psi)
    $outT = $p.StandardOutput.ReadToEndAsync(); $errT = $p.StandardError.ReadToEndAsync()
    if ($null -ne $StdIn) {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($StdIn)
        $p.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
        $p.StandardInput.BaseStream.Flush()
    }
    $p.StandardInput.Close()
    if (-not $p.WaitForExit($TimeoutSec * 1000)) {
        try { $p.Kill() } catch { }
        return [pscustomobject]@{ Code = -1; Out = ''; Err = 'timeout' }
    }
    return [pscustomobject]@{ Code = $p.ExitCode; Out = $outT.Result; Err = $errT.Result }
}

function Get-ConfigArgs([string]$ConfigPath) {
    if ($ConfigPath) { return , @('--config', $ConfigPath) }
    return , @()
}

function Get-RemoteNames {
    param([string]$ConfigPath)
    $r = Invoke-Rclone -ArgList (@('listremotes') + (Get-ConfigArgs $ConfigPath))
    return , @($r.Out -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

function Set-WebDavFields {
    param([string]$Name,[string]$Url,[string]$User,[string]$Password,[string]$ObscuredPass,[string]$ConfigPath,[bool]$New)
    # Store WebDAV fields atomically without exposing the password or its reversible form in process arguments.
    try{
        if(-not $ConfigPath){$ConfigPath=$env:RCLONE_CONFIG}
        if($Name -match '(^-|\[|\]|[\x00-\x1F])' -or $User -match '[\x00-\x1F]' -or -not (Test-ServerUrl $Url)){throw 'Invalid WebDAV fields'}
        if($Password){
            $ob=Invoke-Rclone -ArgList @('obscure','-') -StdIn ($Password + [char]10)
            if($ob.Code -ne 0 -or -not $ob.Out.Trim()){throw 'Could not obscure the password'}
            $ObscuredPass=$ob.Out.Trim()
        }
        $fields=[ordered]@{url=$Url;user=$User}
        if($ObscuredPass){$fields.pass=$ObscuredPass}
        $lines=[Collections.Generic.List[string]]::new()
        $inside=$false;$found=$false
        foreach($line in [IO.File]::ReadAllLines($ConfigPath)){
            if($line -match '^\s*\[([^\]]+)\]\s*$'){
                $inside=$Matches[1] -ceq $Name
                if($inside){
                    if($New -or $found){throw 'Duplicate remote'}
                    $found=$true
                    $lines.Add($line)
                    foreach($key in $fields.Keys){$lines.Add($key+' = '+$fields[$key])}
                    continue
                }
            }
            if($inside -and $line -match '^\s*(url|user|pass)\s*=' -and $fields.Contains($Matches[1])){continue}
            $lines.Add($line)
        }
        if($New){
            $lines.Add('');$lines.Add('['+$Name+']');$lines.Add('type = webdav');$lines.Add('vendor = other')
            foreach($key in $fields.Keys){$lines.Add($key+' = '+$fields[$key])}
        }elseif(-not $found){throw 'Unknown remote'}
        [RcloneDrives.V2]::Save($ConfigPath,[Text.Encoding]::UTF8.GetBytes(($lines -join [Environment]::NewLine)+[Environment]::NewLine))
        return [pscustomobject]@{Ok=$true;Err=''}
    }catch{return [pscustomobject]@{Ok=$false;Err='Unable to save the WebDAV connection'}}
}
function New-WebDavRemote {
    param([string]$Name,[string]$Url,[string]$User,[string]$Password,[string]$ConfigPath)
    Set-WebDavFields $Name $Url $User $Password '' $ConfigPath $true
}
function Test-Remote {
    param([string]$Name, [string]$ConfigPath)
    $a = @('lsd', ($Name + ':'), '--max-depth', '1', '--contimeout', '8s', '--timeout', '12s', '--retries', '1', '--low-level-retries', '1') + (Get-ConfigArgs $ConfigPath)
    $r = Invoke-Rclone -ArgList $a -TimeoutSec 40
    return [pscustomobject]@{ Ok = ($r.Code -eq 0); Err = $r.Err }
}

function Remove-Remote {
    param([string]$Name, [string]$ConfigPath)
    [void](Invoke-Rclone -ArgList (@('config', 'delete', $Name) + (Get-ConfigArgs $ConfigPath)))
}

function Get-RemoteInfo {
    
    param([string]$Name, [string]$ConfigPath)
    $info = @{}
    
    $r = Invoke-Rclone -TimeoutSec 4 -ArgList (@('config', 'dump') + (Get-ConfigArgs $ConfigPath))
    try { $all = $r.Out | ConvertFrom-Json } catch { return $info }
    $node = $all.PSObject.Properties[$Name]
    if ($node) { foreach ($p in $node.Value.PSObject.Properties) { $info[$p.Name] = [string]$p.Value } }
    return $info
}

function Update-WebDavRemote {
    param([string]$Name,[string]$Url,[string]$User,[string]$Password,[string]$ObscuredPass,[string]$ConfigPath)
    Set-WebDavFields $Name $Url $User $Password $ObscuredPass $ConfigPath $false
}
function Get-FriendlyError([string]$err) {
    # Ignore addresses. A port or folder can look like a status code.
    $err = $err -replace 'https?://[^\s"]+', ''
    if ($err -match 'Unable to save') { return (L 'Failed') }
    if ($err -match '\b(401|403)\b|Unauthorized|Forbidden') { return (L 'AuthError') }
    if ($err -match 'valid for |validate certificate for') { return (L 'CertName') }
    if ($err -match 'signed by unknown authority|not trusted') { return (L 'CertTrust') }
    if ($err -match 'x509|certificate') { return (L 'CertError') }
    if ($err -match 'server gave HTTP response to HTTPS client') { return (L 'NotHttps') }
    if ($err -match 'directory not found|\b404\b') { return (L 'PathError') }
    if ($err -match '\b(405|501)\b|stopped after \d+ redirects') { return (L 'DavError') }
    return (L 'ConnectError')
}
function Read-LogTail {
    
    param([string]$Path, [long]$From)
    $fs = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    try {
        $len = $fs.Length
        if ($From -gt $len -or $From -lt 0) { $From = 0 }
        [void]$fs.Seek($From, 'Begin')
        $buf = New-Object byte[] ($len - $From)
        $n = 0; while ($n -lt $buf.Length) { $r = $fs.Read($buf, $n, $buf.Length - $n); if ($r -le 0) { break }; $n += $r }
        return @{ Text = [System.Text.Encoding]::UTF8.GetString($buf, 0, $n); Length = $From + $n }
    }
    finally { $fs.Dispose() }
}

function Test-BenignLogLine([string]$Line) {
    
    return ($Line -match 'symlinks not supported without the --links flag')
}

function Read-LogErrors {
    
    param([string]$Path, [hashtable]$State)
    $none = [pscustomobject]@{ Count = 0; Last = '' }
    if (-not (Test-Path $Path)) { return $none }
    $len = (Get-Item $Path).Length
    if (-not $State.ContainsKey($Path)) { $State[$Path] = $len; return $none }
    $from = [long]$State[$Path]
    if ($len -lt $from) { $from = 0 }
    if ($len -eq $from) { return $none }
    $t = Read-LogTail $Path $from
    $State[$Path] = $t.Length
    $hits = @($t.Text -split "`r?`n" | Where-Object { $_ -match 'ERROR|Failed to copy' -and -not (Test-BenignLogLine $_) })
    $last = ''; if ($hits.Count -gt 0) { $last = $hits[-1] }
    return [pscustomobject]@{ Count = $hits.Count; Last = $last }
}

function Get-RemountDelay([int]$Attempt) {
    
    $s = @(30, 60, 120)
    if ($Attempt -lt $s.Count) { return $s[$Attempt] }
    return 300
}

. (Join-Path $script:Root 'DrivesV2.Core.ps1')
if ($CoreOnly) { return }
. (Join-Path $script:Root 'Locales.ps1')
if($Status){
    $procs=Get-RcloneProcesses
    foreach($drive in Read-DriveConfig){
        $proc=Find-MountProcess $drive.letter $procs | ForEach-Object {$_} | Where-Object {$_.ExecutablePath -eq $script:RcloneExe} | Select-Object -First 1
        $code=if(-not $proc){'Off'}elseif([IO.Directory]::GetLogicalDrives() -contains ($drive.letter+'\')){'Online'}else{'Starting'}
        $drive.letter+' '+(L $code)
    }
    return
}
if($SelfTest){. (Join-Path $script:Root 'DrivesV2.Check.ps1');return}

if($UiCheck){$Preview=$true}
$suffix=if($Preview){"-Preview-$PID"}else{''}
$mutex = New-Object System.Threading.Mutex($false, ('Local\RcloneDrivesUI' + $suffix))
$showSignal = New-Object System.Threading.EventWaitHandle($false, 'AutoReset', ('Local\RcloneDrivesShow' + $suffix))
if (-not $mutex.WaitOne(0)) {
    
    [void]$showSignal.Set()
    exit 0
}

try {
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -Namespace RD -Name Native -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);
[DllImport("shell32.dll")] public static extern int SetCurrentProcessExplicitAppUserModelID([MarshalAs(UnmanagedType.LPWStr)] string id);
'@
[void][RD.Native]::SetProcessDPIAware()

[void][RD.Native]::SetCurrentProcessExplicitAppUserModelID('RcloneDrives.App')
[System.Windows.Forms.Application]::EnableVisualStyles()

$g0 = [System.Drawing.Graphics]::FromHwnd([IntPtr]::Zero)
$script:Scale = $g0.DpiX / 96.0
$g0.Dispose()
function S([int]$n) { return [int][math]::Round($n * $script:Scale) }
function C([string]$hex) { return [System.Drawing.ColorTranslator]::FromHtml($hex) }

$cBg = C '#15171A'; $cSurface = C '#1D2024'; $cRaised = C '#2A2E34'; $cBorder = C '#3A4048'
$cText = C '#F1F4F6'; $cMuted = C '#ABB3BD'; $cSel = C '#293A49'
$cAccent = C '#3166B6'; $cAccentHover = C '#407BCC'
$cGreen = C '#76E4B4'; $cGrey = C '#6B7280'; $cDanger = C '#FF9EAF'

$fontName = 'Segoe UI'
$fontUI = New-Object System.Drawing.Font($fontName, 10)
$fontSmall = New-Object System.Drawing.Font($fontName, 9)
$fontBold = New-Object System.Drawing.Font($fontName, 10, [System.Drawing.FontStyle]::Bold)
$fontTitle = New-Object System.Drawing.Font($fontName, 15, [System.Drawing.FontStyle]::Bold)
$textFlags = [System.Windows.Forms.TextFormatFlags]'Left, VerticalCenter, EndEllipsis, NoPrefix'

$appIcon=[Drawing.Icon]::new((Join-Path $script:Root 'NASHopper.ico'),32,32)
function Set-DarkTitle($f) {
    $v = 1
    try { [void][RD.Native]::DwmSetWindowAttribute($f.Handle, 20, [ref]$v, 4) } catch { }
}

function Set-ButtonStyle($b, [string]$kind) {
    $b.FlatStyle = 'Flat'
    $b.FlatAppearance.BorderSize = 0
    $b.Font = $fontUI
    $b.Height = S 36
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    $b.BackColor = $cRaised; $b.ForeColor = $cText
    $b.FlatAppearance.MouseOverBackColor = $cBorder
    $b.FlatAppearance.MouseDownBackColor = $cSurface
    if ($kind -eq 'primary') {
        $b.BackColor = $cAccent; $b.ForeColor = [System.Drawing.Color]::White; $b.Font = $fontBold
        $b.FlatAppearance.MouseOverBackColor = $cAccentHover
        $b.FlatAppearance.MouseDownBackColor = $cAccentHover
    }
    elseif ($kind -eq 'danger') { $b.ForeColor = $cDanger }
}

function Set-InputStyle($c) {
    $c.BackColor = $cSurface; $c.ForeColor = $cText; $c.Font = $fontUI
}

function Get-FreeLetters {
    
    $used = @((Get-PSDrive -PSProvider FileSystem).Name)
    $used += @(@(Read-DriveConfig) | ForEach-Object { $_.letter.Substring(0, 1) })
    return , @(90..68 | ForEach-Object { [char]$_ } | Where-Object { $used -notcontains "$_" } | ForEach-Object { "$_" + ':' })
}

function Show-AddDialog {
    param($Edit = $null)   
    $state = @{ Drive = $null }

    $isEdit = ($null -ne $Edit)
    $editName = $null; $editSub = ''; $info = @{}
    if ($isEdit) {
        $parts = "$($Edit.remote)" -split ':', 2
        $editName = $parts[0]
        if ($parts.Count -gt 1) { $editSub = $parts[1] }
        $info = Get-RemoteInfo -Name $editName
    }
    
    $wanOrig = [string]$info['url']
    if ($isEdit -and (Get-DriveProp $Edit 'wanUrl')) { $wanOrig = Get-DriveProp $Edit 'wanUrl' }
    
    $editConn = ($isEdit -and $info['type'] -eq 'webdav' -and -not $editSub)

    $strings=@{}
    foreach($key in $script:Words.Keys){$strings[$key]=L $key}
    $mode=if(-not $isEdit){-1}elseif($editConn){0}else{1}
    $area=[Windows.Forms.Screen]::FromControl($form).WorkingArea.Size
    $dlg=[RcloneDrives.DriveEditor]::new($strings,$script:Scale,$appIcon,$mode,$area)
    $dlg.Add_HandleCreated({Set-DarkTitle $this})
    $txtHost=$dlg.Server; $txtPort=$dlg.Port; $txtDavPath=$dlg.Folder
    $txtUser=$dlg.UserName; $txtPass=$dlg.Password; $chkHttps=$dlg.Https
    $txtLan=$dlg.LanUrl; $txtName=$dlg.DriveName; $cbLetter=$dlg.Letter
    $chkNet=$dlg.Network; $chkAuto=$dlg.AutoMount
    $cbRemote=$dlg.Remote; $txtSub=$dlg.Subfolder
    $btnRefresh=$dlg.RefreshList; $btnConfig=$dlg.Configure; $btnOk=$dlg.SaveDrive

    function Show-Msg([string]$m,$field=$null) {
        [void][Windows.Forms.MessageBox]::Show($dlg,$m,$dlg.Text,'OK','Warning')
        if($field){$dlg.FocusInvalid($field)}
    }
    function Get-DialogLanMac {
        
        $lan = $txtLan.Text.Trim()
        if (-not $lan) { return '' }
        $mac = Get-LanMac $lan
        if ($mac) { return $mac }
        if ($isEdit -and $lan -eq (Get-DriveProp $Edit 'lanUrl') -and (Get-DriveProp $Edit 'lanMac')) { return (Get-DriveProp $Edit 'lanMac') }
        Show-Msg (L 'MissingMac')
        return ''
    }
    function Confirm-LanPath([string]$Wan) {
        
        $lan = $txtLan.Text.Trim()
        if (-not $lan -or -not $Wan -or (Get-UrlPath $lan) -ceq (Get-UrlPath $Wan)) { return $true }
        $m = L 'PathWarning'
        return ([System.Windows.Forms.MessageBox]::Show($dlg, $m, $dlg.Text, 'YesNo', 'Warning') -eq 'Yes')
    }

    if($isEdit){[void]$cbLetter.Items.Add([string]$Edit.letter)}
    $cbLetter.Items.AddRange([object[]](Get-FreeLetters))
    if($cbLetter.Items.Count){$cbLetter.SelectedIndex=0}
    $reload = {
        $sel = $cbRemote.SelectedItem
        $cbRemote.Items.Clear()
        $remotes = Get-RemoteNames
        if ($remotes.Count -gt 0) { $cbRemote.Items.AddRange([object[]]$remotes) }
        if ($sel -and $cbRemote.Items.Contains($sel)) { $cbRemote.SelectedItem = $sel }
        elseif ($cbRemote.Items.Count -gt 0) { $cbRemote.SelectedIndex = 0 }
    }
    if(-not $editConn){& $reload}
    $btnRefresh.Add_Click($reload)
    $btnConfig.Add_Click({ $process=[Diagnostics.ProcessStartInfo]::new()
        $process.FileName=$script:RcloneExe
        $process.Arguments='config'
        $process.WorkingDirectory=$script:Root
        $process.UseShellExecute=$false
        $process.EnvironmentVariables.Remove('NAS_HOPPER_GITHUB_TOKEN')
        [void][Diagnostics.Process]::Start($process) })

    if ($isEdit) {
        $txtName.Text = [string]$Edit.name
        $chkAuto.Checked = [bool]$Edit.autoMount
        $chkNet.Checked = [bool]$Edit.networkMode
        $txtLan.Text = [string]$Edit.PSObject.Properties['lanUrl'].Value

        if ($editConn) {
            try {
                $u = [uri]$wanOrig
                $txtHost.Text = $u.Host
                $chkHttps.Checked = ($u.Scheme -eq 'https')
                if (-not $u.IsDefaultPort) { $txtPort.Text = [string]$u.Port }
                $txtDavPath.Text = $u.AbsolutePath
            }
            catch { $txtHost.Text = $wanOrig }
            $txtUser.Text = [string]$info['user']
            $state.Endpoint=@($txtHost.Text,$txtPort.Text,$txtDavPath.Text,$chkHttps.Checked)
        }
        else {
            $cbRemote.SelectedIndex=-1
            if($cbRemote.Items.Contains($editName+':')){$cbRemote.SelectedItem=$editName+':'}
            $txtSub.Text = $editSub
        }
    }

    $btnOk.Add_Click({
            $letter = $cbLetter.SelectedItem
            if($txtLan.Text.Trim() -and -not (Test-ServerUrl $txtLan.Text.Trim())){Show-Msg (L 'BadUrl') $txtLan;return}
            if(($txtLan.Text.Trim() -match '^http://') -or ($dlg.Mode -eq 0 -and (-not $chkHttps.Checked -or $txtHost.Text.Trim() -match '^http://'))){
                if([Windows.Forms.MessageBox]::Show($dlg,(L 'PlainHttp'),$dlg.Text,'YesNo','Warning','Button2') -ne 'Yes'){return}
            }
            if (-not $letter) { Show-Msg (L 'NoLetter') $cbLetter; return }
            $name = $txtName.Text.Trim()
            $remote = $null

            if ($dlg.Mode -eq 0) {
                $h = $txtHost.Text.Trim()
                $user = $txtUser.Text.Trim()
                if (-not $h -or -not $user) { Show-Msg (L 'NeedServer') $(if($h){$txtUser}else{$txtHost}); return }
                if (-not $isEdit -and -not $txtPass.Text) { Show-Msg (L 'NeedPass') $txtPass; return }
                try{
                    $endpoint=Resolve-DavEndpoint $h $txtPort.Text.Trim() $txtDavPath.Text.Trim() $chkHttps.Checked
                    $h=$endpoint.Server;$url=$endpoint.Url
                }catch{
                    $key=$_.Exception.Message
                    if($key -in 'PortConflict','InvalidPort'){Show-Msg (L $key) $txtPort}
                    elseif($key -eq 'FolderConflict'){Show-Msg (L $key) $txtDavPath}
                    else{Show-Msg (L 'BadUrl') $txtHost}
                    return
                }

                # Preserve the exact stored URL if only display or drive settings changed.
                if($editConn -and $txtHost.Text -ceq $state.Endpoint[0] -and $txtPort.Text -ceq $state.Endpoint[1] -and
                   $txtDavPath.Text -ceq $state.Endpoint[2] -and $chkHttps.Checked -eq $state.Endpoint[3]){
                    $url=$wanOrig
                }
                if (-not $name) { $name = $h }
                if(-not (Test-ServerUrl $url)){ Show-Msg (L 'BadUrl') $txtHost;return }
                if (-not (Confirm-LanPath $url)) { return }

                if ($isEdit) {
                    
                    $changed = ($url -cne $wanOrig) -or ($user -cne $info['user']) -or [bool]$txtPass.Text
                    if ($changed) {
                        $btnOk.Enabled = $false; $btnOk.Text = (L 'Test'); $dlg.Cursor = [System.Windows.Forms.Cursors]::WaitCursor; $dlg.Refresh()
                        try {
                            $fail = $null
                            $up = Update-WebDavRemote -Name $editName -Url $url -User $user -Password $txtPass.Text
                            if (-not $up.Ok) { $fail = Get-FriendlyError $up.Err }
                            else {
                                $t = Test-Remote -Name $editName
                                if (-not $t.Ok) { $fail = Get-FriendlyError $t.Err }
                            }
                            if ($fail) { [void](Update-WebDavRemote -Name $editName -Url $info['url'] -User $info['user'] -ObscuredPass $info['pass']) }

}
                        finally {
                            $btnOk.Enabled = $true; $btnOk.Text = $dlg.SaveCaption; $dlg.Cursor = [System.Windows.Forms.Cursors]::Default
                        }
                        if ($fail) { Show-Msg $fail; return }
                    }
                    $txtPass.Text = ''
                    $mac = Get-DialogLanMac
                    $state.Drive = [pscustomobject]@{
                        name = $name; remote = ($editName + ':'); letter = [string]$letter
                        networkMode = [bool]$chkNet.Checked; volname = [string]$Edit.volname
                        cacheMode = [string]$Edit.cacheMode; autoMount = [bool]$chkAuto.Checked; lanUrl = $txtLan.Text.Trim(); wanUrl = $url; lanMac = $mac
                    }
                    $dlg.DialogResult = 'OK'
                    return
                }

                $rname = ($name -replace '[^A-Za-z0-9_\-]', '_').Trim('_')
                if (-not $rname) { $rname = ($h -replace '[^A-Za-z0-9_\-]', '_').Trim('_') }
                if (-not $rname) { $rname = 'remote' }
                if($rname.Length -lt 2 -or $rname.StartsWith('-')){$rname='drive_'+$rname}
                $existing = Get-RemoteNames
                $base = $rname; $n = 2
                while ($existing -contains ($rname + ':')) { $rname = "$base$n"; $n++ }

                $btnOk.Enabled = $false; $btnOk.Text = (L 'Test'); $dlg.Cursor = [System.Windows.Forms.Cursors]::WaitCursor; $dlg.Refresh()
                try {
                    $mk = New-WebDavRemote -Name $rname -Url $url -User $user -Password $txtPass.Text
                    $fail = $null
                    if (-not $mk.Ok) { $fail = Get-FriendlyError $mk.Err }
                    else {
                        $t = Test-Remote -Name $rname
                        if (-not $t.Ok) { Remove-Remote -Name $rname; $fail = Get-FriendlyError $t.Err }
                    }
                }
                finally {
                    $btnOk.Enabled = $true; $btnOk.Text = $dlg.SaveCaption; $dlg.Cursor = [System.Windows.Forms.Cursors]::Default
                }
                if ($fail) { Show-Msg $fail; return }
                $txtPass.Text = ''
                $remote = $rname + ':'
                $wanUrl = $url
            }
            else {
                if (-not $cbRemote.SelectedItem) { Show-Msg (L 'PickRemote') $cbRemote; return }
                $remote = [string]$cbRemote.SelectedItem
                $sub = $txtSub.Text.Trim().Trim('/').Trim('\')
                if ($sub) { $remote = $remote + $sub }
                if (-not $name) { $name = $remote }
                $wanUrl = ''
                if ($isEdit -and ($remote -split ':',2)[0] -eq $editName) { $wanUrl = Get-DriveProp $Edit 'wanUrl' }
                if (-not $wanUrl -and $txtLan.Text.Trim()) {
                    $ri = Get-RemoteInfo -Name (Get-RemoteName ([pscustomobject]@{ remote = $remote }))
                    if ($ri['url'] -ne $txtLan.Text.Trim()) { $wanUrl = [string]$ri['url'] }
                }
                if (-not (Confirm-LanPath $wanUrl)) { return }
            }

            $vol = ''; $cache = 'writes'
            if ($isEdit) { $vol = [string]$Edit.volname; if ($Edit.cacheMode) { $cache = [string]$Edit.cacheMode } }
            $mac = Get-DialogLanMac
            $state.Drive = [pscustomobject]@{
                name        = $name
                remote      = $remote
                letter      = [string]$letter
                networkMode = [bool]$chkNet.Checked
                volname     = $vol
                cacheMode   = $cache
                autoMount   = [bool]$chkAuto.Checked
                lanUrl      = $txtLan.Text.Trim()
                wanUrl      = $wanUrl
                lanMac      = $mac
            }
            $dlg.DialogResult = 'OK'
        })

    try{[void]$dlg.ShowDialog($form)}finally{$txtPass.Clear();$dlg.Dispose()}

    return $state.Drive
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'NAS Hopper'
$form.AutoScaleMode = 'None'
$form.ClientSize = New-Object System.Drawing.Size((S 1020), (S 580))
$form.MinimumSize = New-Object System.Drawing.Size((S 955), (S 515))
$form.StartPosition = 'CenterScreen'
$form.BackColor = $cBg; $form.ForeColor = $cText; $form.Font = $fontUI; $form.Icon = $appIcon
# Give the GUI its own taskbar command, even when Windows PowerShell is the host.
Add-Type -Path (Join-Path $script:Root 'RcloneTaskbar.dll')
$applyTaskbarIdentity = {
    param($win)
    try {
        [RcloneDrives.TaskbarIdentity]::Configure($win.Handle, $script:Root, $win.Text)
    } catch {
        Add-Content -LiteralPath (Join-Path $script:Root 'taskbar-error.log') -Value ("{0:s} {1}" -f (Get-Date), $_.Exception.Message) -Encoding UTF8 -ErrorAction SilentlyContinue
    }
}
$form.Add_HandleCreated({
    Set-DarkTitle $this
    & $applyTaskbarIdentity $this
})
if ($form.IsHandleCreated) { & $applyTaskbarIdentity $form }
$form.Add_FormClosed({
    if ($this.IsHandleCreated) { try { [RcloneDrives.TaskbarIdentity]::Clear($this.Handle) } catch { } }
})

. (Join-Path $script:Root 'DrivesV2.Ui.ps1')
if(-not $Preview){
[System.Windows.Forms.Application]::Run($form)
}
}
catch {
    if($Preview){throw}
    $msg=$_.Exception.GetType().Name+' '+$_.InvocationInfo.ScriptName+' '+$_.InvocationInfo.ScriptLineNumber
    try{Add-Content -LiteralPath (Join-Path $script:Root 'startup.log') -Value ((Get-Date -Format s)+' '+$msg)}catch{}
    [void][Windows.Forms.MessageBox]::Show(((L 'Failed')+[Environment]::NewLine+$msg),'NAS Hopper','OK','Error')
}
foreach ($t in @($timer, $showTimer, $netTimer)) { if ($t) { $t.Stop() } }
if ($tray) { $tray.Visible = $false; $tray.Dispose() }
if($bus){$bus.Stop=$true}
if($engine){
    if($async.AsyncWaitHandle.WaitOne(6000)){try{$null=$engine.EndInvoke($async)}catch{};$engine.Dispose()}
}
$mutex.ReleaseMutex()
$mutex.Dispose()
$showSignal.Dispose()
