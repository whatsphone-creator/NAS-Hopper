# Start this copy of RcloneDrives with its own configuration in the current user session.
$ErrorActionPreference = 'Stop'
$env:PATH = "$PSScriptRoot;$env:PATH"
$env:RCLONE_CONFIG = Join-Path $PSScriptRoot 'rclone.conf'
& (Join-Path $PSScriptRoot 'RcloneDrives.ps1') -AutoMount