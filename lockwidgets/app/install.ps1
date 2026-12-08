# install.bat runs this. Copies Lock Widgets to %LOCALAPPDATA%\LockWidgets, registers the "LockWidgets"
# scheduled task (every refresh_minutes, at logon, on lock), runs one refresh and opens the folder.
# PowerShell 5.1 compatible.
param([switch]$Elevated)
$ErrorActionPreference = 'Stop'
$src = Split-Path -Parent $PSScriptRoot
$dest = Join-Path $env:LOCALAPPDATA 'LockWidgets'
$taskName = 'LockWidgets'

function Stop-Install([string]$msg) {
    Write-Host ''; Write-Host $msg -ForegroundColor Yellow
    if ($Elevated) { Read-Host 'Press Enter to close' | Out-Null }   # the elevated window would vanish otherwise
    exit 1
}

try {
    # 1. Copy (keep the owner's settings.txt, tasks.txt and wallpaper.jpg if already installed)
    if ($src.TrimEnd('\') -ne $dest.TrimEnd('\')) {
        Write-Host "Copying Lock Widgets to $dest"
        New-Item -ItemType Directory -Force $dest | Out-Null
        foreach ($item in 'app', 'pets') {
            Copy-Item -LiteralPath (Join-Path $src $item) -Destination $dest -Recurse -Force
        }
        foreach ($f in 'install.bat', 'uninstall.bat', 'update-now.bat', 'connect-github.bat', 'settings.bat', 'README.txt') {
            if (Test-Path (Join-Path $src $f)) { Copy-Item -LiteralPath (Join-Path $src $f) -Destination $dest -Force }
        }
        foreach ($f in 'settings.txt', 'tasks.txt', 'wallpaper.jpg') {
            if ((Test-Path (Join-Path $src $f)) -and -not (Test-Path (Join-Path $dest $f))) { Copy-Item -LiteralPath (Join-Path $src $f) -Destination $dest }
        }
    }

    . (Join-Path $dest 'app\settings.ps1')
    $S = Read-Settings (Join-Path $dest 'settings.txt')
    $useCsp = ([string]$S.set_method -eq 'csp')

    # 2. Edge
    $edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ }
    if (-not $edge) { Stop-Install 'Microsoft Edge was not found. Install or repair Microsoft Edge, then run install.bat again.' }

    # csp needs admin: ask for it once, then register the task to run with highest privileges
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($useCsp -and -not $isAdmin) {
        Write-Host 'set_method = csp needs administrator rights. Windows will ask for permission.'
        $p = Start-Process powershell.exe -Verb RunAs -Wait -PassThru -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$dest\app\install.ps1`"", '-Elevated')
        exit $p.ExitCode
    }

    # 3. Scheduled task
    $minutes = [int](Get-SettingNumber $S.refresh_minutes 10)
    if ($minutes -lt 1) { $minutes = 10 }
    $user = "$env:USERDOMAIN\$env:USERNAME"
    $action = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument "`"$dest\app\run-hidden.vbs`"" -WorkingDirectory $dest
    $every = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes $minutes)
    $logon = New-ScheduledTaskTrigger -AtLogOn -User $user
    $cls = Get-CimClass -Namespace 'Root/Microsoft/Windows/TaskScheduler' -ClassName 'MSFT_TaskSessionStateChangeTrigger'
    $onLock = New-CimInstance -CimClass $cls -ClientOnly
    $onLock.StateChange = 7   # workstation lock
    $onLock.UserId = $user
    $onLock.Enabled = $true
    $level = 'Limited'; if ($useCsp) { $level = 'Highest' }
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel $level
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
        -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger @($every, $logon, $onLock) -Principal $principal -Settings $settings -Force | Out-Null
    Write-Host "Scheduled task '$taskName' set: every $minutes minutes, at sign-in and when you lock the PC."

    # Desktop shortcut to the settings window
    $lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Lock Widgets.lnk'
    $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
    $sc.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $sc.Arguments = "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dest\app\settings-ui.ps1`""
    $sc.WorkingDirectory = $dest
    $sc.WindowStyle = 7   # minimized, so no console flashes up
    $sc.Description = 'Lock Widgets settings'
    $sc.IconLocation = "$dest\app\lockwidgets.ico,0"
    $sc.Save()

    # Claude usage: connect Claude Code's status line if Claude Code is on this PC (uninstall.bat undoes it)
    if ([string]$S.claude_session -eq 'auto' -or [string]$S.claude_weekly -eq 'auto') {
        try { & (Join-Path $dest 'app\connect-claude.ps1') }
        catch { Write-Host "Could not connect Claude Code: $($_.Exception.Message)" }
    }

    # GitHub: connect quietly if the GitHub CLI is signed in; otherwise connect-github.bat does it later
    if (-not ([string]$S.github_token).Trim() -and -not (Test-Path (Join-Path $dest 'github.dat')) -and (Get-Command gh -ErrorAction SilentlyContinue)) {
        & gh auth token 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) {
            try { & (Join-Path $dest 'app\connect-github.ps1') -Root $dest }
            catch { Write-Host "Could not connect GitHub: $($_.Exception.Message)" }
        }
    }

    # Live desktop widgets: start at sign-in (Startup folder) and now. Restart so a new version is used.
    $startup = Join-Path ([Environment]::GetFolderPath('Startup')) 'Lock Widgets desktop.lnk'
    $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($startup)
    $sc.TargetPath = "$env:SystemRoot\System32\wscript.exe"; $sc.Arguments = "`"$dest\app\run-desktop.vbs`""; $sc.WorkingDirectory = $dest; $sc.Save()
    Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" | Where-Object { $_.CommandLine -like '*desktop.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    if ((Get-SettingBool $S.desktop $true) -or (Get-SettingBool $S.desktop_pet $true)) { Start-Process wscript.exe -ArgumentList "`"$dest\app\run-desktop.vbs`""; Write-Host 'Live desktop widgets started (tray icon near the clock).' }

    # 4. First refresh, then open the folder
    Write-Host 'Drawing your first lock screen...'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $dest 'app\update.ps1') -Preview
    Start-Process powershell.exe -WindowStyle Hidden -ArgumentList @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', "`"$dest\app\settings-ui.ps1`"")
    Write-Host ''
    Write-Host 'Done. The Lock Widgets window is open; change things there any time with the Lock Widgets icon on your desktop. Press Windows + L to see the lock screen.' -ForegroundColor Green
    if ($Elevated) { Read-Host 'Press Enter to close' | Out-Null }
}
catch {
    Stop-Install "Install stopped: $($_.Exception.Message)"
}
