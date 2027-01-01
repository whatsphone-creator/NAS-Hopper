<p align="center">
  <img src="docs/nas-hopper.png" alt="NAS Hopper" width="84" height="84">
</p>

<h1 align="center">NAS Hopper</h1>

<p align="center">
  <strong>Give your NAS a drive letter in Windows.</strong><br>
  Open remote folders in File Explorer, watch transfers and see when it’s safe to disconnect.
</p>

<p align="center">
  <a href="https://github.com/whatsphone-creator/NAS-Hopper/releases/download/v1.0.0/NAS-Hopper-1.0.0-setup-x64.exe"><img src="docs/download-exe.svg" width="214" height="48" alt="Download the Windows x64 EXE installer"></a>
  &nbsp;
  <a href="https://github.com/whatsphone-creator/NAS-Hopper/releases/download/v1.0.0/NAS-Hopper-1.0.0-setup-x64.zip"><img src="docs/download-zip.svg" width="214" height="48" alt="Download the Windows x64 ZIP installer"></a>
</p>

<p align="center">
  <strong>v1.0.0</strong> &nbsp;·&nbsp; Windows 10 &amp; 11 x64 &nbsp;·&nbsp; English / 繁體中文 / 简体中文<br>
  <a href="docs/guide.md#install-on-windows">Installation guide</a> &nbsp;·&nbsp;
  <a href="docs/checksums.md">Verify downloads</a> &nbsp;·&nbsp;
  <a href="https://github.com/whatsphone-creator/NAS-Hopper/releases/tag/v1.0.0">Browse files</a> &nbsp;·&nbsp;
  <a href="CODE_SIGNING.md">Code signing policy</a>
</p>

![NAS Hopper shows an upload in progress, waits for the last write and disconnects the selected drive while keeping the other two connected.](docs/transfer-demo.gif)

<p align="center"><em>Safe eject in action with sample data. Watch V: finish writing while X: and Z: stay connected.</em><br><a href="docs/desktop.png">View a still screenshot</a></p>

## Try your first drive

1. **Choose one download.** Run the [EXE installer](https://github.com/whatsphone-creator/NAS-Hopper/releases/download/v1.0.0/NAS-Hopper-1.0.0-setup-x64.exe) or extract the [ZIP](https://github.com/whatsphone-creator/NAS-Hopper/releases/download/v1.0.0/NAS-Hopper-1.0.0-setup-x64.zip) and open `Setup.cmd`. Both contain the same prebuilt app. Setup can install missing dependencies through WinGet with your approval.
2. **Choose a folder.** Open **Add drive** and paste a WebDAV URL such as `https://nas.example.com:5006/Photos`. Enter your credentials, or select a remote from NAS Hopper’s own rclone configuration.
3. **Pick a free letter.** Choose **Add and connect**, then double-click the connected drive. Your folder opens in File Explorer, ready to use in your Windows apps.

The installers are unsigned. [Check the SHA-256 digest](docs/checksums.md) before running one. You’ll need an Intel or AMD x64 PC, Windows PowerShell 5.1 and .NET Framework 4.8. [rclone](https://rclone.org/) and [WinFsp](https://winfsp.dev/) are installed separately.

| Connect a WebDAV folder | Use an rclone remote |
| :---: | :---: |
| [![WebDAV setup with server address, credentials and a drive letter](docs/add-drive.png)](docs/add-drive.png) | [![Remote selector with a subfolder and drive letter](docs/rclone-remote.png)](docs/rclone-remote.png) |

## What you can do

**Keep the same drive letter at home and away**  
Set a local and an external address for the same folder. NAS Hopper checks the local device and waits for pending writes before switching routes. [Set up a local route](docs/guide.md#read-the-dashboard)

**See what’s still uploading**  
Select a drive to see the last minute of upload and download speeds, pending writes and cache usage. Hover over free space to check capacity where the server reports it. Close your files and use **Safe eject** before going offline.

**Choose what connects at sign-in**  
Turn on **Start at Windows sign-in** and enable **Auto-connect** only for the drives you use every day. Close the window to keep the manager in the system tray.

**Move to another PC without retyping drive details**  
Export an encrypted backup and review the drive names and destinations before importing it. The backup contains credentials, so keep it private. [Move your settings](docs/guide.md#move-settings)

## Common questions

<details>
<summary><strong>Which file should I download?</strong></summary>

For a new installation, the EXE is the simplest option. Choose the setup ZIP if you want to inspect the files or scripts first. Both install the app for your Windows account. GitHub’s **Code → Download ZIP** contains the source code. The setup ZIP is available from the download buttons above.

</details>

<details>
<summary><strong>Do you support x86 or ARM64?</strong></summary>

This build supports Windows x64 on Intel and AMD processors. Check **Settings → System → About → System type** in Windows. There is no 32-bit or ARM64 package.

</details>

<details>
<summary><strong>Will this use my existing rclone configuration?</strong></summary>

A new installation starts with an empty configuration. Use **Settings → Import settings** for a NAS Hopper backup, or use **Advanced rclone config** in the drive editor to configure a remote and refresh the list.

</details>

<details>
<summary><strong>Can I update an existing installation?</strong></summary>

The setup packages are for first installs. Use **Settings → Check for updates** when a compatible GitHub Release is available. The separate win-x64 ZIP is for the built-in updater. [How updates work](docs/guide.md#updates)

</details>

<details>
<summary><strong>Can I try the interface without connecting a NAS?</strong></summary>

Yes. The [developer guide](docs/guide.md#development) shows how to build from source and render previews in all three languages with sample data. No drive is mounted during preview.

</details>

---

[Full guide](docs/guide.md) · [Build from source](docs/guide.md#install-from-source) · [Known limitations](docs/guide.md#limitations) · [Report an issue](https://github.com/whatsphone-creator/NAS-Hopper/issues/new)

When reporting an issue, include your Windows version and the steps to reproduce it. Remove usernames, server addresses, credentials and private file paths. Never attach a backup or rclone configuration.

## Project information

NAS Hopper is an independent Windows app under the [MIT license](LICENSE). [rclone](https://rclone.org/) and [WinFsp](https://winfsp.dev/) are installed separately under their own licenses.

Version 1.0.0 is unsigned. The project's application to [SignPath Foundation](https://signpath.org/) was not approved, and no signing certificate is in place. See the [Code signing policy](CODE_SIGNING.md) for the proposed process and maintainer roles.

[Windows build and tests](https://github.com/whatsphone-creator/NAS-Hopper/actions/workflows/windows.yml) · [Privacy policy](PRIVACY.md) · [Uninstall](docs/guide.md#uninstall)
