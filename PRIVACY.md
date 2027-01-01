# NAS Hopper privacy policy

NAS Hopper has no analytics, advertising or automatic crash reporting. The maintainers do not operate a server that receives your drive settings or files.

## On your PC

The app stores preferences, drive definitions, rclone configuration, connection state and logs in `%LOCALAPPDATA%\NAS Hopper`. Remote credentials in `rclone.conf` can be recovered. Logs and the rclone cache can contain private names, paths or file contents. Keep these files private. Exported backups contain credentials and are encrypted with the password you choose.

## Network connections

- **Storage.** The app and rclone contact the servers and services you configure, including at sign-in for automatic mounts. Your provider receives the requests, credentials and file data needed to operate each drive. Its own privacy policy applies. Prefer HTTPS for WebDAV.
- **Connection checks.** The app checks configured hosts for reachability. A local route may store a network adapter address to recognize the server. Mount statistics come from rclone on the same PC.
- **Updates.** You can allow daily checks in setup or under **Settings → Check daily for updates**. Manual checks also contact GitHub. GitHub receives your IP address, the app's user agent and the requested release or download path. The updater sends no drive details or files. Installation requires confirmation. See [GitHub's privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).
- **Setup.** If dependencies are missing when you select Install, WinGet contacts its package source and download hosts for rclone or WinFsp. See [Microsoft's privacy statement](https://privacy.microsoft.com/privacystatement).

## Your choices

Turn off daily checks and automatic mounts in Settings and the drive editor. [Uninstall instructions](https://github.com/whatsphone-creator/NAS-Hopper/blob/main/docs/guide.md#uninstall) explain how to remove local data safely. Never post backups, raw logs, credentials or private addresses in public issues.
