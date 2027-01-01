$script:Words=@{}
$script:Language=0
$script:PrefPath=Join-Path $script:Root 'preferences.json'
$script:Prefs=@{Language=0;TrayHint=$false;LastCheck='';Check=$false}
try{
    $p=[IO.File]::ReadAllText($script:PrefPath)|ConvertFrom-Json
    if($p.Language -in 0,1,2){$script:Language=$script:Prefs.Language=[int]$p.Language}
    if($p.Check -is [bool]){$script:Prefs.Check=$p.Check}
    $script:Prefs.TrayHint=[bool]$p.TrayHint
    $script:Prefs.LastCheck=[string]$p.LastCheck
}catch{}
function Save-Preferences{
    $script:Prefs.Language=$script:Language
    [RcloneDrives.V2]::Save($script:PrefPath,[Text.Encoding]::UTF8.GetBytes(($script:Prefs|ConvertTo-Json)))
}
function L([string]$Key){
    if(-not $script:Words.ContainsKey($Key)){return $Key}
    return $script:Words[$Key][$script:Language]
}
$dict=@'
SetupLinks|Some shortcuts could not be created. Open the app directly and check sign-in in Settings.|未能建立部分捷徑。請直接開啟程式，在設定檢查登入啟動選項。|部分快捷方式未能创建。请直接打开应用，在设置中检查登录启动选项。
SetupTitle|Install NAS Hopper|安裝 NAS Hopper|安装 NAS Hopper
SetupWhere|For this Windows user, in|只為目前的 Windows 使用者安裝，位置：|仅为当前 Windows 用户安装，位置：
SetupReady|Ready|已準備好|已就绪
SetupGet|Will be downloaded with WinGet|將會用 WinGet 下載|将通过 WinGet 下载
SetupBrowse|Use my own rclone.exe…|改用我已有的 rclone.exe…|改用我已有的 rclone.exe…
SetupDaily|Check GitHub for updates daily|每天向 GitHub 檢查更新|每天向 GitHub 检查更新
SetupDailyNote|GitHub receives your IP address. No drive settings are sent. You can change both options later in Settings.|GitHub 會收到你的 IP 位址，但不會收到磁碟機設定。以上兩項日後都可在設定更改。|GitHub 会收到你的 IP 地址，但不会收到驱动器设置。以上两项日后均可在设置中更改。
SetupTerms|Selecting Install downloads the missing items and accepts their licenses.|按「安裝」即會下載所欠項目，並接受其授權條款。|点击“安装”即会下载缺少的项目，并接受其许可条款。
SetupAdmin|Windows will ask for administrator approval to install the WinFsp driver.|安裝 WinFsp 驅動程式時，Windows 會要求管理員批准。|安装 WinFsp 驱动程序时，Windows 会要求管理员批准。
SetupPrivacy|Settings and logs stay on this PC. NAS Hopper has no usage tracking.|設定和記錄保存在本機。NAS Hopper 不會追蹤使用情況。|设置和日志保存在本机。NAS Hopper 不会跟踪使用情况。
SetupPolicy|Privacy policy|私隱政策|隐私政策
SetupLicense|license|授權條款|许可条款
SetupGo|Install|安裝|安装
SetupFsp|Installing WinFsp. Choose Yes if Windows asks for permission. If you see no prompt, check the taskbar.|正在安裝 WinFsp。Windows 要求批准時請選「是」。如未見到提示，請查看工作列。|正在安装 WinFsp。Windows 请求批准时请选“是”。如未看到提示，请查看任务栏。
SetupRclone|Downloading rclone…|正在下載 rclone…|正在下载 rclone…
SetupVerify|Checking the app…|正在檢查程式…|正在检查程序…
SetupCopy|Copying files…|正在複製檔案…|正在复制文件…
SetupNeedFsp|WinFsp is not ready. Allow the Windows prompt, or restart Windows if it asked you to, then select Install again.|WinFsp 尚未準備好。請批准 Windows 提示；如 Windows 要求重新啟動，請先重新啟動，再按「安裝」。|WinFsp 尚未就绪。请批准 Windows 提示；如 Windows 要求重启，请先重启，再点击“安装”。
SetupNeedRclone|Could not download rclone. Check your connection and select Install again, or use your own rclone.exe.|未能下載 rclone。請檢查網絡後再按「安裝」，或改用你已有的 rclone.exe。|未能下载 rclone。请检查网络后再点击“安装”，或改用你已有的 rclone.exe。
SetupNoWinget|WinGet is not available on this PC. Install the missing items from winfsp.dev and rclone.org, then select Install again.|這部電腦沒有 WinGet。請到 winfsp.dev 及 rclone.org 安裝所欠項目，再按「安裝」。|此电脑没有 WinGet。请到 winfsp.dev 和 rclone.org 安装缺少的项目，再点击“安装”。
SetupBadRclone|Choose the official rclone.exe for Windows x64, version 1.71 or later.|請選擇官方的 Windows x64 版 rclone.exe，版本須為 1.71 或以上。|请选择官方的 Windows x64 版 rclone.exe，版本须为 1.71 或更高。
SetupBadApp|The app did not pass its checks. Download a fresh installer.|程式未能通過檢查，請重新下載安裝檔。|程序未通过检查，请重新下载安装包。
UpdateRestored|The new version failed startup checks. The previous version was restored.|新版未能通過啟動檢查，已還原上一個版本。|新版未通过启动检查，已恢复上一个版本。
SettingsChanged|Local settings changed during import. Review them and try again.|匯入期間本機設定有變，請檢查後再試。|导入期间本机设置发生变化，请检查后重试。
BackupProgress|Processing encrypted settings…|正在處理加密設定…|正在处理加密设置…
RepairPrompt|The current connection settings are incomplete or unsupported. Keep an encrypted recovery copy for manual repair and replace them with this backup? The recovery copy cannot be imported directly.|現有連線設定不完整或不受支援。要保留加密副本供手動修復，並改用這份備份嗎？修復副本不能直接匯入。|当前连接设置不完整或不受支持。是否保留加密副本供手动修复，并替换为此备份？修复副本不能直接导入。
Repaired|Settings restored. The previous configuration is encrypted with the same password for manual repair at|設定已還原。舊設定已用相同密碼加密，供手動修復，存放於|设置已恢复。原配置已用相同密码加密，供手动修复，保存在
PortConflict|The address and Port specify different ports. Clear one or make them match.|網址同連接埠欄位不一致。請清空其中一項或輸入相同的連接埠。|地址和端口字段不一致。请清空其中一项或输入相同端口。
FolderConflict|The address and Folder specify different paths. Use the same path or leave Folder empty.|網址與資料夾路徑不一致。請輸入相同路徑，或清空資料夾欄位。|地址与文件夹路径不一致。请输入相同路径，或清空文件夹字段。
LastMinute|Last 60 s|過去 60 秒|过去 60 秒
SpeedHistory|Upload and download speeds over the last minute|過去一分鐘的上下載速度|过去一分钟的上传和下载速度
HintNetwork|Check the network or VPN, then select Refresh.|請檢查網絡或 VPN，再按「重新整理」。|请检查网络或 VPN，然后点击刷新。
HintStats|Check the log. Safe eject needs live statistics.|請查看記錄。取得即時統計後才能安全退出。|请查看日志。获取实时统计后才能安全弹出。
HintLetter|Select Edit and choose an unused drive letter.|請編輯磁碟機，改用未佔用的代號。|请编辑驱动器，改用空闲盘符。
HintCache|Check local space and the log. Keep the drive mounted.|請檢查本機空間及記錄，並保持磁碟機連線。|请检查本机空间和日志，保持驱动器连接。
HintUnknown|Cannot verify pending writes. Check the cache and log.|無法確認待寫入的檔案，請檢查快取及記錄。|无法确认待写入的文件，请检查缓存和日志。
HintStall|Check WinFsp and the drive log.|請檢查 WinFsp 及磁碟機記錄。|请检查 WinFsp 和驱动器日志。
HintRclone|Replace rclone.exe with version 1.71 or later. See the guide.|請將 rclone.exe 換成 1.71 或以上版本，詳見指南。|请将 rclone.exe 更换为 1.71 或更高版本，详见指南。
HintRetry|Retry scheduled. Select Connect to try now.|將會自動重試。按「連線」可立即再試。|将自动重试。点击连接可立即重试。
ETA|ETA|預計剩餘|预计剩余
LangName|Language|語言|语言
EditDav|WebDAV connection|WebDAV 連線|WebDAV 连接
TrayHint|Drives stay connected. Right-click the tray icon to quit the manager.|磁碟機保持連線。要結束管理員，請右鍵按系統匣圖示。|驱动器保持连接。右键单击系统托盘图标可退出管理器。
CloseHint|Close to tray|收起至系統匣|最小化到系统托盘
DuplicateRemote|Choose a separate rclone remote for each drive to avoid sharing the write cache.|每個磁碟機須用獨立的 rclone 遠端，避免共用寫入快取。|每个驱动器均须使用独立的 rclone 远程连接，避免共享写入缓存。
Subtitle|Network Drive Manager|網絡磁碟機管理員|网络驱动器管理器
Drives|Drives|磁碟機|驱动器
Status|Status|狀態|状态
Route|Connection|連線|连接
Latency|Latency|延遲|延迟
Free|Free space|可用空間|可用空间
AtLogin|At sign-in|登入時|登录时
Yes|Auto|自動|自动
No|Manual|手動|手动
Off|Disconnected|未連線|未连接
Online|Connected|已連線|已连接
Starting|Connecting|連線中|连接中
NoStats|Stats unavailable|暫無統計|统计不可用
Stalled|Mount stalled|掛載逾時|挂载超时
Unreachable|Unreachable|無法連線|无法连接
CacheError|Cache error|快取異常|缓存错误
Stopping|Ejecting|退出中|正在弹出
Restarting|Reconnecting|重新連線中|正在重新连接
Switching|Switching|切換中|正在切换
Waiting|Finishing writes|等候寫入完成|等待写入完成
Retry|Retry in|重試倒數|重试倒计时
RcloneOld|rclone is too old|rclone 版本過舊|rclone 版本过旧
Occupied|Letter in use|代號已佔用|盘符已占用
Error|Check settings|檢查設定|检查设置
LogWarning|A drive reported an error. See the log for details.|磁碟機報錯，請查看記錄。|驱动器报告错误，请查看日志。
RetryNote|Connection failed. Retrying automatically.|未能連線，將自動重試。|连接失败，将自动重试。
Limited|Low cache space. Free up local storage to mount drives.|快取空間不足，請釋放本機空間後再掛載。|缓存空间不足，请释放本机空间后再挂载。
CacheFree|Local space free|本機可用空間|本机可用空间
Refresh|Refresh|重新整理|刷新
Add|+  Add drive|＋ 新增磁碟機|＋ 添加驱动器
Open|Open|開啟|打开
Start|Connect|連線|连接
Stop|Safe eject|安全退出|安全弹出
Restart|Reconnect|重新連線|重新连接
Edit|Edit|編輯|编辑
Remove|Remove|移除|移除
Logs|View log|查看記錄|查看日志
CancelOp|Cancel eject|取消退出|取消弹出
More|Settings|設定|设置
Export|Export settings…|匯出設定…|导出设置…
Import|Import settings…|匯入設定…|导入设置…
Updates|Check for updates|檢查更新|检查更新
Checking|Checking…|檢查中…|正在检查…
Available|Update available|有新版本|有可用更新
Current|You have the latest version.|已是最新版本。|已是最新版本。
NoRelease|No public release is available yet. Try again later.|暫時未有公開版本，請稍後再試。|暂时没有公开版本，请稍后再试。
UpdateFailed|Could not verify the update. Your files are unchanged.|無法驗證更新，原有檔案已保留。|无法验证更新，原有文件已保留。
Daily|Check daily for updates|每天自動檢查更新|每天自动检查更新
Install|Download, verify and install this version? The manager will restart. Drives stay mounted.|下載、驗證並安裝此版本？管理員會重新啟動，磁碟機會保持連線。|下载、验证并安装此版本？管理器将重新启动，驱动器保持连接。
Installing|Preparing update…|準備更新中…|正在准备更新…
Exit|Quit NAS Hopper|結束 NAS Hopper|退出 NAS Hopper
KeepMounted|Drives stay connected|磁碟機會保持連線|驱动器将保持连接
Startup|Start at Windows sign-in|登入 Windows 時自動啟動|登录 Windows 时自动启动
StartupBlocked|Windows disabled this shortcut. Enable NAS Hopper under Settings → Apps → Startup, then reopen this menu.|Windows 已停用此捷徑。請到 Windows 設定 → 應用程式 → 啟動，啟用 NAS Hopper 後再開啟此選單。|Windows 已禁用此快捷方式。请到 Windows 设置 → 应用 → 启动，启用 NAS Hopper 后重新打开菜单。
StartupFailed|Could not change the sign-in shortcut. Check your Startup folder for conflicting shortcuts or missing permissions.|無法更改登入捷徑，請檢查啟動資料夾是否有重複捷徑或權限限制。|无法更改登录快捷方式，请检查启动文件夹是否有重复快捷方式或权限限制。
StartupUnknown|Startup unavailable|無法讀取啟動設定|无法读取启动设置
Show|Show NAS Hopper|顯示 NAS Hopper|显示 NAS Hopper
StartAll|Connect all|全部連線|全部连接
StopAll|Safely eject all|全部安全退出|全部安全弹出
Activity|Live activity|即時活動|实时活动
Upload|Upload|上載|上传
Download|Download|下載|下载
Queued|Pending|待寫入|待写入
Cache|Cache|快取|缓存
Idle|No transfers|暫無傳輸|暂无传输
Active|Transferring|傳輸中|传输中
Local|Local|內網|内网
Remote|Remote|外網|外网
Direct|Direct|直連|直连
Empty|Add your first drive to get started.|新增第一個磁碟機開始使用。|添加第一个驱动器以开始使用。
Loading|Reading drives…|讀取磁碟機中…|正在读取驱动器…
Failed|Could not complete this action. Check your settings and try again.|無法完成操作，請檢查設定後再試。|无法完成操作，请检查设置后重试。
Busy|Please wait for all writes to finish and safely eject the affected drives first.|請先等候寫入完成，再安全退出相關磁碟機。|请先等待写入完成，再安全弹出相关驱动器。
WorkerError|Drive status unavailable. Refresh to retry.|未能取得狀態，請重新整理。|无法获取状态，请刷新。
NoLog|No log yet for this drive.|此磁碟機暫無記錄。|该驱动器暂无日志。
RemoveAsk|Remove this drive from the list? Files and the rclone connection will be kept.|從清單移除此磁碟機？將保留檔案及 rclone 連線設定。|从列表移除此驱动器？将保留文件和 rclone 连接设置。
Backup|Encrypted settings|加密設定|加密设置
PassInfo|Includes drive details and rclone credentials. Use a unique password of at least 10 characters. Keep it safe.|包含磁碟機設定及 rclone 登入資料。請使用最少 10 個字元的獨有密碼並妥善保管。|包含驱动器设置和 rclone 登录信息。请使用至少 10 个字符的独立密码并妥善保管。
PassRead|Only open a backup you trust. Enter its password to preview the drives.|只應開啟可信的備份。輸入密碼預覽磁碟機。|仅打开可信的备份。输入密码预览驱动器。
ConfirmPass|Confirm password|確認密碼|确认密码
PassInvalid|Use at least 10 characters and make sure both passwords match.|密碼至少需要 10 個字元，兩次輸入必須相同。|密码至少需要 10 个字符，两次输入必须相同。
Saved|Encrypted backup saved.|已儲存加密備份。|已保存加密备份。
Replaced|Settings restored. Your previous settings were backed up with the same password in|設定已還原。原有設定已用相同密碼備份至|设置已恢复。原设置已用相同密码备份至
Replace|Replace all drive and connection settings with these drives? Drives set to auto-connect will mount now.|以以下磁碟機取代全部磁碟機及連線設定？已設自動連線的磁碟機會立即掛載。|使用以下驱动器替换所有驱动器和连接设置？已设自动连接的驱动器会立即挂载。
BadBackup|Cannot restore. Check the password, backup and permissions.|未能還原，請檢查密碼、備份及權限。|无法恢复，请检查密码、备份和权限。
ConnectionGroup|Connection|連線資料|连接信息
DriveGroup|Drive settings|磁碟設定|驱动器设置
DriveName|Drive name|磁碟名稱|驱动器名称
DriveLetter|Drive letter|磁碟代號|盘符
RemoteDefaultName|Use remote name|預設使用遠端名稱|默认使用远程名称
OptionalName|Use server name|預設使用伺服器名稱|默认使用服务器名称
OptionalLAN|LAN URL (optional)|內網位址（選填）|局域网地址（可选）
SignInToggle|Auto-connect|自動掛載|自动挂载
SignInNote|Connect at Windows sign-in|登入 Windows 時連線|登录 Windows 时连接
NetworkToggle|Network drive mode|網絡磁碟機模式|网络驱动器模式
NetworkNote|Recommended for NAS drives|建議 NAS 連線使用|建议 NAS 连接使用
PasswordKeep|Leave blank to keep|留空保留原密碼|留空保留原密码
ChooseRemote|Select a remote|選擇遠端|选择远程连接
RemoteTab|rclone remote|rclone 遠端|rclone 远程
Selected|Selected|已選取|已选中
SaveChanges|Save changes|儲存變更|保存更改
AddConnect|Add and connect|新增並連線|添加并连接
NewTitle|Add drive|新增磁碟機|添加驱动器
EditTitle|Edit drive|編輯磁碟機|编辑驱动器
MissingMac|Could not identify the LAN device. Save again on the local network to enable LAN switching.|未能核對內網裝置，返到該網絡後重新儲存一次。|无法核对局域网设备，请回到局域网重新保存。
PathWarning|LAN and remote paths differ. The shared cache could upload files to the wrong folder. Save anyway?|內外網路徑不同，共用快取可能會將檔案上載到錯誤位置。仍要儲存？|内外网路径不同，共享缓存可能将文件上传到错误位置。仍要保存？
Connection|Connection|連線方式|连接方式
NewDav|New WebDAV connection (NAS or cloud)|新增 WebDAV 連線（NAS／雲端硬碟）|新建 WebDAV 连接（NAS 或云盘）
Existing|Use an existing rclone remote|使用現有的 rclone 遠端|使用已有的 rclone 远程连接
HostName|Server address|伺服器位址|服务器地址
Port|Port|連接埠|端口
PortHint|Leave blank for 443 or 80|留空即使用預設（443／80）|留空使用默认值（443 或 80）
Path|Folder path|資料夾路徑|文件夹路径
User|Username|帳號|账号
Password|Password|密碼|密码
RemoteName|Remote|遠端|远程连接
Subpath|Subfolder|子路徑|子路径
Advanced|Advanced rclone config…|進階：開啟 rclone config…|高级 rclone 配置…
LAN|LAN URL|內網位址|局域网地址
LanHint|Use the same folder as the external address.|路徑須與外網位址指向同一個資料夾。|路径须与外网地址指向同一个文件夹。
Letter|Drive letter|磁碟機|驱动器
Name|Name|名稱|名称
Auto|Connect at sign-in|登入時自動掛載|登录时自动挂载
Network|Network drive mode (recommended)|網絡磁碟機模式（建議保留）|网络驱动器模式（建议保留）
Save|Save|確定|确定
Cancel|Cancel|取消|取消
Keep|Keep if blank|留空即不更改|留空不更改
NoLetter|No drive letters available.|沒有可用的磁碟機代號。|没有可用的盘符。
NeedServer|Enter a server and username.|請輸入位址及帳號。|请输入地址和账号。
NeedPass|Enter your password.|請輸入密碼。|请输入密码。
InvalidPort|Enter a port from 1 to 65535.|連接埠必須是 1 至 65535 的數字。|端口必须是 1 到 65535 的数字。
Test|Testing…|連線測試中…|正在测试连接…
PickRemote|Select a remote first.|請先選擇遠端。|请先选择远程连接。
AuthError|Check your username, password and WebDAV permissions.|帳號或密碼不正確，或該帳號沒有 WebDAV 權限。|请检查账号、密码和 WebDAV 权限。
CertError|HTTPS certificate verification failed. Check the server and port.|伺服器的 HTTPS 證書驗證失敗。請確認位址及連接埠正確（連到另一部裝置亦會出現此錯誤）。|HTTPS 证书验证失败，请检查地址和端口。
CertTrust|Windows does not trust this server's certificate. See Certificates in the guide.|Windows 不信任此伺服器的證書。處理方法請參閱指南「Certificates」一節。|Windows 不信任此服务器的证书。处理方法请参阅指南“Certificates”一节。
CertName|The certificate is for a different address. Use an address named in the certificate.|證書不屬於此位址，請改用證書上列明的位址。|证书不属于此地址，请改用证书上列出的地址。
PathError|The server has no WebDAV folder at this path. Check the folder path and port.|伺服器上找不到此 WebDAV 資料夾，請檢查資料夾路徑及連接埠。|服务器上找不到此 WebDAV 文件夹，请检查文件夹路径和端口。
DavError|The server answered, but not as WebDAV. Check the port and that WebDAV is turned on.|伺服器有回應，但不是 WebDAV。請檢查連接埠，並確認已開啟 WebDAV 服務。|服务器有响应，但不是 WebDAV。请检查端口，并确认已开启 WebDAV 服务。
ConnectError|Cannot connect. Check the address, port and network.|連不上伺服器，請檢查位址、連接埠及網絡。|无法连接，请检查地址、端口和网络。
NotHttps|This port does not support HTTPS. Check the port.|此連接埠不是 HTTPS，請取消勾選 HTTPS 或改用正確的連接埠。|此端口不支持 HTTPS，请检查端口。
BadUrl|Use a valid HTTP or HTTPS address without embedded credentials.|請使用有效的 HTTP 或 HTTPS 網址，網址不可包含帳號或密碼。|请使用有效的 HTTP 或 HTTPS 地址，地址不可包含账号或密码。
PlainHttp|HTTP sends credentials and files without transport encryption. Continue?|HTTP 傳送帳號密碼及檔案時不會加密。仍要繼續？|HTTP 传输账号密码和文件时不会加密。仍要继续？
'@
foreach($line in $dict -split '\r?\n'){
    if(-not $line){continue}
    $cells=$line.Split('|')
    if($cells.Count -ne 4 -or $script:Words.ContainsKey($cells[0])){throw ('Invalid language row '+$cells[0])}
    $script:Words[$cells[0]]=$cells[1..3]
}






