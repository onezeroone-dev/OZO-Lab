# Pinned NuGet package provider version (see PaulBlart M2); bump deliberately, never float
$NuGetProviderVersion = "2.8.5.208"
# Start transcript
Start-Transcript -Path "C:\ProgramData\OZO AD Lab\specialize-synchronous.log"
# Install the pinned NuGet package provider (it comes from Microsoft's provider feed, not the PowerShell Gallery)
If ($null -eq (Get-PackageProvider -ListAvailable -Name NuGet -ErrorAction SilentlyContinue | Where-Object { $_.Version -eq [Version]$NuGetProviderVersion })) {
    Install-PackageProvider -Name NuGet -RequiredVersion $NuGetProviderVersion -Force
}
# Set Execution Policy; PowerShell throws an "overridden" error even with -ErrorAction SilentlyContinue, because this process runs with
# -ExecutionPolicy Bypass, so catch it and check the result instead (the client has no retry, so a wrong result is only a warning)
Try { Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope LocalMachine -Force } Catch { Write-Output ("Set-ExecutionPolicy reported: " + $_.Exception.Message) }
If ((Get-ExecutionPolicy -Scope LocalMachine) -ne "RemoteSigned") { Write-Warning -Message "The LocalMachine execution policy isn't RemoteSigned." }
# Enable local Administrator account
& cmd.exe /c net user Administrator /active:yes
# Stop transcript
Stop-Transcript
