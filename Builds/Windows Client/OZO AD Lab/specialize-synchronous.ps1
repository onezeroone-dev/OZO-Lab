# Set the pinned NuGet package provider version; bump it deliberately, never float
$NuGetProviderVersion = "2.8.5.208"
# Start the transcript
Start-Transcript -Path "C:\ProgramData\OZO AD Lab\specialize-synchronous.log"
# Determine if the pinned NuGet package provider is missing; it comes from Microsoft's provider feed, not the PowerShell Gallery
If ($null -eq (Get-PackageProvider -ListAvailable -Name NuGet -ErrorAction SilentlyContinue | Where-Object { $_.Version -eq [Version]$NuGetProviderVersion })) {
    # Provider is missing; install it
    Install-PackageProvider -Name NuGet -RequiredVersion $NuGetProviderVersion -Force
}
# Set the execution policy; PowerShell throws an "overridden" error because this process runs with -ExecutionPolicy Bypass, so catch it and check the result instead
Try { Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope LocalMachine -Force } Catch { Write-Output ("Set-ExecutionPolicy reported: " + $_.Exception.Message) }
# Determine if the execution policy isn't RemoteSigned; warn only, because the client has no retry
If ((Get-ExecutionPolicy -Scope LocalMachine) -ne "RemoteSigned") { Write-Warning -Message "The LocalMachine execution policy isn't RemoteSigned." }
# Enable the local Administrator account
& cmd.exe /c net user Administrator /active:yes
# Stop the transcript
Stop-Transcript
