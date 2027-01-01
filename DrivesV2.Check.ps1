$ErrorActionPreference='Stop'
function Assert-Condition($ok,$reason){if(-not $ok){throw $reason}}
& {
    . (Join-Path $script:Root 'Update-Package.ps1') -Mode Library
    foreach($file in $packageFiles){
        $path=Join-Path $script:Root $file
        Assert-Condition ([IO.File]::Exists($path)) ('Missing '+$file)
        if($file.EndsWith('.ps1')){
            $errors=$null
            [void][Management.Automation.Language.Parser]::ParseFile($path,[ref]$null,[ref]$errors)
            Assert-Condition (-not $errors.Count) ('Syntax error in '+$file)
        }
    }
    $launcherId=[Reflection.AssemblyName]::GetAssemblyName((Join-Path $script:Root 'RcloneDrivesLauncher.exe'))
    Assert-Condition ($launcherId.Name -eq 'RcloneDrivesLauncher') 'Unexpected launcher'
    Add-Type -Path (Join-Path $script:Root 'RcloneTaskbar.dll')
    Assert-Condition ([RcloneDrives.TaskbarIdentity]::Id -eq 'RcloneDrives.App') 'Shortcut identity'
    Assert-Condition ([RcloneDrives.GraphiteMenu] -ne $null) 'Menu library missing'
    Assert-Condition ([RcloneDrives.DriveEditor] -ne $null) 'Drive editor missing'
    $ver=[IO.File]::ReadAllText((Join-Path $script:Root 'version.txt')).Trim()
    Assert-Condition ($ver -match '^\d+\.\d+\.\d+$') 'Unexpected version'
    Assert-Condition ($launcherId.Version.ToString(3) -ceq $ver) 'Launcher version mismatch'
    $series=[RcloneDrives.SpeedHistory]::new()
    $at=[datetime]::UtcNow
    $series.Record($at,128,256)
    $series.Record($at.AddSeconds(5),64,0)
    Assert-Condition ($series.Peak -eq 256 -and $series.Count -eq 2) 'Speed history'
    $series.Record($at.AddSeconds(61),0,0)
    Assert-Condition ($series.Peak -eq 64 -and $series.Count -eq 2) 'Speed history expiration'
    $script:Language=0
    foreach($lang in 0..2){
        $script:Language=$lang
        foreach($key in $script:Words.Keys){Assert-Condition (-not [string]::IsNullOrWhiteSpace((L $key))) ('Missing '+$key)}
    }
    $drive=[pscustomobject]@{letter='Q:';remote='example:';autoMount=$true;cacheMode='writes'}
    $blob=[Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject @($drive)))
    $conf=[Text.Encoding]::UTF8.GetBytes(('[example]'+[Environment]::NewLine+'type = webdav'))
    Assert-Condition ((Test-SettingsPair $blob $conf) -eq 1) 'Drive validation'
    # Keep the updater's startup checks short. Run the full backup suite at build time.
    Assert-Condition ([RcloneDrives.PortableSettings].GetMethod('UnpackAsync') -ne $null) 'Backup library missing'
    if($TestBackup){
        $pass=[guid]::NewGuid().ToString('N')
        $enc=Wait-PortableOperation ([RcloneDrives.PortableSettings]::PackAsync($blob,$conf,$pass))
        $back=Wait-PortableOperation ([RcloneDrives.PortableSettings]::UnpackAsync($enc,$pass))
        Assert-Condition ([Convert]::ToBase64String($back[1]) -ceq [Convert]::ToBase64String($conf)) 'Backup round trip'
        $enc[55]=$enc[55] -bxor 1
        $rejected=$false
        try{$null=[RcloneDrives.PortableSettings]::Unpack($enc,$pass)}catch{$rejected=$true}
        Assert-Condition $rejected 'Modified backup accepted'
        'PASS encrypted backup round trip and tamper detection'
    }
    $stats=Convert-TransferStats @{transferring=@(@{size=256;bytes=64;speed=64;dstFs='example:'})} @{diskCache=@{uploadsInProgress=1}} $drive
    Assert-Condition ($stats.Up -eq 64 -and $stats.Pct -eq 25 -and $stats.ETA -eq 3) 'Transfer stats'
    Assert-Condition (-not (Test-ClearToStop $stats 0)) 'Busy drive'
    Assert-Condition (-not (Test-ClearToStop @{Busy=$false} -1)) 'Unknown writes'
    Assert-Condition ((Get-CacheBudget 1GB 500GB 3).Low) 'Free space check'
    Assert-Condition ((Get-RemountDelay 2) -eq 120) 'Retry schedule'
    Assert-Condition ((Get-SwitchDecision 'wan' 'ok' $true).Want -eq 'wan') 'Dirty route'
    # Render each language in a separate host before accepting the replacement.
    $si=[Diagnostics.ProcessStartInfo]::new()
    $si.FileName=Join-Path $PSHOME 'powershell.exe'
    $si.Arguments='-NoProfile -STA -NonInteractive -ExecutionPolicy RemoteSigned -File "'+(Join-Path $script:Root 'RcloneDrives.ps1')+'" -UiCheck'
    $si.UseShellExecute=$false;$si.CreateNoWindow=$true
    $check=[Diagnostics.Process]::Start($si)
    try{
        if(-not $check.WaitForExit(20000)){$check.Kill();$check.WaitForExit();throw 'Window initialization timed out'}
        Assert-Condition ($check.ExitCode -eq 0) 'Window initialization failed'
    }finally{$check.Dispose()}
    "PASS NAS Hopper $ver offline checks and three-language startup"
}



