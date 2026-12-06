#Requires -RunAsAdministrator
# Configures the domain controller in two stages. Windows Setup runs this script at the first logon (FirstLogonCommands); the scheduled task
# it registers runs it again at each later logon until the second stage finishes. The stage is chosen from the machine's domain role and
# from marker files, not from the transcript, and every step checks before it changes anything, so a rerun after a failed or repeated boot
# is safe. A failed stage leaves the task in place (no restart) and is retried at the next logon, at most $MaxAttempts times.

# Parameters
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Write-Host output goes to the transcript, which is this build''s log; the functions must not write to the pipeline.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'An unattended build step run by Windows Setup at first logon; nobody is there to confirm, and -WhatIf has no meaning here.')]
Param ()

# Stop on any error, so a failed step fails its stage instead of being skipped
$ErrorActionPreference = "Stop"
# Paths, names and limits
$LabDir           = "C:\ProgramData\OZO AD Lab"
$TaskName         = "OZO AD Lab OOBE System Second Boot"
$ForestMarker     = Join-Path -Path $LabDir -ChildPath "stage-1-forest-installed.done"
$ConfiguredMarker = Join-Path -Path $LabDir -ChildPath "stage-2-configured.done"
$MaxAttempts      = 3
# Pinned PowerShell Gallery versions (see PaulBlart M2). Bump deliberately and test; never float. NTFSSecurity stays on 4.2.6 until 5.0.0 is reviewed.
$GalleryModules = [Ordered]@{
    "DSACL"        = "1.0.0"
    "ImportExcel"  = "7.8.10"
    "NTFSSecurity" = "4.2.6"
    "OZO"          = "1.8.0"
    "OZOAD"        = "1.0.0"
    "OZOFiles"     = "1.1.0"
    "OZOLogger"    = "1.1.0"
}
$GalleryScripts = [Ordered]@{
    "ozo-ad-manage-delegations"            = "0.0.1"
    "ozo-ad-manage-directory-objects"      = "0.0.1"
    "ozo-windows-event-log-provider-setup" = "1.0.1"
}
# Code-signing certificates allowed to sign the scripts this build runs (subject and issuer must both match)
$AllowedSigners = @(
    @{ Subject = "CN=Lievertz Andrew Hubert, O=Lievertz Andrew Hubert, S=Colorado, C=US"; Issuer = "CN=Sectigo Public Code Signing CA R36, O=Sectigo Limited, C=GB" },
    @{ Subject = "CN=Andrew Lievertz, O=Andrew Lievertz, L=Denver, S=Colorado, C=US"; Issuer = "CN=SSL.com Code Signing Intermediate CA RSA R1, O=SSL Corp, L=Houston, S=Texas, C=US" }
)

# FUNCTIONS
Function Install-OZOLabGalleryItem {
    # Installs one pinned module or script from the PowerShell Gallery, unless that exact version is already installed
    Param (
        [Parameter(Mandatory = $true)][ValidateSet("Module", "Script")][String]$Type,
        [Parameter(Mandatory = $true)][String]$Name,
        [Parameter(Mandatory = $true)][String]$Version
    )
    If ($Type -eq "Module") {
        If ($null -ne (Get-Module -ListAvailable -Name $Name | Where-Object { $_.Version -eq [Version]$Version })) {
            Write-Host ("Module " + $Name + " " + $Version + " is already installed.")
        } Else {
            Install-Module -Name $Name -RequiredVersion $Version -Repository "PSGallery" -Force
        }
    } Else {
        If ($null -ne (Get-InstalledScript -Name $Name -RequiredVersion $Version -ErrorAction SilentlyContinue)) {
            Write-Host ("Script " + $Name + " " + $Version + " is already installed.")
        } Else {
            Install-Script -Name $Name -RequiredVersion $Version -Repository "PSGallery" -Force
        }
    }
}

Function Test-OZOLabSignature {
    # Returns $true only when the file has a valid Authenticode signature from an allowed signer
    Param ([Parameter(Mandatory = $true)][String]$Path)
    If ((Test-Path -LiteralPath $Path -PathType Leaf) -eq $false) {
        Write-Warning -Message ($Path + " doesn't exist.")
        Return $false
    }
    $Signature = Get-AuthenticodeSignature -FilePath $Path
    If ($Signature.Status -ne "Valid") {
        Write-Warning -Message ("Signature status for " + $Path + " is " + $Signature.Status + ".")
        Return $false
    }
    ForEach ($Signer in $AllowedSigners) {
        If ($Signature.SignerCertificate.Subject -ceq $Signer.Subject -and $Signature.SignerCertificate.Issuer -ceq $Signer.Issuer) {
            Return $true
        }
    }
    Write-Warning -Message ("Signer " + $Signature.SignerCertificate.Subject + " (issuer " + $Signature.SignerCertificate.Issuer + ") is not on the allowlist.")
    Return $false
}

Function Remove-OZOLabUnpinnedModule {
    # Removes any other version of a pinned module that PowerShellGet installed (for example the latest version, pulled in as an unversioned
    # dependency of a pinned script), so the scripts this build runs load the pinned version; returns the names of installed modules that
    # aren't pinned at all
    ForEach ($Name in $GalleryModules.Keys) {
        Get-InstalledModule -Name $Name -AllVersions -ErrorAction SilentlyContinue | Where-Object { [Version][String]$_.Version -ne [Version]$GalleryModules[$Name] } | ForEach-Object {
            Write-Warning -Message ("Removing unpinned version " + $_.Version + " of " + $Name + ".")
            Uninstall-Module -Name $Name -RequiredVersion $_.Version -Force
        }
        # Warn about any other version that PowerShellGet can't remove (installed some other way)
        Get-Module -ListAvailable -Name $Name | Where-Object { $_.Version -ne [Version]$GalleryModules[$Name] } | ForEach-Object { Write-Warning -Message ("Unpinned version " + $_.Version + " of " + $Name + " is installed at " + $_.ModuleBase + ".") }
    }
    # Return the names of modules PowerShellGet installed that aren't in the pin table: dependencies that an unpinned version pulled in
    Return @(Get-InstalledModule -ErrorAction SilentlyContinue | Where-Object { @($GalleryModules.Keys) -notcontains $_.Name } | ForEach-Object { [String]$_.Name } | Sort-Object -Unique)
}

Function Invoke-OZOLabW32tm {
    # Runs w32tm.exe and returns its exit code and output lines; errors from it must not stop the stage, so the preference is local
    Param ([Parameter(Mandatory = $true)][String[]]$Arguments)
    $ErrorActionPreference = "Continue"
    $Output = @(& w32tm.exe @Arguments 2>&1 | ForEach-Object { [String]$_ })
    Return [PSCustomObject]@{ ExitCode = $LASTEXITCODE; Output = $Output }
}

Function Set-OZOLabTimeSource {
    # Makes the DC (the forest root PDC emulator) take its time from public NTP servers instead of the Hyper-V host, so the domain's time
    # doesn't follow the host's clock. If NTP can't get out through the host's NAT, the Hyper-V provider stays on, so the DC keeps a working
    # time source. A rerun with everything already set changes nothing.
    $ProviderKey = "HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\TimeProviders\VMICTimeProvider"
    $PeerList = "time.windows.com,0x8 0.pool.ntp.org,0x8 1.pool.ntp.org,0x8"
    $Parameters = Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters"
    # Determine if the DC already uses the NTP servers and the Hyper-V provider is off
    If ([Int32](Get-ItemProperty -Path $ProviderKey).Enabled -eq 0 -and [String]$Parameters.NtpServer -eq $PeerList -and [String]$Parameters.Type -eq "NTP") {
        Write-Host "The DC already takes its time from the NTP servers."
        Return
    }
    # Determine if NTP gets out: w32tm /stripchart prints "<time>, <offset>s" for each answer and "<time>, error: ..." otherwise. The pattern
    # assumes "." as the decimal separator; under a locale that prints "," the check finds no answer, and the DC safely keeps the Hyper-V provider
    $Check = Invoke-OZOLabW32tm -Arguments @("/stripchart", "/computer:time.windows.com", "/samples:3", "/dataonly")
    If ($Check.ExitCode -ne 0 -or @($Check.Output | Where-Object { $_ -match ',\s*[+-]\d+(\.\d+)?s\s*$' }).Count -eq 0) {
        Write-Warning -Message ("NTP doesn't get out through the host's NAT (w32tm /stripchart exit code " + $Check.ExitCode + "), so the DC keeps the Hyper-V host as its time source. Output: " + ($Check.Output -join " "))
        Set-ItemProperty -Path $ProviderKey -Name "Enabled" -Value 1 -Type DWord
        Return
    }
    # Turn the Hyper-V provider off, point the time service at the NTP servers and restart it; if that fails, turn the provider back on
    Try {
        Set-ItemProperty -Path $ProviderKey -Name "Enabled" -Value 0 -Type DWord
        $Config = Invoke-OZOLabW32tm -Arguments @("/config", ("/manualpeerlist:" + $PeerList), "/syncfromflags:manual", "/reliable:yes", "/update")
        If ($Config.ExitCode -ne 0) { Throw ("w32tm /config failed with " + $Config.ExitCode + ": " + ($Config.Output -join " ")) }
        Restart-Service -Name "w32time"
    } Catch {
        Write-Warning -Message ("Unable to switch the DC to the NTP servers (" + $_.Exception.Message + "); turning the Hyper-V time provider back on.")
        # Try to turn the provider back on; the stage never fails over the time source, so a failure here is only a warning
        Try {
            Set-ItemProperty -Path $ProviderKey -Name "Enabled" -Value 1 -Type DWord
            Restart-Service -Name "w32time"
        } Catch {
            Write-Warning -Message ("Unable to turn the Hyper-V time provider back on (" + $_.Exception.Message + "); check the time service on the DC.")
        }
        Return
    }
    # Resynchronize; right after the service restarts this can fail for a moment, so a failure only warns and keeps the good configuration
    $Resync = Invoke-OZOLabW32tm -Arguments @("/resync", "/rediscover")
    If ($Resync.ExitCode -ne 0) {
        Write-Warning -Message ("w32tm /resync failed with " + $Resync.ExitCode + " (" + ($Resync.Output -join " ") + "); the time service will synchronize on its own schedule.")
    }
    Write-Host ("The DC now takes its time from " + $PeerList + ".")
}

Function Step-OZOLabAttempt {
    # Counts attempts at a stage; once the limit is passed, removes the scheduled task so the stage stops retrying, and throws
    Param ([Parameter(Mandatory = $true)][String]$Stage)
    $CounterPath = Join-Path -Path $LabDir -ChildPath ("stage-" + $Stage + "-attempts.txt")
    [Int32]$Attempt = 1
    If (Test-Path -LiteralPath $CounterPath -PathType Leaf) {
        $Attempt = [Int32](Get-Content -LiteralPath $CounterPath -TotalCount 1) + 1
    }
    Set-Content -LiteralPath $CounterPath -Value $Attempt
    If ($Attempt -gt $MaxAttempts) {
        Unregister-OZOLabTask
        Throw ("Stage " + $Stage + " has failed " + $MaxAttempts + " times; stopped retrying. Read the transcripts in " + $LabDir + ", fix the cause, delete " + $CounterPath + " and run this script again by hand.")
    }
    Write-Host ("Stage " + $Stage + ", attempt " + $Attempt + " of " + $MaxAttempts + ".")
}

Function Register-OZOLabTask {
    # Registers the task that reruns this script at logon, as the current (Administrator) user with full rights
    $Action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument ('-NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path -Path $LabDir -ChildPath "oobesystem-synchronous.ps1") + '"')
    Register-ScheduledTask -TaskName $TaskName -Trigger (New-ScheduledTaskTrigger -AtLogOn) -Action $Action -RunLevel Highest -Force | Out-Null
}

Function Unregister-OZOLabTask {
    # Removes the task, if it exists
    If ($null -ne (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue)) {
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
    }
}

Function Wait-OZOLabADWS {
    # Waits for Active Directory Web Services to answer, because the AD cmdlets fail until it does
    Param ([Int32]$TimeoutMinutes = 15)
    $Deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    Do {
        Try {
            Get-ADDomain -Identity "contoso.com" -ErrorAction Stop | Out-Null
            Write-Host "Active Directory Web Services is answering."
            Return
        } Catch {
            Write-Host "Waiting for Active Directory Web Services..."
            Start-Sleep -Seconds 15
        }
    } While ((Get-Date) -lt $Deadline)
    Throw ("Active Directory Web Services didn't answer within " + $TimeoutMinutes + " minutes.")
}

Function Invoke-OZOLabFirstBoot {
    # First stage: base settings, pinned Gallery installs, the event log provider and the forest
    Step-OZOLabAttempt -Stage "1"
    # Register the rerun task first, so a failure below is retried at the next logon
    Register-OZOLabTask
    # Enable Remote Desktop
    Set-ItemProperty -Path "HKLM:\System\CurrentControlSet\Control\Terminal Server" -Name "fDenyTSConnections" -Value 0
    Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp" -Name "UserAuthentication" -Value 1
    # Disable new network window
    & cmd.exe /c reg add "HKLM\System\CurrentControlSet\Control\Network\NewNetworkWindowOff" /f
    # Set Execution Policy; PowerShell reports an error because this process runs with -ExecutionPolicy Bypass, so check the result instead
    Try { Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope LocalMachine -Force } Catch { Write-Host ("Set-ExecutionPolicy reported: " + $_.Exception.Message) }
    If ((Get-ExecutionPolicy -Scope LocalMachine) -ne "RemoteSigned") { Throw "The LocalMachine execution policy isn't RemoteSigned." }
    # Install the pinned modules, then the pinned scripts (their module dependencies are then already present)
    ForEach ($Name in $GalleryModules.Keys) { Install-OZOLabGalleryItem -Type "Module" -Name $Name -Version $GalleryModules[$Name] }
    ForEach ($Name in $GalleryScripts.Keys) { Install-OZOLabGalleryItem -Type "Script" -Name $Name -Version $GalleryScripts[$Name] }
    # Remove any other version of a pinned module (for example one pulled in as an unversioned dependency of a pinned script), and stop if a
    # module outside the pin table was installed, so the stage is retried rather than run with unreviewed code
    $Unpinned = @(Remove-OZOLabUnpinnedModule)
    If ($Unpinned.Count -gt 0) { Throw ("Modules that aren't pinned were installed: " + ($Unpinned -join ", ") + ". Review them, then pin them in this script or remove them.") }
    # Run the OZO Windows Event Log Provider setup script, only if its signature checks out, in its own process
    $EventLogSetupPath = Join-Path -Path $Env:ProgramFiles -ChildPath "WindowsPowerShell\Scripts\ozo-windows-event-log-provider-setup.ps1"
    If ((Test-OZOLabSignature -Path $EventLogSetupPath) -eq $false) {
        Throw ("Refusing to run " + $EventLogSetupPath + ": its signature isn't valid or its signer isn't allowed.")
    }
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $EventLogSetupPath
    If ($LASTEXITCODE -ne 0) { Write-Warning -Message ("The event log provider setup script exited with " + $LASTEXITCODE + ".") }
    # Import the ADDSDeployment module
    Import-Module ADDSDeployment
    # Install the Active Directory Forest
    $Result = Install-ADDSForest -DomainName "contoso.com" -SafeModeAdministratorPassword (ConvertTo-SecureString -AsPlainText -String 'OZOADL@b$ecurePassw0rd' -Force) -DomainMode 7 -DomainNetbiosName "CONTOSO" -ForestMode 7 -InstallDns -NoRebootOnCompletion -Force
    If ([String]$Result.Status -ne "Success") { Throw ("Install-ADDSForest did not succeed: " + $Result.Message) }
    # Record that the forest is installed, so a rerun before the restart doesn't try again
    New-Item -Path $ForestMarker -ItemType File -Force | Out-Null
}

Function Invoke-OZOLabSecondBoot {
    # Second stage: DNS, DHCP, default OUs, the share and the DFS namespace
    Step-OZOLabAttempt -Stage "2"
    # Wait for ADWS, then import the ActiveDirectory module
    Import-Module ActiveDirectory
    Wait-OZOLabADWS
    # Add DNS server reverse lookup zone
    If ($null -eq (Get-DnsServerZone -Name "1.16.172.in-addr.arpa" -ErrorAction SilentlyContinue)) {
        Add-DnsServerPrimaryZone -NetworkID "172.16.1.0/24" -ReplicationScope "Forest"
    }
    # Add DHCP security groups
    & netsh dhcp add securitygroups
    # Authorize the DHCP server in AD
    If ($null -eq (Get-DhcpServerInDC | Where-Object { [String]$_.IPAddress -eq "172.16.1.2" })) {
        Add-DhcpServerInDC -DnsName "dc.contoso.com" -IPAddress "172.16.1.2"
    }
    Set-ItemProperty -Path "registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\ServerManager\Roles\12" -Name ConfigurationState -Value 2
    # Start DHCP later at boot, so AD can confirm its authorization first (the cold-start race)
    & sc.exe config DHCPServer start= delayed-auto
    If ($LASTEXITCODE -ne 0) { Throw ("sc.exe config DHCPServer failed with " + $LASTEXITCODE + ".") }
    # Set DHCP Server v4 DNS settings
    Set-DhcpServerv4DnsSetting -ComputerName "dc.contoso.com" -DynamicUpdates "Always" -DeleteDnsRRonLeaseExpiry $True
    # Add the DHCP Server v4 scope; the pool is 172.16.1.101-254, leaving .1-.100 for static addresses
    $Scope = Get-DhcpServerv4Scope -ScopeId "172.16.1.0" -ErrorAction SilentlyContinue
    If ($null -eq $Scope) {
        Add-DhcpServerv4Scope -Name "Clients" -StartRange "172.16.1.101" -EndRange "172.16.1.254" -SubnetMask "255.255.255.0" -State Active
    } ElseIf ([String]$Scope.StartRange -ne "172.16.1.101" -or [String]$Scope.EndRange -ne "172.16.1.254") {
        Set-DhcpServerv4Scope -ScopeId "172.16.1.0" -StartRange "172.16.1.101" -EndRange "172.16.1.254"
    }
    # Set DHCP Server v4 scope options
    Set-DhcpServerv4OptionValue -OptionID 3 -Value "172.16.1.1" -ScopeId "172.16.1.0" -ComputerName "dc.contoso.com"
    Set-DhcpServerv4OptionValue -DnsDomain "contoso.com" -DnsServer "172.16.1.2"
    # Add the Domain Groups and Domain Users OUs
    ForEach ($OUName in @("Domain Groups", "Domain Users")) {
        If ($null -eq (Get-ADOrganizationalUnit -LDAPFilter ("(ou=" + $OUName + ")") -SearchBase "DC=contoso,DC=com" -SearchScope OneLevel)) {
            New-ADOrganizationalUnit -Name $OUName -Path "DC=contoso,DC=com"
        }
    }
    # Move all default group and user objects to the new OUs (a rerun finds nothing left to move)
    Get-ADObject -Filter * -SearchBase "CN=Users,DC=contoso,DC=com" -SearchScope OneLevel | Where-Object { $_.ObjectClass.ToLower() -eq "group" } | Move-ADObject -TargetPath "OU=Domain Groups,DC=contoso,DC=com"
    Get-ADObject -Filter * -SearchBase "CN=Users,DC=contoso,DC=com" -SearchScope OneLevel | Where-Object { $_.ObjectClass.ToLower() -eq "user" } | Move-ADObject -TargetPath "OU=Domain Users,DC=contoso,DC=com"
    # Create the Share folder
    New-Item -Path "C:\Share" -ItemType Directory -Force | Out-Null
    # Set ACL on the Share folder
    $acl = Get-Acl -Path "C:\Share"
    $acl.SetAccessRuleProtection($true,$true)
    Set-Acl -Path "C:\Share" -AclObject $acl
    # Import NTFSSecurity module (the pinned version)
    Import-Module -Name NTFSSecurity -RequiredVersion $GalleryModules["NTFSSecurity"]
    # Remove write NTFS permission for BuiltIn Users on the Share share; on a rerun there may be nothing to remove, so these don't stop the stage
    Remove-NTFSAccess -Path "C:\Share" -Account "BUILTIN\Users" -AccessRights CreateDirectories -ErrorAction Continue
    Remove-NTFSAccess -Path "C:\Share" -Account "BUILTIN\Users" -AccessRights CreateFiles -ErrorAction Continue
    Remove-NTFSAccess -Path "C:\Share" -Account "BUILTIN\Users" -AccessRights ReadAndExecute -ErrorAction Continue
    # Add read permissions for Domain Users and write permissions Domain Administrators on the Share share
    Add-NTFSAccess -Path "C:\Share" -Account "CONTOSO\Domain Users" -AccessRights "ReadAndExecute" -AccessType "Allow" -AppliesTo "ThisFolderOnly"
    Add-NTFSAccess -Path "C:\Share" -Account "CONTOSO\Domain Admins" -AccessRights "FullControl" -AccessType "Allow" -AppliesTo "ThisFolderSubfoldersAndFiles"
    # Create the SMB share
    If ($null -eq (Get-SmbShare -Name "Share" -ErrorAction SilentlyContinue)) {
        New-SmbShare -FolderEnumerationMode "AccessBased" -FullAccess "NT AUTHORITY\Authenticated Users" -Name "Share" -Path "C:\Share" | Out-Null
    }
    # Make sure DFS Namespaces is installed and running (older ISOs didn't install it), then add the domain-based DFS root
    If ((Get-WindowsFeature -Name FS-DFS-Namespace).Installed -eq $false) {
        Install-WindowsFeature -Name FS-DFS-Namespace -IncludeManagementTools | Out-Null
    }
    Set-Service -Name Dfs -StartupType Automatic
    Start-Service -Name Dfs
    If ($null -eq (Get-DfsnRoot -Path "\\contoso.com\Share" -ErrorAction SilentlyContinue)) {
        New-DfsnRoot -TargetPath "\\dc.contoso.com\Share" -Type "DomainV2" -Path "\\contoso.com\Share" | Out-Null
    }
    # Take the domain's time from public NTP servers rather than the Hyper-V host, if NTP gets out
    Set-OZOLabTimeSource
    # Record that the second stage is done
    New-Item -Path $ConfiguredMarker -ItemType File -Force | Out-Null
}

# MAIN
Start-Transcript -Path (Join-Path -Path $LabDir -ChildPath "oobesystem-synchronous.log") -Append
[Boolean]$Restart = $false
Try {
    # Only Administrators and SYSTEM may change the lab folder (it holds this script and the stage markers); Users may read it
    & icacls.exe $LabDir /inheritance:r /grant:r "*S-1-5-32-544:(OI)(CI)F" "*S-1-5-18:(OI)(CI)F" "*S-1-5-32-545:(OI)(CI)RX" | Out-Null
    If ($LASTEXITCODE -ne 0) { Throw ("icacls failed with " + $LASTEXITCODE + ".") }
    # DomainRole 4 or 5 means this machine is a domain controller
    $DomainRole = (Get-CimInstance -ClassName Win32_ComputerSystem).DomainRole
    If (Test-Path -LiteralPath $ConfiguredMarker -PathType Leaf) {
        # Both stages are done; make sure the task is gone
        Write-Host "The domain controller is already configured; nothing to do."
        Unregister-OZOLabTask
    } ElseIf ((Test-Path -LiteralPath $ForestMarker -PathType Leaf) -and ((Get-Item -LiteralPath $ForestMarker).LastWriteTime -gt (Get-CimInstance -ClassName Win32_OperatingSystem).LastBootUpTime)) {
        # The forest was installed since the last boot, so the restart that finishes promotion hasn't happened yet
        Write-Host "The forest is installed; restarting to finish promotion."
        $Restart = $true
    } ElseIf ($DomainRole -ge 4) {
        # Second boot (or a retry of it)
        Invoke-OZOLabSecondBoot
        Unregister-OZOLabTask
        $Restart = $true
    } Else {
        # First boot (or a retry of it)
        Invoke-OZOLabFirstBoot
        $Restart = $true
    }
} Catch {
    # A stage failed; don't restart, and leave the task so the stage is retried at the next logon
    Write-Error -Message ("OZO AD Lab configuration failed: " + $_.Exception.Message + " To retry, fix the cause and sign out and in again, or run " + (Join-Path -Path $LabDir -ChildPath "oobesystem-synchronous.ps1") + " as Administrator.") -ErrorAction Continue
} Finally {
    # Stop transcript
    Stop-Transcript
}
# Restart the computer when a stage finished
If ($Restart -eq $true) {
    Restart-Computer -Force
}
