# Runs once in the specialize pass (as SYSTEM). Every step checks before it changes anything, so a rerun is safe.

# Pinned NuGet package provider version (see PaulBlart M2); bump deliberately, never float
$NuGetProviderVersion = "2.8.5.208"
# Start transcript
Start-Transcript -Path "C:\ProgramData\OZO AD Lab\specialize-synchronous.log" -Append
# Configure the Ethernet adapter, unless the address is already set
If ($null -eq (Get-NetIPAddress -InterfaceAlias "Ethernet" -IPAddress "172.16.1.2" -ErrorAction SilentlyContinue)) {
    New-NetIPAddress -InterfaceAlias "Ethernet" -IPAddress "172.16.1.2" -PrefixLength 24 -DefaultGateway "172.16.1.1"
}
Set-DnsClientServerAddress -InterfaceAlias "Ethernet" -ServerAddresses "1.1.1.1"
Set-DnsClientGlobalSetting -SuffixSearchList "contoso.com"
# Install the pinned NuGet package provider (it comes from Microsoft's provider feed, not the PowerShell Gallery)
If ($null -eq (Get-PackageProvider -ListAvailable -Name NuGet -ErrorAction SilentlyContinue | Where-Object { $_.Version -eq [Version]$NuGetProviderVersion })) {
    Install-PackageProvider -Name NuGet -RequiredVersion $NuGetProviderVersion -Force
}
# Install Active Directory Domain Services (ADDS)
Install-WindowsFeature AD-Domain-Services -IncludeManagementTools
# Install DHCP server
Install-WindowsFeature DHCP -IncludeManagementTools
# Add DHCP security groups
& netsh dhcp add securitygroups
# Install DFS Namespaces (needed by New-DfsnRoot on the second boot) and DFS Replication
Install-WindowsFeature FS-DFS-Namespace -IncludeManagementTools
Install-WindowsFeature FS-DFS-Replication -IncludeManagementTools
# Install File Server Resource Manager
Install-WindowsFeature FS-Resource-Manager -IncludeManagementTools
# Install the Remote Server Administration Tools (RSAT-ADDS and RSAT-ADLDS)
Install-WindowsFeature -Name "RSAT-ADDS","RSAT-ADLDS"
# Stop transcript
Stop-Transcript
