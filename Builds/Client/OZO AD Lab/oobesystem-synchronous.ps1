#Requires -RunAsAdministrator
# Configures the lab client at its first logon (FirstLogonCommands, as the local Administrator). It sets the first-logon experience, waits
# for the domain controller and joins contoso.com if the unattended join didn't, installs the pinned Gallery items, runs the signed event
# log provider setup, and restarts with a message that says whether the client joined the domain. The client has no retry: a failed step
# is logged and the build continues.

# Parameters
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Write-Host output goes to the transcript, which is this build''s log; the functions must not write to the pipeline.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'An unattended build step run by Windows Setup at first logon; nobody is there to confirm, and -WhatIf has no meaning here.')]
Param ()

# Pinned PowerShell Gallery versions (see PaulBlart M2). Bump deliberately and test; never float.
$GalleryModules = [Ordered]@{
    "OZO"       = "1.8.0"
    "OZOLogger" = "1.1.0"
}
$GalleryScripts = [Ordered]@{
    "ozo-windows-event-log-provider-setup" = "1.0.1"
}
# Code-signing certificates allowed to sign the scripts this build runs (subject and issuer must both match)
$AllowedSigners = @(
    @{ Subject = "CN=Lievertz Andrew Hubert, O=Lievertz Andrew Hubert, S=Colorado, C=US"; Issuer = "CN=Sectigo Public Code Signing CA R36, O=Sectigo Limited, C=GB" },
    @{ Subject = "CN=Andrew Lievertz, O=Andrew Lievertz, L=Denver, S=Colorado, C=US"; Issuer = "CN=SSL.com Code Signing Intermediate CA RSA R1, O=SSL Corp, L=Houston, S=Texas, C=US" }
)
# The lab domain, and how long to wait for its domain controller (it may still be finishing its own setup)
$DomainName        = "contoso.com"
$DomainWaitMinutes = 45
# Pinned NuGet package provider version, as in specialize-synchronous.ps1 (see PaulBlart M2); bump both together, never float
$NuGetProviderVersion = "2.8.5.208"

# FUNCTIONS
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

Function Get-OZOLabRestartPlan {
    # Returns the restart message and delay: one minute after a clean join, ten minutes (time to read the message and cancel) when the
    # client didn't join; "finished with errors" when a step failed
    Param ([Parameter(Mandatory = $true)][Boolean]$Joined, [Parameter(Mandatory = $true)][Boolean]$HadErrors)
    [String]$Finished = "finished"
    If ($HadErrors -eq $true) { $Finished = "finished with errors" }
    If ($Joined -eq $true) {
        Return [PSCustomObject]@{ Seconds = 60; Message = ("OZO AD Lab client setup is " + $Finished + ", and this computer joined " + $DomainName + ". Restarting in 60 seconds.") }
    }
    Return [PSCustomObject]@{ Seconds = 600; Message = ("OZO AD Lab client setup is " + $Finished + ", but this computer did NOT join " + $DomainName + ". The log and the command to fix it are in C:\ProgramData\OZO AD Lab\oobesystem-synchronous.log. To stop the restart, run: shutdown /a") }
}

Function Set-OZOLabRegistryValue {
    # Sets a DWORD registry value, creating the key if needed, unless it already has that value
    Param (
        [Parameter(Mandatory = $true)][String]$Path,
        [Parameter(Mandatory = $true)][String]$Name,
        [Parameter(Mandatory = $true)][Int32]$Value
    )
    If ((Test-Path -LiteralPath $Path) -eq $false) {
        New-Item -Path $Path -Force | Out-Null
    }
    $Current = Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue
    If ($null -eq $Current -or [Int32]$Current.$Name -ne $Value) {
        Set-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -Type DWord
    }
}

Function Test-OZOLabAddress {
    # Returns $true when an adapter has a usable IPv4 address (not loopback and not 169.254.x.x, which Windows assigns when DHCP doesn't answer)
    Return (@(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notlike "169.254.*" -and $_.IPAddress -ne "127.0.0.1" }).Count -gt 0)
}

Function Wait-OZOLabDomainController {
    # Waits until a domain controller for the lab domain answers, renewing the DHCP lease while the client has no address; returns $true if
    # one answered before the deadline
    $Deadline = (Get-Date).AddMinutes($DomainWaitMinutes)
    Do {
        # Determine if the client has no usable address yet; the DC is also the DHCP server, so ask again
        If ((Test-OZOLabAddress) -eq $false) {
            Write-Host "No DHCP address yet; renewing the lease."
            & ipconfig.exe /renew | Out-Null
        }
        # Ask the domain locator for a domain controller; /force skips its cache, so the first poll after a lease doesn't reuse an earlier failure
        & nltest.exe ("/dsgetdc:" + $DomainName) /force | Out-Null
        If ($LASTEXITCODE -eq 0) {
            Write-Host ("A domain controller for " + $DomainName + " answered.")
            Return $true
        }
        Write-Host ("Waiting for a domain controller for " + $DomainName + "...")
        Start-Sleep -Seconds 20
    } While ((Get-Date) -lt $Deadline)
    Return $false
}

# MAIN
# Start transcript
Start-Transcript -Path "C:\ProgramData\OZO AD Lab\oobesystem-synchronous.log"
# Enable Remote Desktop
Set-ItemProperty -Path "HKLM:\System\CurrentControlSet\Control\Terminal Server" -Name "fDenyTSConnections" -Value 0
Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp" -Name "UserAuthentication" -Value 1
# Disable New Network Window
& cmd.exe /c reg add "HKLM\System\CurrentControlSet\Control\Network\NewNetworkWindowOff" /f
# First-logon experience for every account that signs in later: no privacy settings page, no first-logon animation, no Edge first-run pages
Set-OZOLabRegistryValue -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\OOBE" -Name "DisablePrivacyExperience" -Value 1
Set-OZOLabRegistryValue -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" -Name "EnableFirstLogonAnimation" -Value 0
Set-OZOLabRegistryValue -Path "HKLM:\SOFTWARE\Policies\Microsoft\Edge" -Name "HideFirstRunExperience" -Value 1
# Wait for the domain controller before anything that needs the network; the DC is the lab's DHCP server, so until it answers there is no
# address and no internet
[Boolean]$DomainControllerFound = Wait-OZOLabDomainController
[Boolean]$Joined = [Boolean](Get-CimInstance -ClassName Win32_ComputerSystem).PartOfDomain
# Record whether any later step fails, for the restart message
[Boolean]$HadErrors = $false
# Determine if the unattended join (specialize pass) didn't join the domain; it fails silently when the DC isn't ready
If ($Joined -eq $true) {
    Write-Host ("Already in " + $DomainName + " (unattended join).")
} Else {
    If ($DomainControllerFound -eq $true) {
        # Join now; the restart at the end finishes it. The lab password is public by design
        Try {
            $Credential = New-Object -TypeName System.Management.Automation.PSCredential -ArgumentList ("CONTOSO\Administrator", (ConvertTo-SecureString -String 'OZOADL@b$ecurePassw0rd' -AsPlainText -Force))
            Add-Computer -DomainName $DomainName -Credential $Credential -Force -ErrorAction Stop
            $Joined = $true
            Write-Host ("Joined " + $DomainName + " with Add-Computer, because the unattended join hadn't.")
        } Catch {
            Write-Error -Message ("Unable to join " + $DomainName + ": " + $_.Exception.Message) -ErrorAction Continue
        }
    } Else {
        Write-Error -Message ("No domain controller for " + $DomainName + " answered within " + $DomainWaitMinutes + " minutes, so this client isn't in the domain. Start the domain controller and wait until its setup finishes, then run this in an elevated PowerShell on the client: Add-Computer -DomainName " + $DomainName + " -Credential CONTOSO\Administrator -Restart") -ErrorAction Continue
    }
}
# Install the pinned NuGet provider again: the specialize pass fails silently when the VMs start together and there is no lease yet, and
# Install-Module would then bootstrap an unpinned NuGet provider
If ($null -eq (Get-PackageProvider -ListAvailable -Name NuGet -ErrorAction SilentlyContinue | Where-Object { $_.Version -eq [Version]$NuGetProviderVersion })) {
    Try {
        Install-PackageProvider -Name NuGet -RequiredVersion $NuGetProviderVersion -Force -ErrorAction Stop | Out-Null
    } Catch {
        Write-Error -Message ("Unable to install the NuGet provider " + $NuGetProviderVersion + ": " + $_.Exception.Message) -ErrorAction Continue
        $HadErrors = $true
    }
}
# Install the pinned modules, then the pinned scripts, unless that exact version is already installed
ForEach ($Name in $GalleryModules.Keys) {
    If ($null -eq (Get-Module -ListAvailable -Name $Name | Where-Object { $_.Version -eq [Version]$GalleryModules[$Name] })) {
        Try {
            Install-Module -Name $Name -RequiredVersion $GalleryModules[$Name] -Repository "PSGallery" -Force -ErrorAction Stop
        } Catch {
            Write-Error -Message ("Unable to install " + $Name + " " + $GalleryModules[$Name] + ": " + $_.Exception.Message) -ErrorAction Continue
            $HadErrors = $true
        }
    }
}
ForEach ($Name in $GalleryScripts.Keys) {
    If ($null -eq (Get-InstalledScript -Name $Name -RequiredVersion $GalleryScripts[$Name] -ErrorAction SilentlyContinue)) {
        Try {
            Install-Script -Name $Name -RequiredVersion $GalleryScripts[$Name] -Repository "PSGallery" -Force -ErrorAction Stop
        } Catch {
            Write-Error -Message ("Unable to install " + $Name + " " + $GalleryScripts[$Name] + ": " + $_.Exception.Message) -ErrorAction Continue
            $HadErrors = $true
        }
    }
}
# Remove other versions of the pinned modules, and report modules outside the pin table (the client has no retry, so this is an error, not a stop)
$Unpinned = @(Remove-OZOLabUnpinnedModule)
If ($Unpinned.Count -gt 0) {
    Write-Error -Message ("Modules that aren't pinned were installed: " + ($Unpinned -join ", ") + ".") -ErrorAction Continue
    $HadErrors = $true
}
# Run the OZO Windows Event Log Provider setup script, only if its signature checks out, in its own process
$EventLogSetupPath = Join-Path -Path $Env:ProgramFiles -ChildPath "WindowsPowerShell\Scripts\ozo-windows-event-log-provider-setup.ps1"
If ((Test-OZOLabSignature -Path $EventLogSetupPath) -eq $true) {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $EventLogSetupPath
    If ($LASTEXITCODE -ne 0) {
        Write-Error -Message ("The event log provider setup script exited with " + $LASTEXITCODE + ".") -ErrorAction Continue
        $HadErrors = $true
    }
} Else {
    Write-Error -Message ("Refusing to run " + $EventLogSetupPath + ": it's missing, its signature isn't valid or its signer isn't allowed.") -ErrorAction Continue
    $HadErrors = $true
}
# Say what happens next, in the transcript and on screen
$RestartPlan = Get-OZOLabRestartPlan -Joined $Joined -HadErrors $HadErrors
Write-Host $RestartPlan.Message
# Stop transcript
Stop-Transcript
# Restart with a visible message; fall back to an immediate restart if shutdown.exe fails
& shutdown.exe /r /t $RestartPlan.Seconds /c $RestartPlan.Message
If ($LASTEXITCODE -ne 0) {
    Restart-Computer -Force
}
