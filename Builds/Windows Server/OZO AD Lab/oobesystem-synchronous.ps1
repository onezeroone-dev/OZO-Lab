#Requires -RunAsAdministrator

<#
    .SYNOPSIS
    Configures the lab domain controller in two stages, at logon.
    .DESCRIPTION
    Windows Setup runs this script at the first logon (FirstLogonCommands); the scheduled task it registers runs it again at each later logon until the second stage finishes. The stage is chosen from the computer's domain role and from marker files, not from the transcript, and every step checks before it changes anything, so a rerun after a failed or repeated boot is safe. A failed stage leaves the task in place (no restart) and is retried at the next logon, at most $MaxAttempts times.
#>

# Parameters
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Write-Host output goes to the transcript, which is this build''s log; the functions must not write to the pipeline.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'An unattended build step run by Windows Setup at first logon; nobody is there to confirm, and -WhatIf has no meaning here.')]
Param ()

# Stop on any error, so a failed step fails its stage instead of being skipped
$ErrorActionPreference = "Stop"
# Set the paths, names and limits
$LabDir           = "C:\ProgramData\OZO AD Lab"
$TaskName         = "OZO AD Lab OOBE System Second Boot"
$ForestMarker     = Join-Path -Path $LabDir -ChildPath "stage-1-forest-installed.done"
$ConfiguredMarker = Join-Path -Path $LabDir -ChildPath "stage-2-configured.done"
$MaxAttempts      = 3
# Set the pinned PowerShell Gallery versions; bump them deliberately and test, never float, and keep NTFSSecurity on 4.2.6 until 5.0.0 is reviewed
$GalleryModules = [Ordered]@{
    "DSACL"        = "1.0.0"
    "ImportExcel"  = "7.8.10"
    "NTFSSecurity" = "4.2.6"
    "OZO"          = "1.10.0"
    "OZOAD"        = "1.1.1"
    "OZOFiles"     = "1.3.0"
    "OZOLogger"    = "1.2.1"
    "OZOStrings"   = "1.5.0"
}
$GalleryScripts = [Ordered]@{
    "ozo-ad-manage-delegations"            = "1.0.1"
    "ozo-ad-manage-directory-objects"      = "1.0.1"
    "ozo-windows-event-log-provider-setup" = "1.1.0"
}
# Set the code-signing certificates allowed to sign the scripts this build runs; subject and issuer must both match
$AllowedSigners = @(
    @{ Subject = "CN=Lievertz Andrew Hubert, O=Lievertz Andrew Hubert, S=Colorado, C=US"; Issuer = "CN=Sectigo Public Code Signing CA R36, O=Sectigo Limited, C=GB" },
    @{ Subject = "CN=Andrew Lievertz, O=Andrew Lievertz, L=Denver, S=Colorado, C=US"; Issuer = "CN=SSL.com Code Signing Intermediate CA RSA R1, O=SSL Corp, L=Houston, S=Texas, C=US" }
)

# FUNCTIONS
# Install-OZOLabGalleryItem function
Function Install-OZOLabGalleryItem {
    # Installs one pinned module or script from the PowerShell Gallery, unless that exact version is already installed
    # Parameters
    Param (
        [Parameter(Mandatory = $true)][ValidateSet("Module", "Script")][String]$Type,
        [Parameter(Mandatory = $true)][String]$Name,
        [Parameter(Mandatory = $true)][String]$Version
    )
    # Determine if the item is a module
    If ($Type -eq "Module") {
        # Item is a module; determine if that exact version is already installed
        If ($null -ne (Get-Module -ListAvailable -Name $Name | Where-Object { $_.Version -eq [Version]$Version })) {
            # Version is installed; say so
            Write-Host ("Module " + $Name + " " + $Version + " is already installed.")
        } Else {
            # Version is not installed; install it
            Install-Module -Name $Name -RequiredVersion $Version -Repository "PSGallery" -Force
        }
    } Else {
        # Item is a script; install it without its dependencies, unless that exact version is already installed
        Install-OZOLabGalleryScript -Name $Name -Version $Version
    }
}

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

# Invoke-OZOLabW32tm function
Function Invoke-OZOLabW32tm {
    # Runs w32tm.exe and returns its exit code and output lines; errors from it must not stop the stage, so the preference is local
    # Parameters
    Param ([Parameter(Mandatory = $true)][String[]]$Arguments)
    # Let w32tm.exe errors through without stopping the stage
    $ErrorActionPreference = "Continue"
    # Run w32tm.exe and collect its output as text
    $Output = @(& w32tm.exe @Arguments 2>&1 | ForEach-Object { [String]$_ })
    # Return the exit code and output
    Return [PSCustomObject]@{ ExitCode = $LASTEXITCODE; Output = $Output }
}

# Set-OZOLabTimeSource function
Function Set-OZOLabTimeSource {
    # Makes the DC (the forest root PDC emulator) take its time from public NTP servers instead of the Hyper-V host; if NTP can't get out through the host's NAT, the Hyper-V provider stays on, and a rerun with everything already set changes nothing
    # Set the provider key and peer list, and read the time service parameters
    $ProviderKey = "HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\TimeProviders\VMICTimeProvider"
    $PeerList = "time.windows.com,0x8 0.pool.ntp.org,0x8 1.pool.ntp.org,0x8"
    $Parameters = Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters"
    # Determine if the DC already uses the NTP servers and the Hyper-V provider is off
    If ([Int32](Get-ItemProperty -Path $ProviderKey).Enabled -eq 0 -and [String]$Parameters.NtpServer -eq $PeerList -and [String]$Parameters.Type -eq "NTP") {
        # DC already uses the NTP servers; say so and return
        Write-Host "The DC already takes its time from the NTP servers."
        Return
    }
    # Run a three-sample stripchart, which prints "<time>, <offset>s" for each answer and "<time>, error: ..." otherwise
    $Check = Invoke-OZOLabW32tm -Arguments @("/stripchart", "/computer:time.windows.com", "/samples:3", "/dataonly")
    # Determine if NTP doesn't get out; the pattern assumes "." as the decimal separator, so under a locale that prints "," no answer is found and the DC safely keeps the Hyper-V provider
    If ($Check.ExitCode -ne 0 -or @($Check.Output | Where-Object { $_ -match ',\s*[+-]\d+(\.\d+)?s\s*$' }).Count -eq 0) {
        # NTP doesn't get out; warn, and keep the Hyper-V host as the time source
        Write-Warning -Message ("NTP doesn't get out through the host's NAT (w32tm /stripchart exit code " + $Check.ExitCode + "), so the DC keeps the Hyper-V host as its time source. Output: " + ($Check.Output -join " "))
        # Try to make sure the Hyper-V provider is on; the stage never fails over the time source, so a failure here only warns
        Try {
            Set-ItemProperty -Path $ProviderKey -Name "Enabled" -Value 1 -Type DWord
            # Success
        } Catch {
            # Failure; warn
            Write-Warning -Message ("Unable to turn the Hyper-V time provider on (" + $_.Exception.Message + "); check the time service on the DC.")
        }
        # Return
        Return
    }
    # Try to turn the Hyper-V provider off, point the time service at the NTP servers and restart it; if that fails, turn the provider back on
    Try {
        Set-ItemProperty -Path $ProviderKey -Name "Enabled" -Value 0 -Type DWord
        $Config = Invoke-OZOLabW32tm -Arguments @("/config", ("/manualpeerlist:" + $PeerList), "/syncfromflags:manual", "/reliable:yes", "/update")
        # Determine if w32tm /config failed; throw
        If ($Config.ExitCode -ne 0) { Throw ("w32tm /config failed with " + $Config.ExitCode + ": " + ($Config.Output -join " ")) }
        Restart-Service -Name "w32time"
        # Success
    } Catch {
        # Failure; warn, and turn the Hyper-V provider back on
        Write-Warning -Message ("Unable to switch the DC to the NTP servers (" + $_.Exception.Message + "); turning the Hyper-V time provider back on.")
        # Try to turn the provider back on; the stage never fails over the time source, so a failure here only warns
        Try {
            Set-ItemProperty -Path $ProviderKey -Name "Enabled" -Value 1 -Type DWord
            Restart-Service -Name "w32time"
            # Success
        } Catch {
            # Failure; warn
            Write-Warning -Message ("Unable to turn the Hyper-V time provider back on (" + $_.Exception.Message + "); check the time service on the DC.")
        }
        # Return
        Return
    }
    # Resynchronize; just after the service restarts this can fail for a moment, so a failure only warns and keeps the good configuration
    $Resync = Invoke-OZOLabW32tm -Arguments @("/resync", "/rediscover")
    # Determine if the resync failed
    If ($Resync.ExitCode -ne 0) {
        # Resync failed; warn
        Write-Warning -Message ("w32tm /resync failed with " + $Resync.ExitCode + " (" + ($Resync.Output -join " ") + "); the time service will synchronize on its own schedule.")
    }
    # Say where the DC now takes its time from
    Write-Host ("The DC now takes its time from " + $PeerList + ".")
}

# Step-OZOLabAttempt function
Function Step-OZOLabAttempt {
    # Counts attempts at a stage; once the limit is passed, removes the scheduled task so the stage stops retrying, and throws
    # Parameters
    Param ([Parameter(Mandatory = $true)][String]$Stage)
    # Set the counter path and the first attempt
    $CounterPath = Join-Path -Path $LabDir -ChildPath ("stage-" + $Stage + "-attempts.txt")
    [Int32]$Attempt = 1
    # Determine if an earlier attempt was counted
    If (Test-Path -LiteralPath $CounterPath -PathType Leaf) {
        # Earlier attempt counted; read the count, where an empty file counts as 0, as before
        [String]$Content = Get-Content -LiteralPath $CounterPath -TotalCount 1
        [Int32]$Counted = 0
        # Determine if the counter holds something other than a whole number
        If ([String]::IsNullOrWhiteSpace($Content) -eq $false -And [Int32]::TryParse($Content, [Ref]$Counted) -eq $false) {
            # Counter is unreadable; treat the limit as reached, so the task is removed instead of failing here at every logon
            $Counted = $MaxAttempts
        }
        # Add one
        $Attempt = $Counted + 1
    }
    # Save the attempt count
    Set-Content -LiteralPath $CounterPath -Value $Attempt
    # Determine if the attempt limit is passed
    If ($Attempt -gt $MaxAttempts) {
        # Limit passed; remove the task so the stage stops retrying, and throw
        Unregister-OZOLabTask
        Throw ("Stage " + $Stage + " has failed " + $MaxAttempts + " times; stopped retrying. Read the transcripts in " + $LabDir + ", fix the cause, delete " + $CounterPath + " and run this script again by hand.")
    }
    # Log the attempt
    Write-Host ("Stage " + $Stage + ", attempt " + $Attempt + " of " + $MaxAttempts + ".")
}

# Register-OZOLabTask function
Function Register-OZOLabTask {
    # Registers the task that reruns this script at logon, as the current (Administrator) user with full rights
    # Create the action that runs this script with Windows PowerShell
    $Action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument ('-NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path -Path $LabDir -ChildPath "oobesystem-synchronous.ps1") + '"')
    # Register the at-logon task with full rights, replacing any earlier one
    Register-ScheduledTask -TaskName $TaskName -Trigger (New-ScheduledTaskTrigger -AtLogOn) -Action $Action -RunLevel Highest -Force | Out-Null
}

# Unregister-OZOLabTask function
Function Unregister-OZOLabTask {
    # Removes the task, if it exists
    # Determine if the task exists
    If ($null -ne (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue)) {
        # Task exists; remove it
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
    }
}

# Wait-OZOLabADWS function
Function Wait-OZOLabADWS {
    # Waits for Active Directory Web Services to answer, because the AD cmdlets fail until it does
    # Parameters
    Param ([Int32]$TimeoutMinutes = 15)
    # Set the deadline
    $Deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    # Iterate until ADWS answers or the deadline passes
    Do {
        # Try to read the domain
        Try {
            Get-ADDomain -Identity "contoso.com" -ErrorAction Stop | Out-Null
            # Success; say so and return
            Write-Host "Active Directory Web Services is answering."
            Return
        } Catch {
            # Failure; wait and try again
            Write-Host "Waiting for Active Directory Web Services..."
            Start-Sleep -Seconds 15
        }
    } While ((Get-Date) -lt $Deadline)
    # Deadline passed; throw
    Throw ("Active Directory Web Services didn't answer within " + $TimeoutMinutes + " minutes.")
}

# Wait-OZOLabDhcpServer function
Function Wait-OZOLabDhcpServer {
    # Starts the DHCP Server service if it is stopped and waits for it to answer, because the DHCP cmdlets fail ("The RPC server is unavailable") until it does; the service may not be running yet at this logon
    # Parameters
    Param ([Int32]$TimeoutMinutes = 10)
    # Set the deadline
    $Deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    # Iterate until the DHCP server answers or the deadline passes
    Do {
        # Try to start the service if needed and read the server settings
        Try {
            # Determine if the service isn't running; start it (its start type is left as it is)
            If ((Get-Service -Name "DHCPServer" -ErrorAction Stop).Status -ne "Running") { Start-Service -Name "DHCPServer" -ErrorAction Stop }
            Get-DhcpServerSetting -ErrorAction Stop | Out-Null
            # Success; say so and return
            Write-Host "The DHCP server is answering."
            Return
        } Catch {
            # Failure; wait and try again
            Write-Host ("Waiting for the DHCP server: " + $_.Exception.Message)
            Start-Sleep -Seconds 15
        }
    } While ((Get-Date) -lt $Deadline)
    # Deadline passed; throw
    Throw ("The DHCP server didn't answer within " + $TimeoutMinutes + " minutes.")
}

# Wait-OZOLabDfsnRoot function
Function Wait-OZOLabDfsnRoot {
    # Adds the \\contoso.com\Share domain root, retrying until the DFS Namespace service accepts it; after the promotion boot the service may have started before AD DS and SYSVOL were ready, and it then rejects domain roots ("One or more parameter values passed to the method were invalid") until its view refreshes, which took about 15 minutes on 2026-12-08
    # Parameters
    Param ([Int32]$TimeoutMinutes = 20, [Int32]$SysvolTimeoutMinutes = 10, [Int32]$IntervalSeconds = 30)
    # Determine if the root already exists; nothing to do
    If ($null -ne (Get-DfsnRoot -Path "\\contoso.com\Share" -ErrorAction SilentlyContinue)) { Write-Host "The DFS root \\contoso.com\Share already exists."; Return }
    # Wait (bounded) for SYSVOL to be reachable through the domain name; carry on regardless, because the retry below is the real bound
    $SysvolDeadline = (Get-Date).AddMinutes($SysvolTimeoutMinutes)
    Do {
        # Determine if SYSVOL is reachable; stop waiting
        If ((Test-Path -LiteralPath "\\contoso.com\SYSVOL") -eq $true) { Write-Host "\\contoso.com\SYSVOL is reachable."; Break }
        # SYSVOL isn't reachable yet; wait and check again
        Write-Host "Waiting for \\contoso.com\SYSVOL..."
        Start-Sleep -Seconds 15
    } While ((Get-Date) -lt $SysvolDeadline)
    # Restart the DFS Namespace service once, so it reads AD DS and SYSVOL as they are now
    Restart-Service -Name "Dfs" -ErrorAction Stop
    # Set the deadline and the try counter
    $Deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    [Int32]$Try = 0
    # Iterate until the root exists or the deadline passes
    Do {
        # Count this try, then try to add the root
        $Try++
        Try {
            # Determine if the root now exists (an earlier try may have created it); otherwise add it
            If ($null -eq (Get-DfsnRoot -Path "\\contoso.com\Share" -ErrorAction SilentlyContinue)) { New-DfsnRoot -TargetPath "\\dc.contoso.com\Share" -Type "DomainV2" -Path "\\contoso.com\Share" -ErrorAction Stop | Out-Null }
            # Success; say how many tries it took, so the next rebuild measures the real delay, and return
            Write-Host ("The DFS root \\contoso.com\Share exists after " + $Try + " tries.")
            Return
        } Catch {
            # Failure; wait and try again
            Write-Host ("Waiting for DFS Namespace: " + $_.Exception.Message)
            Start-Sleep -Seconds $IntervalSeconds
        }
    } While ((Get-Date) -lt $Deadline)
    # Deadline passed; throw, so Step-OZOLabAttempt counts the failed stage
    Throw ("The DFS Namespace service didn't accept the root \\contoso.com\Share within " + $TimeoutMinutes + " minutes (" + $Try + " tries).")
}

# Enable-OZOLabShareAccessBasedEnumeration function
Function Enable-OZOLabShareAccessBasedEnumeration {
    # Turns on access-based enumeration (ABE) for the \\contoso.com\Share namespace, then for its root share; the 2026-12-19 build had both off after the root was created, although the share is created with ABE. Never throws: each failure is a warning, so the worst case is ABE off and the stage still counts as done (D28)
    # Try to turn on ABE for the namespace; this is the DFS layer, which Microsoft documents as the way to turn ABE on for a namespace
    Try {
        Set-DfsnRoot -Path "\\contoso.com\Share" -EnableAccessBasedEnumeration $true -Confirm:$false -ErrorAction Stop | Out-Null
        Write-Host "Access-based enumeration is on for the namespace \\contoso.com\Share."
    } Catch {
        # Failure; warn and carry on
        Write-Warning -Message ("Couldn't turn on access-based enumeration for the namespace \\contoso.com\Share, so it stays off: " + $_.Exception.Message)
    }
    # Try to turn on ABE for the root share as well, after the namespace, in case the DFS Namespace service rewrote it; this covers the files in C:\Share itself
    Try {
        Set-SmbShare -Name "Share" -FolderEnumerationMode "AccessBased" -Force -ErrorAction Stop
        Write-Host "Access-based enumeration is on for the share \\dc.contoso.com\Share."
    } Catch {
        # Failure; warn and carry on
        Write-Warning -Message ("Couldn't turn on access-based enumeration for the share \\dc.contoso.com\Share, so it stays off: " + $_.Exception.Message)
    }
}

# Invoke-OZOLabFirstBoot function
Function Invoke-OZOLabFirstBoot {
    # First stage: base settings, pinned Gallery installs, the event log provider and the forest
    # Count this attempt
    Step-OZOLabAttempt -Stage "1"
    # Register the rerun task first, so a failure below is retried at the next logon
    Register-OZOLabTask
    # Determine if the computer isn't named dc; throw before anything else, because a forest promoted under the wrong name leaves dc.contoso.com unresolvable and DHCP unauthorized
    If ($Env:COMPUTERNAME -ne "DC") { Throw ("This computer is named " + $Env:COMPUTERNAME + ", not dc; refusing to promote the forest. Check ComputerName in the specialize pass of the answer file, or run Rename-Computer -NewName dc -Restart; this stage runs again at the next logon.") }
    # Enable Remote Desktop
    Set-ItemProperty -Path "HKLM:\System\CurrentControlSet\Control\Terminal Server" -Name "fDenyTSConnections" -Value 0
    Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp" -Name "UserAuthentication" -Value 1
    # Disable the new network window
    & cmd.exe /c reg add "HKLM\System\CurrentControlSet\Control\Network\NewNetworkWindowOff" /f
    # Set the execution policy; PowerShell reports an error because this process runs with -ExecutionPolicy Bypass, so catch it and check the result instead
    Try { Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope LocalMachine -Force } Catch { Write-Host ("Set-ExecutionPolicy reported: " + $_.Exception.Message) }
    # Determine if the execution policy isn't RemoteSigned; throw
    If ((Get-ExecutionPolicy -Scope LocalMachine) -ne "RemoteSigned") { Throw "The LocalMachine execution policy isn't RemoteSigned." }
    # Iterate over the pinned modules, then the pinned scripts, installing each; the scripts' module dependencies are then already present
    ForEach ($Name in $GalleryModules.Keys) { Install-OZOLabGalleryItem -Type "Module" -Name $Name -Version $GalleryModules[$Name] }
    ForEach ($Name in $GalleryScripts.Keys) { Install-OZOLabGalleryItem -Type "Script" -Name $Name -Version $GalleryScripts[$Name] }
    # Remove any other version of a pinned module, and throw if a module outside the pin table was installed, so the stage is retried rather than run with unreviewed code
    $Unpinned = @(Remove-OZOLabUnpinnedModule)
    If ($Unpinned.Count -gt 0) { Throw ("Modules that aren't pinned were installed: " + ($Unpinned -join ", ") + ". Review them, then pin them in this script or remove them.") }
    # Run the OZO Windows Event Log Provider setup script, only if its signature checks out, in its own process
    $EventLogSetupPath = Join-Path -Path $Env:ProgramFiles -ChildPath "WindowsPowerShell\Scripts\ozo-windows-event-log-provider-setup.ps1"
    # Determine if the signature doesn't check out
    If ((Test-OZOLabSignature -Path $EventLogSetupPath) -eq $false) {
        # Signature doesn't check out; throw
        Throw ("Refusing to run " + $EventLogSetupPath + ": its signature isn't valid or its signer isn't allowed.")
    }
    # Signature checks out; run the setup script in its own process
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $EventLogSetupPath
    # Determine if the setup script failed; warn only
    If ($LASTEXITCODE -ne 0) { Write-Warning -Message ("The event log provider setup script exited with " + $LASTEXITCODE + ".") }
    # Import the ADDSDeployment module
    Import-Module ADDSDeployment
    # Install the Active Directory forest
    $Result = Install-ADDSForest -DomainName "contoso.com" -SafeModeAdministratorPassword (ConvertTo-SecureString -AsPlainText -String 'OZOADL@b$ecurePassw0rd' -Force) -DomainMode 7 -DomainNetbiosName "CONTOSO" -ForestMode 7 -InstallDns -NoRebootOnCompletion -Force
    # Determine if the forest installation didn't succeed; throw
    If ([String]$Result.Status -ne "Success") { Throw ("Install-ADDSForest did not succeed: " + $Result.Message) }
    # Record that the forest is installed, so a rerun before the restart doesn't try again
    New-Item -Path $ForestMarker -ItemType File -Force | Out-Null
}

# Invoke-OZOLabSecondBoot function
Function Invoke-OZOLabSecondBoot {
    # Second stage: DNS, DHCP, default OUs, the share and the DFS namespace
    # Count this attempt
    Step-OZOLabAttempt -Stage "2"
    # Import the ActiveDirectory module, then wait for ADWS
    Import-Module ActiveDirectory
    Wait-OZOLabADWS
    # Determine if the reverse lookup zone is missing
    If ($null -eq (Get-DnsServerZone -Name "1.16.172.in-addr.arpa" -ErrorAction SilentlyContinue)) {
        # Zone is missing; add it
        Add-DnsServerPrimaryZone -NetworkID "172.16.1.0/24" -ReplicationScope "Forest"
    }
    # Make sure the DHCP server is running and answering before any DHCP call
    Wait-OZOLabDhcpServer
    # Add DHCP security groups
    & netsh dhcp add securitygroups
    # Determine if the DHCP server isn't authorized in AD
    If ($null -eq (Get-DhcpServerInDC | Where-Object { [String]$_.IPAddress -eq "172.16.1.2" })) {
        # Server isn't authorized; authorize it
        Add-DhcpServerInDC -DnsName "dc.contoso.com" -IPAddress "172.16.1.2"
    }
    # Tell Server Manager that the DHCP role is configured
    Set-ItemProperty -Path "registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\ServerManager\Roles\12" -Name ConfigurationState -Value 2
    # Start DHCP later at boot, so AD can confirm its authorization first (the cold-start race)
    & sc.exe config DHCPServer start= delayed-auto
    # Determine if sc.exe failed; throw
    If ($LASTEXITCODE -ne 0) { Throw ("sc.exe config DHCPServer failed with " + $LASTEXITCODE + ".") }
    # Restart the DHCP Server service so it picks up the security groups and checks its authorization now, then wait for it to answer again
    Restart-Service -Name "DHCPServer" -ErrorAction Stop
    Wait-OZOLabDhcpServer
    # Set DHCP Server v4 DNS settings
    Set-DhcpServerv4DnsSetting -DynamicUpdates "Always" -DeleteDnsRRonLeaseExpiry $True
    # Add the DHCP Server v4 scope; the pool is 172.16.1.101-254, leaving .1-.100 for static addresses
    $Scope = Get-DhcpServerv4Scope -ScopeId "172.16.1.0" -ErrorAction SilentlyContinue
    # Determine if the scope is missing
    If ($null -eq $Scope) {
        # Scope is missing; add it
        Add-DhcpServerv4Scope -Name "Clients" -StartRange "172.16.1.101" -EndRange "172.16.1.254" -SubnetMask "255.255.255.0" -State Active
    # ElseIf determine if the scope's range differs
    } ElseIf ([String]$Scope.StartRange -ne "172.16.1.101" -or [String]$Scope.EndRange -ne "172.16.1.254") {
        # Range differs; correct it
        Set-DhcpServerv4Scope -ScopeId "172.16.1.0" -StartRange "172.16.1.101" -EndRange "172.16.1.254"
    }
    # Set DHCP Server v4 scope options
    Set-DhcpServerv4OptionValue -OptionID 3 -Value "172.16.1.1" -ScopeId "172.16.1.0"
    Set-DhcpServerv4OptionValue -DnsDomain "contoso.com" -DnsServer "172.16.1.2"
    # Iterate over the Domain Groups and Domain Users OU names; add each that is missing
    ForEach ($OUName in @("Domain Groups", "Domain Users")) {
        # Determine if the OU is missing
        If ($null -eq (Get-ADOrganizationalUnit -LDAPFilter ("(ou=" + $OUName + ")") -SearchBase "DC=contoso,DC=com" -SearchScope OneLevel)) {
            # OU is missing; add it
            New-ADOrganizationalUnit -Name $OUName -Path "DC=contoso,DC=com"
        }
    }
    # Move all default group and user objects to the new OUs (a rerun finds nothing left to move)
    Get-ADObject -Filter * -SearchBase "CN=Users,DC=contoso,DC=com" -SearchScope OneLevel | Where-Object { $_.ObjectClass.ToLower() -eq "group" } | Move-ADObject -TargetPath "OU=Domain Groups,DC=contoso,DC=com"
    Get-ADObject -Filter * -SearchBase "CN=Users,DC=contoso,DC=com" -SearchScope OneLevel | Where-Object { $_.ObjectClass.ToLower() -eq "user" } | Move-ADObject -TargetPath "OU=Domain Users,DC=contoso,DC=com"
    # Create the Share folder
    New-Item -Path "C:\Share" -ItemType Directory -Force | Out-Null
    # Turn off inheritance on the Share folder, keeping the inherited rules as explicit ones
    $acl = Get-Acl -Path "C:\Share"
    $acl.SetAccessRuleProtection($true,$true)
    Set-Acl -Path "C:\Share" -AclObject $acl
    # Import NTFSSecurity module (the pinned version)
    Import-Module -Name NTFSSecurity -RequiredVersion $GalleryModules["NTFSSecurity"]
    # Remove the BUILTIN\Users create and read rights on the Share folder; on a rerun there may be nothing to remove, so these don't stop the stage
    Remove-NTFSAccess -Path "C:\Share" -Account "BUILTIN\Users" -AccessRights CreateDirectories -ErrorAction Continue
    Remove-NTFSAccess -Path "C:\Share" -Account "BUILTIN\Users" -AccessRights CreateFiles -ErrorAction Continue
    Remove-NTFSAccess -Path "C:\Share" -Account "BUILTIN\Users" -AccessRights ReadAndExecute -ErrorAction Continue
    # Give Domain Users read access and Domain Admins full control on the Share folder
    Add-NTFSAccess -Path "C:\Share" -Account "CONTOSO\Domain Users" -AccessRights "ReadAndExecute" -AccessType "Allow" -AppliesTo "ThisFolderOnly"
    Add-NTFSAccess -Path "C:\Share" -Account "CONTOSO\Domain Admins" -AccessRights "FullControl" -AccessType "Allow" -AppliesTo "ThisFolderSubfoldersAndFiles"
    # Determine if the SMB share is missing
    If ($null -eq (Get-SmbShare -Name "Share" -ErrorAction SilentlyContinue)) {
        # Share is missing; create it
        New-SmbShare -FolderEnumerationMode "AccessBased" -FullAccess "NT AUTHORITY\Authenticated Users" -Name "Share" -Path "C:\Share" | Out-Null
    }
    # Determine if DFS Namespaces is missing; older ISOs didn't install it
    If ((Get-WindowsFeature -Name FS-DFS-Namespace).Installed -eq $false) {
        # DFS Namespaces is missing; install it
        Install-WindowsFeature -Name FS-DFS-Namespace -IncludeManagementTools | Out-Null
    }
    # Make sure the DFS Namespace service starts automatically and is running
    Set-Service -Name Dfs -StartupType Automatic
    Start-Service -Name Dfs
    # Add the domain-based DFS root, waiting until the DFS Namespace service accepts it
    Wait-OZOLabDfsnRoot
    # Turn access-based enumeration on for the namespace and its root share, whether the root was just created or already existed; only warns on failure
    Enable-OZOLabShareAccessBasedEnumeration
    # Take the domain's time from public NTP servers rather than the Hyper-V host, if NTP gets out
    Set-OZOLabTimeSource
    # Record that the second stage is done
    New-Item -Path $ConfiguredMarker -ItemType File -Force | Out-Null
}

# MAIN
# Start the transcript
Start-Transcript -Path (Join-Path -Path $LabDir -ChildPath "oobesystem-synchronous.log") -Append
# Control variable; restart only when a stage finished
[Boolean]$Restart = $false
# Try to secure the lab folder and run the stage this boot needs
Try {
    # Only Administrators and SYSTEM may change the lab folder (it holds this script and the stage markers); Users may read it
    & icacls.exe $LabDir /inheritance:r /grant:r "*S-1-5-32-544:(OI)(CI)F" "*S-1-5-18:(OI)(CI)F" "*S-1-5-32-545:(OI)(CI)RX" | Out-Null
    # Determine if icacls failed; throw
    If ($LASTEXITCODE -ne 0) { Throw ("icacls failed with " + $LASTEXITCODE + ".") }
    # Get the domain role; 4 or 5 means this computer is a domain controller
    $DomainRole = (Get-CimInstance -ClassName Win32_ComputerSystem).DomainRole
    # Determine if both stages are done
    If (Test-Path -LiteralPath $ConfiguredMarker -PathType Leaf) {
        # Both stages are done; make sure the task is gone
        Write-Host "The domain controller is already configured; nothing to do."
        Unregister-OZOLabTask
    # ElseIf determine if the forest was installed since the last boot
    } ElseIf ((Test-Path -LiteralPath $ForestMarker -PathType Leaf) -and ((Get-Item -LiteralPath $ForestMarker).LastWriteTime -gt (Get-CimInstance -ClassName Win32_OperatingSystem).LastBootUpTime)) {
        # Forest was installed since the last boot; restart to finish promotion
        Write-Host "The forest is installed; restarting to finish promotion."
        $Restart = $true
    # ElseIf determine if this computer is a domain controller
    } ElseIf ($DomainRole -ge 4) {
        # Computer is a domain controller; run the second stage (or retry it), remove the task and restart
        Invoke-OZOLabSecondBoot
        Unregister-OZOLabTask
        $Restart = $true
    } Else {
        # Computer isn't a domain controller yet; run the first stage (or retry it) and restart
        Invoke-OZOLabFirstBoot
        $Restart = $true
    }
    # Success
} Catch {
    # Failure; don't restart, and leave the task so the stage is retried at the next logon
    Write-Error -Message ("OZO AD Lab configuration failed: " + $_.Exception.Message + " To retry, fix the cause and sign out and in again, or run " + (Join-Path -Path $LabDir -ChildPath "oobesystem-synchronous.ps1") + " as Administrator.") -ErrorAction Continue
} Finally {
    # Stop the transcript
    Stop-Transcript
}
# Determine if a stage finished
If ($Restart -eq $true) {
    # Stage finished; restart the computer
    Restart-Computer -Force
}
