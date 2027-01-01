# Verify NAS Hopper 1.0.0 for Windows x64

Download the [setup EXE or setup ZIP](https://github.com/whatsphone-creator/NAS-Hopper/releases/tag/v1.0.0) and [SHA256SUMS.txt](https://github.com/whatsphone-creator/NAS-Hopper/releases/download/v1.0.0/SHA256SUMS.txt) from the same release. The win-x64 ZIP is reserved for the in-app updater.

Open PowerShell in the folder containing your download. Run the command for the file you downloaded.

```powershell
Get-FileHash -Algorithm SHA256 -LiteralPath .\NAS-Hopper-1.0.0-setup-x64.exe
```

```powershell
Get-FileHash -Algorithm SHA256 -LiteralPath .\NAS-Hopper-1.0.0-setup-x64.zip
```

Compare all 64 characters of the hash with the line for the exact filename in SHA256SUMS.txt. Uppercase and lowercase letters are equivalent. If the values differ, stop and check the file’s source. These packages are unsigned. The hash lets you check the file against this repository. It does not establish the publisher’s identity.

[Installation guide](guide.md#install-on-windows) · [Code signing policy](../CODE_SIGNING.md) · [Back to NAS Hopper](../README.md)
