# Step 5 of update.ps1: sets a PNG as the Windows lock screen image.
#   winrt: Windows.System.UserProfile.LockScreen.SetImageFileAsync (no admin)
#   csp:   PersonalizationCSP registry keys (needs admin; the scheduled task then runs with highest privileges)
# PowerShell 5.1 compatible.
param(
    [Parameter(Mandatory = $true)][string]$Png,
    [string]$Method = 'winrt'
)
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $Png)) { throw "Image not found: $Png" }
$Png = (Resolve-Path -LiteralPath $Png).ProviderPath

if ($Method -eq 'csp') {
    $key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\PersonalizationCSP'
    if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }
    Set-ItemProperty -Path $key -Name LockScreenImagePath -Value $Png
    Set-ItemProperty -Path $key -Name LockScreenImageUrl -Value $Png
    Set-ItemProperty -Path $key -Name LockScreenImageStatus -Value 1 -Type DWord
    return
}

Add-Type -AssemblyName System.Runtime.WindowsRuntime
$ext = [WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 }
$asTaskOp = $ext | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1
$asTaskAction = $ext | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction' } | Select-Object -First 1

function Wait-Task($task) { if (-not $task.Wait(15000)) { throw 'Windows did not answer within 15 seconds.' } }

$fileType = [Windows.Storage.StorageFile,Windows.Storage,ContentType=WindowsRuntime]
$null = [Windows.System.UserProfile.LockScreen,Windows.System.UserProfile,ContentType=WindowsRuntime]

$t = $asTaskOp.MakeGenericMethod($fileType).Invoke($null, @($fileType::GetFileFromPathAsync($Png)))
Wait-Task $t
$t2 = $asTaskAction.Invoke($null, @([Windows.System.UserProfile.LockScreen]::SetImageFileAsync($t.Result)))
Wait-Task $t2
