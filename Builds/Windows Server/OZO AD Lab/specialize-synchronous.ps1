# Runs once in the specialize pass, as SYSTEM; every step checks before it changes anything, so a rerun is safe

# Set the pinned NuGet package provider version; bump it deliberately, never float
$NuGetProviderVersion = "2.8.5.208"
# Start the transcript
Start-Transcript -Path "C:\ProgramData\OZO AD Lab\specialize-synchronous.log" -Append
# Determine if the lab address isn't set yet
If ($null -eq (Get-NetIPAddress -InterfaceAlias "Ethernet" -IPAddress "172.16.1.2" -ErrorAction SilentlyContinue)) {
    # Address isn't set; configure the Ethernet adapter
    New-NetIPAddress -InterfaceAlias "Ethernet" -IPAddress "172.16.1.2" -PrefixLength 24 -DefaultGateway "172.16.1.1"
}
# Set the DNS server and the search suffix
Set-DnsClientServerAddress -InterfaceAlias "Ethernet" -ServerAddresses "1.1.1.1"
Set-DnsClientGlobalSetting -SuffixSearchList "contoso.com"
# Determine if the pinned NuGet package provider is missing; it comes from Microsoft's provider feed, not the PowerShell Gallery
If ($null -eq (Get-PackageProvider -ListAvailable -Name NuGet -ErrorAction SilentlyContinue | Where-Object { $_.Version -eq [Version]$NuGetProviderVersion })) {
    # Provider is missing; install it
    Install-PackageProvider -Name NuGet -RequiredVersion $NuGetProviderVersion -Force
}
# Install Active Directory Domain Services (AD DS)
Install-WindowsFeature AD-Domain-Services -IncludeManagementTools
# Install the DHCP server
Install-WindowsFeature DHCP -IncludeManagementTools
# Add DHCP security groups
& netsh dhcp add securitygroups
# Install DFS Namespaces (needed by New-DfsnRoot on the second boot) and DFS Replication
Install-WindowsFeature FS-DFS-Namespace -IncludeManagementTools
Install-WindowsFeature FS-DFS-Replication -IncludeManagementTools
# Install File Server Resource Manager
Install-WindowsFeature FS-Resource-Manager -IncludeManagementTools
# Install the Remote Server Administration Tools for AD DS and AD LDS
Install-WindowsFeature -Name "RSAT-ADDS","RSAT-ADLDS"
# Stop the transcript
Stop-Transcript
