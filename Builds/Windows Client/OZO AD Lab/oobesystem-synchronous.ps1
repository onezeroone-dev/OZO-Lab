#Requires -RunAsAdministrator

<#
    .SYNOPSIS
    Configures the lab client at its first logon.
    .DESCRIPTION
    Windows Setup runs this script at the first logon (FirstLogonCommands), as the local Administrator. It sets the first-logon experience, waits for the domain controller and joins contoso.com if the unattended join didn't, installs the pinned Gallery items, runs the signed event log provider setup, and restarts with a message that says whether the client joined the domain. A client that joined restarts once more, about three minutes after that startup, through a one-shot scheduled task that removes itself. The client has no retry: a failed step is logged and the build continues.
#>

# Parameters
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Write-Host output goes to the transcript, which is this build''s log; the functions must not write to the pipeline.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'An unattended build step run by Windows Setup at first logon; nobody is there to confirm, and -WhatIf has no meaning here.')]
Param ()

# Set the pinned PowerShell Gallery versions; bump them deliberately and test, never float
$GalleryModules = [Ordered]@{
    "OZO"       = "1.10.0"
    "OZOLogger" = "1.2.1"
}
$GalleryScripts = [Ordered]@{
    "ozo-windows-event-log-provider-setup" = "1.1.0"
}
# Set the code-signing certificates allowed to sign the scripts this build runs; subject and issuer must both match
$AllowedSigners = @(
    @{ Subject = "CN=Lievertz Andrew Hubert, O=Lievertz Andrew Hubert, S=Colorado, C=US"; Issuer = "CN=Sectigo Public Code Signing CA R36, O=Sectigo Limited, C=GB" },
    @{ Subject = "CN=Andrew Lievertz, O=Andrew Lievertz, L=Denver, S=Colorado, C=US"; Issuer = "CN=SSL.com Code Signing Intermediate CA RSA R1, O=SSL Corp, L=Houston, S=Texas, C=US" }
)
# Set the lab domain, and how long to wait for its domain controller, which may still be finishing its own setup
$DomainName        = "contoso.com"
$DomainWaitMinutes = 45
# Set the pinned NuGet package provider version, as in specialize-synchronous.ps1; bump both together, never float
$NuGetProviderVersion = "2.8.5.208"
# Set the one-shot final restart task and its marker
$FinalRestartTaskName = "OZO AD Lab Final Restart"
$FinalRestartMarker   = "C:\ProgramData\OZO AD Lab\final-restart-registered.done"

# FUNCTIONS
# Test-OZOLabSignature function
Function Test-OZOLabSignature {
    # Returns $true only when the file has a valid Authenticode signature from an allowed signer
    # Parameters
    Param ([Parameter(Mandatory = $true)][String]$Path)
    # Determine if the file is missing
    If ((Test-Path -LiteralPath $Path -PathType Leaf) -eq $false) {
        # File is missing; warn and return false
        Write-Warning -Message ($Path + " doesn't exist.")
        Return $false
    }
    # Get the signature
    $Signature = Get-AuthenticodeSignature -FilePath $Path
    # Determine if the signature is not valid
    If ($Signature.Status -ne "Valid") {
        # Signature is not valid; warn and return false
        Write-Warning -Message ("Signature status for " + $Path + " is " + $Signature.Status + ".")
        Return $false
    }
    # Iterate over the allowed signers
    ForEach ($Signer in $AllowedSigners) {
        # Determine if the subject and issuer match this signer
        If ($Signature.SignerCertificate.Subject -ceq $Signer.Subject -and $Signature.SignerCertificate.Issuer -ceq $Signer.Issuer) {
            # Signer is allowed; return true
            Return $true
        }
    }
    # No signer matches; warn and return false
    Write-Warning -Message ("Signer " + $Signature.SignerCertificate.Subject + " (issuer " + $Signature.SignerCertificate.Issuer + ") is not on the allowlist.")
    Return $false
}

# Remove-OZOLabUnpinnedModule function
Function Remove-OZOLabUnpinnedModule {
    # Removes any other version of a pinned module that PowerShellGet installed, such as one pulled in as a dependency, so the build loads the pinned version; returns the names of installed modules that aren't pinned at all
    # Iterate over the pinned modules; remove every other version that PowerShellGet installed
    ForEach ($Name in $GalleryModules.Keys) {
        Get-InstalledModule -Name $Name -AllVersions -ErrorAction SilentlyContinue | Where-Object { [Version][String]$_.Version -ne [Version]$GalleryModules[$Name] } | ForEach-Object {
            Write-Warning -Message ("Removing unpinned version " + $_.Version + " of " + $Name + ".")
            Uninstall-Module -Name $Name -RequiredVersion $_.Version -Force
        }
        # Warn about any other version that PowerShellGet can't remove, because it was installed some other way
        Get-Module -ListAvailable -Name $Name | Where-Object { $_.Version -ne [Version]$GalleryModules[$Name] } | ForEach-Object { Write-Warning -Message ("Unpinned version " + $_.Version + " of " + $Name + " is installed at " + $_.ModuleBase + ".") }
    }
    # Return the names of modules PowerShellGet installed that aren't in the pin table: dependencies that an unpinned version pulled in
    Return @(Get-InstalledModule -ErrorAction SilentlyContinue | Where-Object { @($GalleryModules.Keys) -notcontains $_.Name } | ForEach-Object { [String]$_.Name } | Sort-Object -Unique)
}

# Get-OZOLabMachinePath function
Function Get-OZOLabMachinePath {
    # Returns the machine Path environment variable; a function of its own, so the tests can replace it
    Return [Environment]::GetEnvironmentVariable("Path", "Machine")
}

# Set-OZOLabMachinePath function
Function Set-OZOLabMachinePath {
    # Sets the machine Path environment variable; a function of its own, so the tests can replace it and never write the real one
    # Parameters
    Param ([Parameter(Mandatory = $true)][String]$Value)
    [Environment]::SetEnvironmentVariable("Path", $Value, "Machine")
}

# Install-OZOLabGalleryScript function
Function Install-OZOLabGalleryScript {
    # Installs one pinned script from the PowerShell Gallery without its dependencies, because Install-Script and Save-Script resolve its unversioned RequiredModules to the latest Gallery release even when a pinned version is installed (OZOLogger 1.2.0 broke the build that way on 2026-12-08); downloads the exact package, checks its id, version and signature, copies the script to the AllUsers scripts folder and adds that folder to the machine Path; throws on any failure, and the pinned modules are installed separately
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][String]$Name,
        [Parameter(Mandatory = $true)][String]$Version
    )
    # Set the AllUsers scripts folder and the script's path there
    $ScriptsDir = Join-Path -Path $Env:ProgramFiles -ChildPath "WindowsPowerShell\Scripts"
    $Destination = Join-Path -Path $ScriptsDir -ChildPath ($Name + ".ps1")
    # Determine if the pinned version is already there with a good signature
    If ((Test-Path -LiteralPath $Destination -PathType Leaf) -eq $true -and [String](Test-ScriptFileInfo -LiteralPath $Destination -ErrorAction SilentlyContinue).Version -eq $Version -and (Test-OZOLabSignature -Path $Destination) -eq $true) {
        # Pinned version is there; say so
        Write-Host ("Script " + $Name + " " + $Version + " is already installed.")
        Return
    }
    # Set the working folder; determine if one is left from an earlier attempt and remove it, then create it empty
    $WorkDir = Join-Path -Path $Env:TEMP -ChildPath ("OZOLab-" + $Name + "-" + $Version)
    If ((Test-Path -LiteralPath $WorkDir) -eq $true) { Remove-Item -LiteralPath $WorkDir -Recurse -Force -ErrorAction Stop }
    New-Item -ItemType Directory -Path $WorkDir -ErrorAction Stop | Out-Null
    # Try to download, check and copy the script; remove the working folder whatever happens
    Try {
        # Download the exact package version from the PowerShell Gallery and expand it
        $Package = Join-Path -Path $WorkDir -ChildPath "package.zip"
        Invoke-WebRequest -Uri ("https://www.powershellgallery.com/api/v2/package/" + $Name + "/" + $Version) -OutFile $Package -UseBasicParsing -ErrorAction Stop
        Expand-Archive -LiteralPath $Package -DestinationPath (Join-Path -Path $WorkDir -ChildPath "content") -ErrorAction Stop
        # Read the package manifest; determine if its id and version aren't the pinned ones and throw
        [Xml]$Nuspec = Get-Content -LiteralPath (Join-Path -Path $WorkDir -ChildPath ("content\" + $Name + ".nuspec")) -Raw -ErrorAction Stop
        If ($Nuspec.package.metadata.id -ne $Name -or $Nuspec.package.metadata.version -ne $Version) { Throw ("The Gallery package for " + $Name + " " + $Version + " is " + $Nuspec.package.metadata.id + " " + $Nuspec.package.metadata.version + ".") }
        # Determine if the script's signature doesn't check out; throw before copying it
        $Source = Join-Path -Path $WorkDir -ChildPath ("content\" + $Name + ".ps1")
        If ((Test-OZOLabSignature -Path $Source) -eq $false) { Throw ("Refusing to install " + $Name + " " + $Version + ": its signature isn't valid or its signer isn't allowed.") }
        # Copy the script to the AllUsers scripts folder
        New-Item -ItemType Directory -Path $ScriptsDir -Force -ErrorAction Stop | Out-Null
        Copy-Item -LiteralPath $Source -Destination $Destination -Force -ErrorAction Stop
        # Success; say so
        Write-Host ("Installed script " + $Name + " " + $Version + " without its dependencies.")
    } Finally {
        # Remove the working folder
        Remove-Item -LiteralPath $WorkDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    # Read the machine Path; determine if the scripts folder is missing from it, as Install-Script would have added it, and add it
    $MachinePath = Get-OZOLabMachinePath
    If (@($MachinePath -split ";") -notcontains $ScriptsDir) { Set-OZOLabMachinePath -Value ($MachinePath.TrimEnd(";") + ";" + $ScriptsDir) }
}

# Get-OZOLabRestartPlan function
Function Get-OZOLabRestartPlan {
    # Returns the restart message and delay: one minute (and, when the final restart is registered, a note that one more follows) after a clean join, or ten minutes (time to read the message and cancel) when the client didn't join; the message says "finished with errors" when a step failed
    # Parameters
    Param ([Parameter(Mandatory = $true)][Boolean]$Joined, [Parameter(Mandatory = $true)][Boolean]$HadErrors, [Boolean]$FinalRestart = $false)
    # Set the outcome word
    [String]$Finished = "finished"
    # Determine if a step failed; say so
    If ($HadErrors -eq $true) { $Finished = "finished with errors" }
    # Set the note about one more restart; determine if one follows and add it
    [String]$Then = ""
    If ($FinalRestart -eq $true) { $Then = ", and once more about three minutes after that startup, so the domain join and Group Policy settle" }
    # Determine if the client joined
    If ($Joined -eq $true) {
        # Client joined; restart in one minute
        Return [PSCustomObject]@{ Seconds = 60; Message = ("OZO AD Lab client setup is " + $Finished + ", and this computer joined " + $DomainName + ". Restarting in 60 seconds" + $Then + ".") }
    }
    # Client didn't join; restart in ten minutes, with where to find the fix
    Return [PSCustomObject]@{ Seconds = 600; Message = ("OZO AD Lab client setup is " + $Finished + ", but this computer did NOT join " + $DomainName + ". The log and the command to fix it are in C:\ProgramData\OZO AD Lab\oobesystem-synchronous.log. To stop the restart, run: shutdown /a") }
}

# Register-OZOLabFinalRestart function
Function Register-OZOLabFinalRestart {
    # Registers a one-shot startup task that restarts the client once more after the restart at the end of this script, so the domain join and computer Group Policy settle before first use; the task removes itself before it restarts, and a marker makes sure it is registered only once, even if this script runs again; returns $true when the task is registered (a rerun after it has run returns $false)
    # Determine if the final restart was registered before; say so and return whether its task is still waiting
    If ((Test-Path -LiteralPath $FinalRestartMarker -PathType Leaf) -eq $true) { Write-Host "The final restart was registered before; not registering it again."; Return ($null -ne (Get-ScheduledTask -TaskName $FinalRestartTaskName -ErrorAction SilentlyContinue)) }
    # Build the task's command: remove the task first, so it can never run twice, then restart with a visible message
    $Command = "Unregister-ScheduledTask -TaskName '" + $FinalRestartTaskName + "' -Confirm:`$false; & shutdown.exe /r /t 60 /c 'OZO AD Lab: one last restart so the domain join and Group Policy settle. Restarting in 60 seconds.'"
    $Action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument ("-NoProfile -ExecutionPolicy Bypass -EncodedCommand " + [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($Command)))
    # Run it as SYSTEM two minutes after the next startup, whether or not anyone logs on
    $Trigger = New-ScheduledTaskTrigger -AtStartup
    $Trigger.Delay = "PT2M"
    Register-ScheduledTask -TaskName $FinalRestartTaskName -Trigger $Trigger -Action $Action -User "SYSTEM" -RunLevel Highest -Force -ErrorAction Stop | Out-Null
    # Record that it was registered
    New-Item -Path $FinalRestartMarker -ItemType File -Force | Out-Null
    Write-Host "Registered one more restart after the next startup."
    Return $true
}

# Set-OZOLabRegistryValue function
Function Set-OZOLabRegistryValue {
    # Sets a DWORD registry value, creating the key if needed, unless it already has that value
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][String]$Path,
        [Parameter(Mandatory = $true)][String]$Name,
        [Parameter(Mandatory = $true)][Int32]$Value
    )
    # Determine if the key is missing
    If ((Test-Path -LiteralPath $Path) -eq $false) {
        # Key is missing; create it
        New-Item -Path $Path -Force | Out-Null
    }
    # Read the current value
    $Current = Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue
    # Determine if the value is missing or different
    If ($null -eq $Current -or [Int32]$Current.$Name -ne $Value) {
        # Value is missing or different; set it
        Set-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -Type DWord
    }
}

# Test-OZOLabAddress function
Function Test-OZOLabAddress {
    # Returns $true when an adapter has a usable IPv4 address (not loopback and not 169.254.x.x, which Windows assigns when DHCP doesn't answer)
    # Return whether any adapter has a usable address
    Return (@(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notlike "169.254.*" -and $_.IPAddress -ne "127.0.0.1" }).Count -gt 0)
}

# Wait-OZOLabDomainController function
Function Wait-OZOLabDomainController {
    # Waits until a domain controller for the lab domain answers, renewing the DHCP lease while the client has no address; returns $true if one answered before the deadline
    # Set the deadline
    $Deadline = (Get-Date).AddMinutes($DomainWaitMinutes)
    # Iterate until a domain controller answers or the deadline passes
    Do {
        # Determine if the client has no usable address yet; the DC is also the DHCP server, so ask again
        If ((Test-OZOLabAddress) -eq $false) {
            # No usable address; renew the lease
            Write-Host "No DHCP address yet; renewing the lease."
            & ipconfig.exe /renew | Out-Null
        }
        # Ask the domain locator for a domain controller; /force skips its cache, so the first poll after a lease doesn't reuse an earlier failure
        & nltest.exe ("/dsgetdc:" + $DomainName) /force | Out-Null
        # Determine if a domain controller answered
        If ($LASTEXITCODE -eq 0) {
            # Domain controller answered; return true
            Write-Host ("A domain controller for " + $DomainName + " answered.")
            Return $true
        }
        # No answer yet; wait and try again
        Write-Host ("Waiting for a domain controller for " + $DomainName + "...")
        Start-Sleep -Seconds 20
    } While ((Get-Date) -lt $Deadline)
    # Deadline passed; return false
    Return $false
}

# MAIN
# Start the transcript
Start-Transcript -Path "C:\ProgramData\OZO AD Lab\oobesystem-synchronous.log"
# Enable Remote Desktop
Set-ItemProperty -Path "HKLM:\System\CurrentControlSet\Control\Terminal Server" -Name "fDenyTSConnections" -Value 0
Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp" -Name "UserAuthentication" -Value 1
# Disable the new network window
& cmd.exe /c reg add "HKLM\System\CurrentControlSet\Control\Network\NewNetworkWindowOff" /f
# First-logon experience for every account that signs in later: no privacy settings page, no first-logon animation, no Edge first-run pages
Set-OZOLabRegistryValue -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\OOBE" -Name "DisablePrivacyExperience" -Value 1
Set-OZOLabRegistryValue -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" -Name "EnableFirstLogonAnimation" -Value 0
Set-OZOLabRegistryValue -Path "HKLM:\SOFTWARE\Policies\Microsoft\Edge" -Name "HideFirstRunExperience" -Value 1
# Wait for the domain controller before anything that needs the network; the DC is the lab's DHCP server, so until it answers there is no address and no internet
[Boolean]$DomainControllerFound = Wait-OZOLabDomainController
# Find out whether the client is already in the domain
[Boolean]$Joined = [Boolean](Get-CimInstance -ClassName Win32_ComputerSystem).PartOfDomain
# Record whether any later step fails, for the restart message
[Boolean]$HadErrors = $false
# Determine if the unattended join (specialize pass) joined the domain; it fails silently when the DC isn't ready
If ($Joined -eq $true) {
    # Client is in the domain; say so
    Write-Host ("Already in " + $DomainName + " (unattended join).")
} Else {
    # Client isn't in the domain; determine if a domain controller answered
    If ($DomainControllerFound -eq $true) {
        # Domain controller answered; try to join now, and the restart at the end finishes it; the lab password is public by design
        Try {
            $Credential = New-Object -TypeName System.Management.Automation.PSCredential -ArgumentList ("CONTOSO\Administrator", (ConvertTo-SecureString -String 'OZOADL@b$ecurePassw0rd' -AsPlainText -Force))
            Add-Computer -DomainName $DomainName -Credential $Credential -Force -ErrorAction Stop
            $Joined = $true
            Write-Host ("Joined " + $DomainName + " with Add-Computer, because the unattended join hadn't.")
            # Success
        } Catch {
            # Failure; log the error
            Write-Error -Message ("Unable to join " + $DomainName + ": " + $_.Exception.Message) -ErrorAction Continue
        }
    } Else {
        # No domain controller answered; log the error and the manual join command
        Write-Error -Message ("No domain controller for " + $DomainName + " answered within " + $DomainWaitMinutes + " minutes, so this client isn't in the domain. Start the domain controller and wait until its setup finishes, then run this in an elevated PowerShell on the client: Add-Computer -DomainName " + $DomainName + " -Credential CONTOSO\Administrator -Restart") -ErrorAction Continue
    }
}
# Determine if the pinned NuGet provider is missing; the specialize pass fails silently when the VMs start together and there is no lease yet, and Install-Module would then bootstrap an unpinned provider
If ($null -eq (Get-PackageProvider -ListAvailable -Name NuGet -ErrorAction SilentlyContinue | Where-Object { $_.Version -eq [Version]$NuGetProviderVersion })) {
    # Provider is missing; try to install it
    Try {
        Install-PackageProvider -Name NuGet -RequiredVersion $NuGetProviderVersion -Force -ErrorAction Stop | Out-Null
        # Success
    } Catch {
        # Failure; log the error and record it
        Write-Error -Message ("Unable to install the NuGet provider " + $NuGetProviderVersion + ": " + $_.Exception.Message) -ErrorAction Continue
        $HadErrors = $true
    }
}
# Iterate over the pinned modules; install each unless that exact version is already installed
ForEach ($Name in $GalleryModules.Keys) {
    # Determine if the pinned version is missing
    If ($null -eq (Get-Module -ListAvailable -Name $Name | Where-Object { $_.Version -eq [Version]$GalleryModules[$Name] })) {
        # Version is missing; try to install it
        Try {
            Install-Module -Name $Name -RequiredVersion $GalleryModules[$Name] -Repository "PSGallery" -Force -ErrorAction Stop
            # Success
        } Catch {
            # Failure; log the error and record it
            Write-Error -Message ("Unable to install " + $Name + " " + $GalleryModules[$Name] + ": " + $_.Exception.Message) -ErrorAction Continue
            $HadErrors = $true
        }
    }
}
# Iterate over the pinned scripts; install each without its dependencies, unless that exact version is already installed
ForEach ($Name in $GalleryScripts.Keys) {
    # Try to install the pinned version
    Try {
        Install-OZOLabGalleryScript -Name $Name -Version $GalleryScripts[$Name]
        # Success
    } Catch {
        # Failure; log the error and record it
        Write-Error -Message ("Unable to install " + $Name + " " + $GalleryScripts[$Name] + ": " + $_.Exception.Message) -ErrorAction Continue
        $HadErrors = $true
    }
}
# Remove other versions of the pinned modules, and report modules outside the pin table (the client has no retry, so this is an error, not a stop)
$Unpinned = @(Remove-OZOLabUnpinnedModule)
# Determine if any unpinned module was installed
If ($Unpinned.Count -gt 0) {
    # Unpinned module installed; log the error and record it
    Write-Error -Message ("Modules that aren't pinned were installed: " + ($Unpinned -join ", ") + ".") -ErrorAction Continue
    $HadErrors = $true
}
# Run the OZO Windows Event Log Provider setup script, only if its signature checks out, in its own process
$EventLogSetupPath = Join-Path -Path $Env:ProgramFiles -ChildPath "WindowsPowerShell\Scripts\ozo-windows-event-log-provider-setup.ps1"
# Determine if the signature checks out
If ((Test-OZOLabSignature -Path $EventLogSetupPath) -eq $true) {
    # Signature checks out; run the setup script in its own process
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $EventLogSetupPath
    # Determine if the setup script failed
    If ($LASTEXITCODE -ne 0) {
        # Setup script failed; log the error and record it
        Write-Error -Message ("The event log provider setup script exited with " + $LASTEXITCODE + ".") -ErrorAction Continue
        $HadErrors = $true
    }
} Else {
    # Signature doesn't check out; log the error and record it
    Write-Error -Message ("Refusing to run " + $EventLogSetupPath + ": it's missing, its signature isn't valid or its signer isn't allowed.") -ErrorAction Continue
    $HadErrors = $true
}
# Control variable; no final restart unless one is registered
[Boolean]$FinalRestart = $false
# Determine if the client joined; register one more restart after the next startup (a client that didn't join gets none: it is joined by hand with Add-Computer -Restart)
If ($Joined -eq $true) {
    # Client joined; try to register it
    Try {
        $FinalRestart = [Boolean](Register-OZOLabFinalRestart)
        # Success
    } Catch {
        # Failure; log the error and record it
        Write-Error -Message ("Unable to register the final restart: " + $_.Exception.Message) -ErrorAction Continue
        $HadErrors = $true
    }
}
# Say what happens next, in the transcript and on screen
$RestartPlan = Get-OZOLabRestartPlan -Joined $Joined -HadErrors $HadErrors -FinalRestart $FinalRestart
Write-Host $RestartPlan.Message
# Stop the transcript
Stop-Transcript
# Restart with a visible message
& shutdown.exe /r /t $RestartPlan.Seconds /c $RestartPlan.Message
# Determine if the shutdown command failed
If ($LASTEXITCODE -ne 0) {
    # Shutdown command failed; restart now
    Restart-Computer -Force
}
