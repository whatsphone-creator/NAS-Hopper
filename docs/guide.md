# NAS Hopper guide

[Home](../README.md) · [Install](#install-on-windows) · [Connect](#first-connection) · [Backups](#move-settings) · [Updates](#updates) · [Uninstall](#uninstall) · [Development](#development)

## Install on Windows

NAS Hopper 1.0.0 supports **Windows 10 and 11 x64** on Intel or AMD processors. Check **Settings → System → About → System type** in Windows. There is no 32-bit x86 or native ARM64 package.

### Choose one of the two installers

- **Setup EXE** includes the prebuilt app. Run it to start guided setup.
- **Setup ZIP** contains the same prebuilt app and setup scripts. Extract the whole archive into one folder and run **Setup.cmd**. Leave the files together.

Both paths install for your Windows account. Windows PowerShell 5.1 and .NET Framework 4.8 are required. The installers are unsigned. Check the [download hashes](checksums.md) before running either one. Respect your organization's application and script policies. If Windows blocks a file, verify the source and consult your administrator.

Setup uses one window. It shows what is already installed, what WinGet will download and two options: **Start at Windows sign-in** (on) and **Check GitHub for updates daily** (off). Select **Install** once. This accepts the licenses linked in the window for the missing items. NAS Hopper opens when setup finishes. To use your own official Windows x64 copy of rclone, select **Use my own rclone.exe…** first.

Setup cannot remove the prompts that belong to Windows. SmartScreen may warn about the unsigned installer, and installing the WinFsp driver requires administrator approval and sometimes a restart. Neither third-party binary is included in these downloads. If WinGet is unavailable, install [WinFsp](https://winfsp.dev/rel/) and [rclone](https://rclone.org/downloads/) manually, then select **Install** again.

Existing users should keep their current installation. Use **Settings → Check for updates** when a compatible GitHub Release is available. The setup downloads are intended for new installations.

## Install from source

Use Windows 10 or 11 x64 with Windows PowerShell 5.1 and .NET Framework 4.8. NAS Hopper needs rclone 1.71 or later and is tested with 1.75.1. Neither rclone nor WinFsp is bundled.

For a new installation, extract the trusted source archive, review the scripts and double-click **Setup.cmd**. The installer checks for an existing installation and looks for rclone in the source folder, Program Files and the WinGet link and package folders. It can use an existing official x64 executable. Check the displayed path before proceeding. File metadata and architecture checks cannot verify the publisher.

When you select Install, the installer requests missing [WinFsp](https://github.com/microsoft/winget-pkgs/tree/master/manifests/w/WinFsp/WinFsp) and [rclone](https://github.com/microsoft/winget-pkgs/tree/master/manifests/r/Rclone/Rclone) packages from the [WinGet community source](https://learn.microsoft.com/en-us/windows/package-manager/winget/install). It accepts their licenses on your behalf, so review the links in the setup window first. Approve the Windows administrator prompt for WinFsp. If Windows asks for a restart, run Setup again afterwards. Guided setup uses the Windows display language when supported. Switch languages in the app at any time.

### Manual installation from source

Install [WinFsp](https://winfsp.dev/rel/) and extract the official [rclone Windows x64 build](https://rclone.org/downloads/).

Clone the repository or extract a trusted source archive. Inspect the scripts before running them. For a downloaded archive, verify the source first, then use Properties → Unblock on the trusted ZIP before extraction if Windows marks it as downloaded. Follow your organization's PowerShell execution policy. Open a normal Windows PowerShell session in this folder. Replace the example path with the location of rclone.exe.

```powershell
.\Install.ps1 -CheckOnly -RclonePath 'C:\Tools\rclone.exe'
.\Install.ps1 -RclonePath 'C:\Tools\rclone.exe'
```

The first command is an optional read-only prerequisite check. The second installs the manager. For the guided flow without automatic sign-in, run `.\Install.ps1 -Guided -NoStartup`.

The installer builds the app locally, runs offline checks and installs a private copy in the current user's LocalAppData folder. It starts with a separate, empty rclone.conf. Use Import settings or set up your remotes in this installation. It adds Start menu, desktop and sign-in shortcuts. Pass `-NoStartup` to skip the sign-in shortcut. You can change this later in **Settings → Start at Windows sign-in**. Do not run a second installation alongside an older RcloneDrives instance. Existing installations should use in-app updates.

## First connection

![Add a WebDAV drive or select an existing rclone remote](add-drive.png)

1. Open NAS Hopper and select your language. English, Traditional Chinese and Simplified Chinese are available.
2. Choose **Add drive** and enter the WebDAV server, port, folder, username and password. You can paste a full URL such as `https://nas.example.com:5006/Photos` into Server. Keep the separate port and folder fields empty or consistent with the URL. Prefer HTTPS. For other providers, choose an existing remote or open the advanced rclone configuration tool and refresh the list.
3. Choose a free letter from D through Z. Enable **Auto-connect** for drives you want automatically. Choose **Add and connect** to test the WebDAV connection and mount the drive.
4. Double-click a connected drive or press Enter to open it. The activity panel shows current transfers, upload queue and cache usage. Speeds, transfer estimates and free space depend on backend support. Latency measures TCP connection time.
5. Select **Safe eject** before editing or removing a drive. Close files first. When editing a WebDAV connection, leave the password blank to keep the original one. Removing a drive keeps its remote and files. Closing the window keeps the manager running in the tray. Use the tray to open a drive, reconnect, eject all or exit the manager while keeping drives mounted.

The **Start at Windows sign-in** switch controls whether the manager starts in the system tray when you sign in. It preserves existing connections and per-drive preferences. Each drive's **Auto-connect** option determines whether that drive should connect when the manager starts automatically. If Windows has disabled the shortcut, re-enable it under **Windows Settings → Apps → Startup**.

### Read the dashboard

The blue bar under Free space shows the available fraction. Hover over the cell for capacity and percentage. The activity chart shows up to 60 seconds of upload (blue) and download (green) samples on one scale. The number above the chart is the peak of either series. An unclassified transfer contributes to total speed only. Samples are held in memory and discarded when monitoring stops. Gaps indicate missing samples. Disk space and speed may be unavailable for some backends.

Two consecutive failed server probes mark the connection as unreachable even if Windows still lists the volume. Check the network or VPN and refresh. After wake, the manager discards old capacity measurements and restarts the grace period for a missing volume. It preserves manual eject requests. An unverified cache or a changing transfer counter blocks automatic eject. Close open files and check the log. Keep the cache intact until pending uploads finish.

**Refresh** checks every drive again and drops the folder listings that rclone keeps for up to five minutes. Select it when another device has added files that you cannot see yet, then press F5 in File Explorer. Pending uploads are kept.

File Explorer shows the drive name from NAS Hopper. Long names are shortened, and drives with the same name also get their letter. A name change takes effect the next time the drive connects. Shortcuts that use the drive letter keep working. Shortcuts that use the `\\server\` path need to be created again.

An optional LAN URL must point at the same folder as the external URL. Save it while on the trusted local network so the app can record the device address. Use separate remotes for drives with different routes. The manager checks the local device, waits for stable observations and avoids switching during pending writes. It retries failed connections after 30, 60, 120 and then 300 seconds. Manual eject suppresses automatic retries until the next connect or sign-in.

### Certificates

NAS Hopper accepts an HTTPS certificate only if Windows trusts it and it names the address you entered. Many NAS devices start with a self-signed certificate that meets neither condition. The best fix is a certificate from a public authority for your NAS domain name. Most NAS systems can request a free one from Let's Encrypt.

To keep a self-signed certificate, make sure it names the address you use, then export it from the NAS and open the .crt file on this PC. Choose **Install Certificate → Current User → Trusted Root Certification Authorities**. Do this only for a certificate that you exported yourself. Windows will trust it for every app on your account. Avoid switching to HTTP outside your own network, because it sends your password without encryption.

## Move settings

Choose **Settings → Export settings**. The .nhbackup file includes the entire local rclone configuration and drive definitions, including credentials. Protect it with a unique password of at least 10 characters. Keep a separate copy of the password. Language preferences, logs, cache, GitHub tokens and running sessions are excluded.

To restore, close files, safely eject all managed drives and choose **Settings → Import settings**. Open only a trusted backup. Verify the preview before replacing all drive and remote definitions. NAS Hopper saves the previous settings in an encrypted before-restore file using the same password. Automatic drives reconnect. Files referenced by external paths, such as certificates and service account files, must be moved separately. The portable format supports standard unencrypted rclone INI files and rejects some external-command options.

The app uses Windows user protection for per-mount local control credentials. Portable backups use PBKDF2-HMAC-SHA256 with 200,000 iterations, AES-256-CBC and HMAC-SHA256. The active rclone configuration still contains sensitive information. Keep the installation folder private. Never commit it or include it in bug reports.

### Recover an incomplete connection file

If the launcher reports a missing rclone.conf, stop here and check that no managed mounts are active. Restore a trusted copy of that file if available. If you have only an encrypted backup, close the manager, preserve the installation folder, then create an empty file named rclone.conf in the installation folder only if that file is absent. Start the manager manually from the Start menu and choose **Import settings**. Do not use the sign-in shortcut during recovery. Never overwrite an existing configuration with an empty file.

If the current drive list is valid but its connections are missing or unsupported, import offers a second confirmation. Cancel to leave local settings unchanged. Accept to save the old settings in an encrypted `.nhrecovery` file and restore the valid backup. This file contains the previous damaged configuration and is excluded from normal import. Keep the restore password. If the old drive list cannot be validated, repair it before importing.

For manual recovery, close the manager, keep the originals untouched and work in a private copy of the trusted build. Load `DrivesV2.dll` in Windows PowerShell and use `[RcloneDrives.PortableSettings]::Unpack` with the recovery file bytes and the password entered at a prompt. The two returned byte arrays contain the drive list and rclone configuration respectively. Treat both as sensitive. Repair the missing remote in a separate copy and validate the pair before use. Never include credentials in a command line or a support request.

## Updates

Guided setup has an option to check for updates daily. It is off unless you select it. Unattended installs also start with manual checks. You can turn **Settings → Check daily for updates** on or off at any time. When enabled, the app checks the latest stable GitHub release at startup if due and daily while running. You confirm before downloading and installing. The public updater needs no GitHub account or token. See the [privacy policy](../PRIVACY.md).

The updater downloads the named release asset, checks the SHA-256 digest supplied by GitHub, restricts the archive to the app file list, backs up the previous version, runs offline checks and restarts the manager. It keeps rclone and drive settings in place. It attempts rollback on replacement or self-test failure. If startup still fails, close the manager and restore the app files from the latest rollback folder. Update rclone and WinFsp separately. To replace rclone, [eject all drives](#uninstall), quit NAS Hopper from the tray and copy the new rclone.exe over the one in `%LOCALAPPDATA%\NAS Hopper`. The digest trusts the repository and GitHub release metadata. These builds have no independent code-signing certificate.

The update checks include building the dashboard off screen in all three languages. On a failed startup check the updater attempts to restore the previous app files and reports the result on restart. Keep the rollback folder until the new version has been verified.

## Uninstall

1. To keep your drive details, [export an encrypted backup](#move-settings) outside the installation folder and keep the password safe.
2. Close your files, let uploads finish and use **Eject all**. Verify every managed drive has disconnected. If any drive has pending writes or cannot disconnect, stop here and resolve that first.
3. Turn off **Settings → Start at Windows sign-in**, then choose **Quit NAS Hopper** from the tray. Unpin the app if needed.
4. Remove the NAS Hopper shortcuts from the desktop and Start menu. Check the Windows Startup folder (`shell:startup`) for a leftover NAS Hopper shortcut. Verify its target before removing it.
5. For a standard installation, remove only `%LOCALAPPDATA%\NAS Hopper` after verifying your backup. This removes the app, local credentials, drive settings, logs and rollback copies in that folder. Backups saved elsewhere remain.

Your files on the server stay in place. Keep the rclone cache until you are sure no pending writes remain. Other applications may use that cache, rclone or WinFsp. Remove separately installed dependencies through Windows only if you no longer need them.

## Development

```powershell
.\Build.ps1
powershell.exe -NoProfile -File .\Test-Worker.ps1
powershell.exe -NoProfile -File .\Test-Offline.ps1
powershell.exe -NoProfile -File .\Test-Mount.ps1 -RclonePath 'C:\Tools\rclone.exe'
powershell.exe -NoProfile -File .\RcloneDrives.ps1 -SelfTest -TestBackup
powershell.exe -NoProfile -File .\RcloneDrives.ps1 -Preview
.\Build.ps1 -Package
.\Build-Installer.ps1
powershell.exe -NoProfile -File .\Test-Distribution.ps1
```

Build-Installer.ps1 builds and tests the app, packages it with the guided installer and writes the setup EXE, setup ZIP and SHA256SUMS.txt to the ignored dist directory. The EXE contains the same ZIP and verifies its digest before extracting the allowed files. Run the EXE with `--check` to exercise its embedded startup check without installing the app. The bootstrapper checks the native system architecture. The app itself is compiled for x64.

To reuse an already verified update build, supply both `-UpdateZip` and `-ExpectedSHA256` to Build-Installer.ps1. The installer build also compares the app scripts with the current source before packaging.

Preview uses synthetic data without starting a mount. To draw the setup window in all three languages without installing anything, run `.\Install.ps1 -PreviewPath` with an existing folder. The [Windows workflow](../.github/workflows/windows.yml) builds from a clean checkout, runs the worker and offline tests, checks the product version of all four Windows binaries and compares the embedded installer, setup ZIP and update ZIP. Normal branch and pull request builds have read-only access.

Test-Mount.ps1 is the only check that mounts drives. It needs WinFsp, serves sample files from a temporary folder and uses free letters from Q. It does not read your installed drives or configuration.

For a release, update `version.txt` and download links, review the changes and wait for the build on `main` to pass. Push the matching `vX.Y.Z` tag or run **Windows x64** on `main` with **Publish** enabled. Use only one method per version. The release job uploads the two installers, the update ZIP and SHA256SUMS.txt. The updater looks for `NAS-Hopper-X.Y.Z-win-x64.zip` on the latest stable release. Never package a working installation. See the [Code signing policy](../CODE_SIGNING.md).

## Limitations

- Close files before ejecting. Queue and cache checks cannot prevent a new write between the last check and unmount.
- Unreachable servers may slow status polling. A mounted volume does not guarantee that the remote will accept a read or write.
- Cache limits are calculated at mount time and may be exceeded temporarily during writes. Free local space before retrying if the cache warning appears.
- Manual mounts started outside NAS Hopper do not have matching control credentials. Manage them with their original tools.

NAS Hopper is independent of the rclone and WinFsp projects. See [rclone's license](https://rclone.org/licence/) for its terms.
