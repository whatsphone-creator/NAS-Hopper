# Temporary. Clicks through the real setup EXE on a disposable CI runner.
$ErrorActionPreference='Stop'
function Emit($f){"IMG $([IO.Path]::GetFileName($f))";$b=[Convert]::ToBase64String([IO.File]::ReadAllBytes($f));for($i=0;$i -lt $b.Length;$i+=4000){'B64 '+$b.Substring($i,[math]::Min(4000,$b.Length-$i))}}
trap{Get-ChildItem $out\*.jpg|%{Emit $_.FullName};break}
Get-ChildItem "$env:RUNNER_TEMP\setup-window\*.png"|%{Emit $_.FullName}
$out=(New-Item -ItemType Directory -Force "$env:RUNNER_TEMP\e2e").FullName
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,System.Windows.Forms,System.Drawing
function Shot($n){$b=[Windows.Forms.SystemInformation]::VirtualScreen;$p=[Drawing.Bitmap]::new($b.Width,$b.Height);$g=[Drawing.Graphics]::FromImage($p);$g.CopyFromScreen($b.Location,[Drawing.Point]::Empty,$b.Size);$p.Save("$out\$n.jpg",[Drawing.Imaging.ImageFormat]::Jpeg);$g.Dispose();$p.Dispose()}
$wg="$env:LOCALAPPDATA\Microsoft\WindowsApps\winget.exe"
"winget present: $([IO.File]::Exists($wg))"; if([IO.File]::Exists($wg)){& $wg --version}
"before: fsp=$([bool](Get-Service WinFsp.Launcher -EA SilentlyContinue)) admin=$(([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole('Administrators'))"
$exe=(Get-ChildItem dist\*-setup-x64.exe).FullName
$p=Start-Process $exe -PassThru; $null=$p.Handle
$ae=[Windows.Automation.AutomationElement]
function Top($name){$ae::RootElement.FindFirst('Children',[Windows.Automation.PropertyCondition]::new($ae::NameProperty,$name))}
$title='NAS Hopper   '+(Get-Content version.txt -Raw).Trim()
$w=$null;foreach($i in 1..60){$w=Top $title;if($w){break};Start-Sleep 1}
if(-not $w){Shot nowindow;throw 'no setup window'}
Shot 1-open
$clicks=0
function Dump{$w.FindAll('Descendants',[Windows.Automation.Condition]::TrueCondition)|%{$_.Current.Name}|?{$_}}
Dump
Rename-Item $wg winget.off
Start-Sleep 1;[Windows.Forms.SendKeys]::SendWait('{ENTER}');Start-Sleep 3;Shot 1b-nowinget
"no winget:";Dump|Select-Object -Last 3
Rename-Item "$env:LOCALAPPDATA\Microsoft\WindowsApps\winget.off" winget.exe
[Windows.Forms.SendKeys]::SendWait('{ENTER}');$clicks++
$t=[Diagnostics.Stopwatch]::StartNew();$n=0
while(-not $p.WaitForExit(5000)){
    "--- $([int]$t.Elapsed.TotalSeconds)s";try{Dump|Select-Object -Last 8}catch{'(window gone)'}
    if($n -lt 6){$n++;Shot "2-busy-$n"}
    if($t.Elapsed.TotalSeconds -gt 300){Shot timeout;throw 'setup timed out'}
}
"exit $($p.ExitCode) after $clicks click"
$d="$env:LOCALAPPDATA\NAS Hopper"
Get-ChildItem $d | Select Name,Length | Out-String
Get-Content "$d\preferences.json"
Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Links","$env:LOCALAPPDATA\Microsoft\WinGet\Packages","$env:ProgramFiles\WinGet" -Recurse -EA SilentlyContinue|%{$_.FullName}
foreach($f in 'Programs','DesktopDirectory','Startup'){"$f link: "+(Test-Path (Join-Path ([Environment]::GetFolderPath($f)) 'NAS Hopper.lnk'))}
$m=$null;foreach($i in 1..30){$m=Top 'NAS Hopper';if($m){break};Start-Sleep 1}
Start-Sleep 3;Shot 3-app
if(-not $m){throw 'app did not open'}
'PASS one click from setup window to running app'
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'"|?{$_.CommandLine -like '*NAS Hopper*'}|%{Stop-Process -Id $_.ProcessId -Force}

$link="$env:LOCALAPPDATA\Microsoft\WinGet\Links\rclone.exe","$env:ProgramFiles\WinGet\Links\rclone.exe"|?{Test-Path $_}
"links: $link"; $link|%{Remove-Item $_ -Force}
"without link:"; .\Install.ps1 -CheckOnly | Out-String
Get-ChildItem $out\*.jpg|%{Emit $_.FullName}
