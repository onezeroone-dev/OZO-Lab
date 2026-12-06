# Static checks for the OZO Lab build files. They read the answer files, scripts and configuration JSON; they run nothing in them and need
# no Hyper-V, no lab VM and no network.

BeforeDiscovery {
    $RepoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    $AnswerFiles = @(
        @{ Role = "Server"; Path = Join-Path -Path $RepoRoot -ChildPath "Builds\Server\Autounattend.xml" },
        @{ Role = "Client"; Path = Join-Path -Path $RepoRoot -ChildPath "Builds\Client\Autounattend.xml" }
    )
    $BuildScripts = @(Get-ChildItem -Path (Join-Path -Path $RepoRoot -ChildPath "Builds") -Recurse -Filter "*.ps1" | ForEach-Object { @{ Name = $_.FullName.Substring($RepoRoot.Length + 1); Path = $_.FullName } })
    $OobeScripts = @(
        @{ Role = "Server"; Path = Join-Path -Path $RepoRoot -ChildPath "Builds\Server\OZO AD Lab\oobesystem-synchronous.ps1" },
        @{ Role = "Client"; Path = Join-Path -Path $RepoRoot -ChildPath "Builds\Client\OZO AD Lab\oobesystem-synchronous.ps1" }
    )
}

BeforeAll {
    $RepoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    Function Get-TestAst {
        # Parses a script file and returns its AST; throws on parse errors
        Param ([String]$Path)
        $Tokens = $null
        $Errors = $null
        $Ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [Ref]$Tokens, [Ref]$Errors)
        If ($Errors.Count -gt 0) { Throw ("Parse errors in " + $Path + ": " + ($Errors | ForEach-Object { $_.Message }) -join "; ") }
        Return $Ast
    }
    Function Get-TestCommand {
        # Returns every command AST in a script whose name matches
        Param ($Ast, [String[]]$Name)
        Return @($Ast.FindAll({ Param($Node) $Node -is [System.Management.Automation.Language.CommandAst] -and $Name -contains $Node.GetCommandName() }, $true))
    }
    Function Get-TestParameterValue {
        # Returns the argument AST that follows -Name in a command, or $null
        Param ($Command, [String]$Name)
        $Elements = $Command.CommandElements
        For ($Index = 0; $Index -lt $Elements.Count; $Index++) {
            If ($Elements[$Index] -is [System.Management.Automation.Language.CommandParameterAst] -and $Elements[$Index].ParameterName -eq $Name) {
                If ($null -ne $Elements[$Index].Argument) { Return $Elements[$Index].Argument }
                Return $Elements[$Index + 1]
            }
        }
        Return $null
    }
    Function Get-TestPinTable {
        # Returns the literal hashtable assigned to a variable, as a name-to-value hashtable of strings
        Param ($Ast, [String]$VariableName)
        $Assignment = $Ast.Find({ Param($Node) $Node -is [System.Management.Automation.Language.AssignmentStatementAst] -and $Node.Left.Extent.Text -eq ('$' + $VariableName) }, $true)
        If ($null -eq $Assignment) { Return $null }
        $HashtableAst = $Assignment.Right.Find({ Param($Node) $Node -is [System.Management.Automation.Language.HashtableAst] }, $true)
        $Table = @{}
        ForEach ($Pair in $HashtableAst.KeyValuePairs) { $Table[$Pair.Item1.Value] = $Pair.Item2.Extent.Text.Trim('"', "'") }
        Return $Table
    }
}

Describe "Answer file <Role>" -ForEach $AnswerFiles {
    BeforeAll {
        [Xml]$Xml = Get-Content -LiteralPath $Path -Raw
        $Namespace = New-Object -TypeName System.Xml.XmlNamespaceManager -ArgumentList $Xml.NameTable
        $Namespace.AddNamespace("u", "urn:schemas-microsoft-com:unattend")
        $Namespace.AddNamespace("cpi", "urn:schemas-microsoft-com:cpi")
    }
    It "is well-formed XML with an unattend root" {
        $Xml.DocumentElement.LocalName | Should -Be "unattend"
    }
    It "points the Windows SIM catalog reference at C:\ozo-lab" {
        $Xml.SelectSingleNode("//cpi:offlineImage", $Namespace).GetAttribute("source", "urn:schemas-microsoft-com:cpi") | Should -BeLike "wim:c:/ozo-lab/wim/*"
    }
    It "still copies the 'OZO AD Lab' folder from the ISO to C:\ProgramData\OZO AD Lab (published names unchanged)" {
        $Xml.SelectSingleNode("//u:RunSynchronousCommand/u:Path[contains(., 'robocopy')]", $Namespace).InnerText | Should -Be 'robocopy.exe "D:\OZO AD Lab" "C:\ProgramData\OZO AD Lab" /E'
    }
}

Describe "Build script <Name>" -ForEach $BuildScripts {
    It "parses without errors" {
        { Get-TestAst -Path $Path } | Should -Not -Throw
    }
    It "has no PSScriptAnalyzer errors (except the accepted public lab password and the lab's fixed DC name)" {
        # Accepted: the DSRM password is published on purpose (lab passwords are public by design), and dc.contoso.com is the lab's fixed DC
        $Findings = @(Invoke-ScriptAnalyzer -Path $Path -Severity Error -ExcludeRule "PSAvoidUsingConvertToSecureStringWithPlainText", "PSAvoidUsingComputerNameHardcoded")
        ($Findings | ForEach-Object { $_.RuleName + " line " + $_.Line }) -join "; " | Should -BeNullOrEmpty
    }
    It "pins every Install-Module, Install-Script and Install-PackageProvider to an exact version" {
        $Ast = Get-TestAst -Path $Path
        ForEach ($Command in (Get-TestCommand -Ast $Ast -Name "Install-Module", "Install-Script", "Install-PackageProvider")) {
            Get-TestParameterValue -Command $Command -Name "RequiredVersion" | Should -Not -BeNullOrEmpty -Because $Command.Extent.Text
            Get-TestParameterValue -Command $Command -Name "MinimumVersion" | Should -BeNullOrEmpty -Because $Command.Extent.Text
        }
    }
    It "installs Gallery modules and scripts only from the PSGallery repository" {
        $Ast = Get-TestAst -Path $Path
        ForEach ($Command in (Get-TestCommand -Ast $Ast -Name "Install-Module", "Install-Script")) {
            (Get-TestParameterValue -Command $Command -Name "Repository").Extent.Text.Trim('"', "'") | Should -Be "PSGallery" -Because $Command.Extent.Text
        }
    }
    It "gives every pinned version as an exact literal version" {
        $Ast = Get-TestAst -Path $Path
        ForEach ($TableName in "GalleryModules", "GalleryScripts") {
            $Table = Get-TestPinTable -Ast $Ast -VariableName $TableName
            If ($null -ne $Table) {
                ForEach ($Key in $Table.Keys) { $Table[$Key] | Should -Match '^\d+(\.\d+){1,3}$' -Because ($TableName + " " + $Key) }
            }
        }
        $NuGet = $Ast.Find({ Param($Node) $Node -is [System.Management.Automation.Language.AssignmentStatementAst] -and $Node.Left.Extent.Text -eq '$NuGetProviderVersion' }, $true)
        If ($null -ne $NuGet) { $NuGet.Right.Extent.Text.Trim('"') | Should -Match '^\d+(\.\d+){1,3}$' }
    }
}

Describe "Event log provider setup in the <Role> oobeSystem script" -ForEach $OobeScripts {
    BeforeAll {
        $Ast = Get-TestAst -Path $Path
        $Text = Get-Content -LiteralPath $Path -Raw
    }
    It "pins OZO, OZOLogger and the setup script" {
        $Modules = Get-TestPinTable -Ast $Ast -VariableName "GalleryModules"
        $Scripts = Get-TestPinTable -Ast $Ast -VariableName "GalleryScripts"
        $Modules.Keys | Should -Contain "OZO"
        $Modules.Keys | Should -Contain "OZOLogger"
        $Scripts["ozo-windows-event-log-provider-setup"] | Should -Not -BeNullOrEmpty
    }
    It "checks the Authenticode status and both signer subject and issuer" {
        $Text | Should -Match 'Get-AuthenticodeSignature'
        $Text | Should -Match '\.Status -ne "Valid"'
        $Text | Should -Match 'SignerCertificate\.Subject -ceq'
        $Text | Should -Match 'SignerCertificate\.Issuer -ceq'
    }
    It "runs the setup script only after the signature check, and never directly by path" {
        $Check = $Text.IndexOf("Test-OZOLabSignature -Path `$EventLogSetupPath")
        $Run = $Text.IndexOf("-File `$EventLogSetupPath")
        $Check | Should -BeGreaterThan -1
        $Run | Should -BeGreaterThan $Check
        $Text | Should -Not -Match '&\s*"C:\\Program Files\\WindowsPowerShell\\Scripts\\ozo-windows-event-log-provider-setup\.ps1"'
    }
}

Describe "Server build" {
    BeforeAll {
        $Specialize = Get-Content -LiteralPath (Join-Path -Path $RepoRoot -ChildPath "Builds\Server\OZO AD Lab\specialize-synchronous.ps1") -Raw
        $OobePath = Join-Path -Path $RepoRoot -ChildPath "Builds\Server\OZO AD Lab\oobesystem-synchronous.ps1"
        $Oobe = Get-Content -LiteralPath $OobePath -Raw
        $OobeAst = Get-TestAst -Path $OobePath
    }
    It "installs the DFS Namespaces role in the specialize pass" {
        $Specialize | Should -Match 'Install-WindowsFeature FS-DFS-Namespace -IncludeManagementTools'
    }
    It "pins NTFSSecurity to 4.2.6" {
        (Get-TestPinTable -Ast $OobeAst -VariableName "GalleryModules")["NTFSSecurity"] | Should -Be "4.2.6"
    }
    It "creates the DHCP pool 172.16.1.101-254 and no exclusion range" {
        $Oobe | Should -Match 'Add-DhcpServerv4Scope -Name "Clients" -StartRange "172\.16\.1\.101" -EndRange "172\.16\.1\.254"'
        $Oobe | Should -Not -Match 'Add-DhcpServerv4ExclusionRange'
    }
    It "sets the DHCP server to delayed start" {
        $Oobe | Should -Match 'sc\.exe config DHCPServer start= delayed-auto'
    }
    It "guards each one-time step with a check" {
        $Oobe | Should -Match 'Get-DfsnRoot -Path "\\\\contoso\.com\\Share"'
        $Oobe | Should -Match 'Get-SmbShare -Name "Share"'
        $Oobe | Should -Match 'Get-DhcpServerv4Scope -ScopeId "172\.16\.1\.0"'
        $Oobe | Should -Match 'Get-DhcpServerInDC'
        $Oobe | Should -Match 'Get-DnsServerZone -Name "1\.16\.172\.in-addr\.arpa"'
        $Oobe | Should -Match 'Get-ADOrganizationalUnit'
    }
    It "waits for AD Web Services before the first AD or DNS cmdlet of the second stage" {
        $Function = $OobeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Invoke-OZOLabSecondBoot" }, $true)
        $Body = $Function.Body.Extent.Text
        $Body.IndexOf("Wait-OZOLabADWS") | Should -BeGreaterThan -1
        $Body.IndexOf("Wait-OZOLabADWS") | Should -BeLessThan $Body.IndexOf("Get-DnsServerZone")
    }
    It "chooses the stage from markers and the domain role, not from the transcript" {
        $Oobe | Should -Not -Match 'Test-Path -Path "C:\\ProgramData\\OZO AD Lab\\oobesystem-synchronous\.log"'
        $Oobe | Should -Match 'stage-1-forest-installed\.done'
        $Oobe | Should -Match 'stage-2-configured\.done'
        $Oobe | Should -Match 'DomainRole'
    }
    It "keeps the published task name" {
        $Oobe | Should -Match '"OZO AD Lab OOBE System Second Boot"'
    }
}

Describe "Client build" {
    BeforeAll {
        [Xml]$ClientXml = Get-Content -LiteralPath (Join-Path -Path $RepoRoot -ChildPath "Builds\Client\Autounattend.xml") -Raw
        $ClientNamespace = New-Object -TypeName System.Xml.XmlNamespaceManager -ArgumentList $ClientXml.NameTable
        $ClientNamespace.AddNamespace("u", "urn:schemas-microsoft-com:unattend")
        $OobePath = Join-Path -Path $RepoRoot -ChildPath "Builds\Client\OZO AD Lab\oobesystem-synchronous.ps1"
        $Oobe = Get-Content -LiteralPath $OobePath -Raw
        $OobeAst = Get-TestAst -Path $OobePath
        $SpecializePath = Join-Path -Path $RepoRoot -ChildPath "Builds\Client\OZO AD Lab\specialize-synchronous.ps1"
        $SpecializeAst = Get-TestAst -Path $SpecializePath
        # Get-TestTopLevelOffset function; returns the start offset of the first top-level statement (outside any function) that calls a command
        Function Get-TestTopLevelOffset {
            Param ($Ast, [String]$Name)
            $Calls = @(Get-TestCommand -Ast $Ast -Name $Name | Where-Object { $Node = $_.Parent; While ($null -ne $Node -and $Node -isnot [System.Management.Automation.Language.FunctionDefinitionAst]) { $Node = $Node.Parent }; $null -eq $Node })
            If ($Calls.Count -eq 0) { Return -1 }
            Return ($Calls | ForEach-Object { $_.Extent.StartOffset } | Measure-Object -Minimum).Minimum
        }
    }
    It "gives the client the fixed host name 'client'" {
        $ClientXml.SelectSingleNode("//u:settings[@pass='specialize']/u:component[@name='Microsoft-Windows-Shell-Setup']/u:ComputerName", $ClientNamespace).InnerText | Should -Be "client"
    }
    It "waits for a domain controller with the domain locator, with a deadline, renewing the DHCP lease while there is no address" {
        $Function = $OobeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Wait-OZOLabDomainController" }, $true)
        $Function | Should -Not -BeNullOrEmpty
        $Body = $Function.Body.Extent.Text
        $Body | Should -Match 'nltest\.exe \("/dsgetdc:" \+ \$DomainName\)'
        $Body | Should -Match '\$LASTEXITCODE -eq 0'
        $Body | Should -Match '\$Deadline'
        $Body | Should -Match 'ipconfig\.exe /renew'
        $Oobe | Should -Match '\$DomainName\s+= "contoso\.com"'
    }
    It "waits for the domain controller before the first Gallery install, which needs the network" {
        $Wait = Get-TestTopLevelOffset -Ast $OobeAst -Name "Wait-OZOLabDomainController"
        $Wait | Should -BeGreaterThan -1
        $Wait | Should -BeLessThan (Get-TestTopLevelOffset -Ast $OobeAst -Name "Install-Module")
    }
    It "joins the domain with Add-Computer only when the unattended join didn't, without restarting there" {
        $Oobe | Should -Match '\(Get-CimInstance -ClassName Win32_ComputerSystem\)\.PartOfDomain'
        $Calls = @(Get-TestCommand -Ast $OobeAst -Name "Add-Computer")
        $Calls.Count | Should -Be 1
        (Get-TestParameterValue -Command $Calls[0] -Name "DomainName").Extent.Text | Should -Be '$DomainName'
        Get-TestParameterValue -Command $Calls[0] -Name "Restart" | Should -BeNullOrEmpty
        $Guard = $Calls[0]
        While ($null -ne $Guard -and $Guard -isnot [System.Management.Automation.Language.IfStatementAst]) { $Guard = $Guard.Parent }
        While ($null -ne $Guard.Parent -and -not ($Guard.Clauses[0].Item1.Extent.Text -match '\$Joined -eq \$false')) { $Guard = $Guard.Parent; While ($null -ne $Guard -and $Guard -isnot [System.Management.Automation.Language.IfStatementAst]) { $Guard = $Guard.Parent } }
        $Guard.Clauses[0].Item1.Extent.Text | Should -Match '\$Joined -eq \$false'
    }
    It "fails loudly, with the manual join command, when no domain controller answers" {
        $Oobe | Should -Match 'Write-Error -Message \("No domain controller for '
        $Oobe | Should -Match 'Add-Computer -DomainName " \+ \$DomainName \+ " -Credential CONTOSO\\Administrator -Restart'
    }
    It "restarts with a 60-second message that says whether the client joined the domain, and falls back to Restart-Computer only if that fails" {
        $Oobe | Should -Match '\[String\]\$RestartMessage = "OZO AD Lab client setup is finished\. Joined " \+ \$DomainName \+ ": " \+ \$Joined \+ "\. Restarting in 60 seconds\."'
        $Shutdown = @(Get-TestCommand -Ast $OobeAst -Name "shutdown.exe")
        $Shutdown.Count | Should -Be 1
        $Shutdown[0].Extent.Text | Should -Be '& shutdown.exe /r /t 60 /c $RestartMessage'
        ForEach ($Call in (Get-TestCommand -Ast $OobeAst -Name "Restart-Computer")) {
            $Node = $Call
            While ($null -ne $Node -and $Node -isnot [System.Management.Automation.Language.IfStatementAst]) { $Node = $Node.Parent }
            $Node.Clauses[0].Item1.Extent.Text | Should -Be '$LASTEXITCODE -ne 0'
        }
    }
    It "sets the first-logon policy <Name> to <Value>" -ForEach @(
        @{ Key = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\OOBE"; Name = "DisablePrivacyExperience"; Value = "1" }
        @{ Key = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System"; Name = "EnableFirstLogonAnimation"; Value = "0" }
        @{ Key = "HKLM:\SOFTWARE\Policies\Microsoft\Edge"; Name = "HideFirstRunExperience"; Value = "1" }
    ) {
        $Matching = @(Get-TestCommand -Ast $OobeAst -Name "Set-OZOLabRegistryValue" | Where-Object { (Get-TestParameterValue -Command $_ -Name "Name").Extent.Text.Trim('"') -eq $Name })
        $Matching.Count | Should -Be 1
        (Get-TestParameterValue -Command $Matching[0] -Name "Path").Extent.Text.Trim('"') | Should -Be $Key
        (Get-TestParameterValue -Command $Matching[0] -Name "Value").Extent.Text | Should -Be $Value
    }
    It "catches the 'overridden' error from Set-ExecutionPolicy in the specialize pass and checks the result (M2 item 3)" {
        $Call = @(Get-TestCommand -Ast $SpecializeAst -Name "Set-ExecutionPolicy")[0]
        Get-TestParameterValue -Command $Call -Name "ErrorAction" | Should -BeNullOrEmpty
        $Node = $Call
        While ($null -ne $Node -and $Node -isnot [System.Management.Automation.Language.TryStatementAst]) { $Node = $Node.Parent }
        $Node | Should -Not -BeNullOrEmpty
        (Get-Content -LiteralPath $SpecializePath -Raw) | Should -Match 'If \(\(Get-ExecutionPolicy -Scope LocalMachine\) -ne "RemoteSigned"\)'
    }
}

Describe "Both builds" {
    BeforeAll {
        $ServerAst = Get-TestAst -Path (Join-Path -Path $RepoRoot -ChildPath "Builds\Server\OZO AD Lab\oobesystem-synchronous.ps1")
        $ClientAst = Get-TestAst -Path (Join-Path -Path $RepoRoot -ChildPath "Builds\Client\OZO AD Lab\oobesystem-synchronous.ps1")
        Function Get-TestFunctionText {
            Param ($Ast, [String]$Name)
            $Function = $Ast.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq $Name }, $true)
            If ($null -eq $Function) { Return $null }
            Return ($Function.Extent.Text -replace '\r\n', "`n")
        }
    }
    It "keep identical copies of <_> (M2 item 6: each ISO carries its own copy)" -ForEach @("Test-OZOLabSignature", "Remove-OZOLabUnpinnedModule") {
        $Server = Get-TestFunctionText -Ast $ServerAst -Name $_
        $Server | Should -Not -BeNullOrEmpty
        $Server | Should -BeExactly (Get-TestFunctionText -Ast $ClientAst -Name $_)
    }
    It "keep identical signer allowlists" {
        $Server = $ServerAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.AssignmentStatementAst] -and $Node.Left.Extent.Text -eq '$AllowedSigners' }, $true).Extent.Text -replace '\r\n', "`n"
        $Client = $ClientAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.AssignmentStatementAst] -and $Node.Left.Extent.Text -eq '$AllowedSigners' }, $true).Extent.Text -replace '\r\n', "`n"
        $Server | Should -BeExactly $Client
    }
    It "remove unpinned versions of the pinned modules with Uninstall-Module, after installing the pinned scripts (M2 item 2), in the <_> build" -ForEach @("Server", "Client") {
        $Ast = If ($_ -eq "Server") { $ServerAst } Else { $ClientAst }
        $Function = $Ast.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Remove-OZOLabUnpinnedModule" }, $true)
        $Uninstall = @(Get-TestCommand -Ast $Function -Name "Uninstall-Module")
        $Uninstall.Count | Should -Be 1
        Get-TestParameterValue -Command $Uninstall[0] -Name "RequiredVersion" | Should -Not -BeNullOrEmpty
        $LastScriptInstall = (Get-TestCommand -Ast $Ast -Name "Install-Script" | Where-Object { $_.Extent.StartOffset -gt $Function.Extent.EndOffset -or $_.Extent.EndOffset -lt $Function.Extent.StartOffset } | ForEach-Object { $_.Extent.StartOffset } | Measure-Object -Maximum).Maximum
        $Calls = @(Get-TestCommand -Ast $Ast -Name "Remove-OZOLabUnpinnedModule")
        $Calls.Count | Should -Be 1
        $Calls[0].Extent.StartOffset | Should -BeGreaterThan $LastScriptInstall
    }
    It "have no PSScriptAnalyzer warnings in Builds, except the accepted public lab password and the lab's fixed DC name" {
        $Findings = @(Invoke-ScriptAnalyzer -Path (Join-Path -Path $RepoRoot -ChildPath "Builds") -Recurse -Severity Warning, Error -ExcludeRule "PSAvoidUsingConvertToSecureStringWithPlainText", "PSAvoidUsingComputerNameHardcoded")
        ($Findings | ForEach-Object { $_.ScriptName + " " + $_.RuleName + " line " + $_.Line }) -join "; " | Should -BeNullOrEmpty
    }
}

Describe "Server time source" {
    BeforeAll {
        $ServerAst = Get-TestAst -Path (Join-Path -Path $RepoRoot -ChildPath "Builds\Server\OZO AD Lab\oobesystem-synchronous.ps1")
        $ServerText = Get-Content -LiteralPath (Join-Path -Path $RepoRoot -ChildPath "Builds\Server\OZO AD Lab\oobesystem-synchronous.ps1") -Raw
        # Load the two functions from the server script, so their logic can run here with every system call mocked
        ForEach ($Name in @("Invoke-OZOLabW32tm", "Set-OZOLabTimeSource")) {
            $Function = $ServerAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq $Name }, $true)
            If ($null -eq $Function) { Throw ("The server script has no " + $Name + " function.") }
            . ([ScriptBlock]::Create($Function.Extent.Text))
        }
        $script:ProviderKey = "HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\TimeProviders\VMICTimeProvider"
        $script:PeerList = "time.windows.com,0x8 0.pool.ntp.org,0x8 1.pool.ntp.org,0x8"
    }
    BeforeEach {
        # The fake host: the Hyper-V provider on, the time service on its defaults, and NTP getting out
        $script:Fake = @{ Enabled = 1; NtpServer = "time.windows.com,0x9"; Type = "NT5DS"; StripExit = 0; StripOutput = @("Tracking time.windows.com [20.101.57.9:123].", "12:00:00, +00.0012345s", "12:00:02, -00.0004321s"); ConfigExit = 0; ResyncExit = 0 }
        Mock -CommandName Get-ItemProperty -MockWith { [PSCustomObject]@{ Enabled = $script:Fake.Enabled } } -ParameterFilter { $Path -eq $script:ProviderKey }
        Mock -CommandName Get-ItemProperty -MockWith { [PSCustomObject]@{ NtpServer = $script:Fake.NtpServer; Type = $script:Fake.Type } } -ParameterFilter { $Path -like "*\W32Time\Parameters" }
        Mock -CommandName Set-ItemProperty -MockWith { }
        Mock -CommandName Restart-Service -MockWith { }
        Mock -CommandName Invoke-OZOLabW32tm -MockWith {
            Switch ($Arguments[0]) {
                "/stripchart" { [PSCustomObject]@{ ExitCode = $script:Fake.StripExit; Output = $script:Fake.StripOutput } }
                "/config" { [PSCustomObject]@{ ExitCode = $script:Fake.ConfigExit; Output = @("The command completed successfully.") } }
                "/resync" { [PSCustomObject]@{ ExitCode = $script:Fake.ResyncExit; Output = @("The command completed successfully.") } }
            }
        }
    }
    It "switches to the NTP servers when NTP gets out: provider off, the exact w32tm /config, a service restart and a resync" {
        $Warnings = @(Set-OZOLabTimeSource 3>&1 | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
        $Warnings | Should -BeNullOrEmpty
        Should -Invoke -CommandName Set-ItemProperty -Times 1 -Exactly -ParameterFilter { $Path -eq $script:ProviderKey -and $Name -eq "Enabled" -and $Value -eq 0 }
        Should -Invoke -CommandName Invoke-OZOLabW32tm -Times 1 -Exactly -ParameterFilter { ($Arguments -join "|") -eq ("/config|/manualpeerlist:" + $script:PeerList + "|/syncfromflags:manual|/reliable:yes|/update") }
        Should -Invoke -CommandName Restart-Service -Times 1 -Exactly -ParameterFilter { $Name -eq "w32time" }
        Should -Invoke -CommandName Invoke-OZOLabW32tm -Times 1 -Exactly -ParameterFilter { ($Arguments -join "|") -eq "/resync|/rediscover" }
        Should -Invoke -CommandName Set-ItemProperty -Times 0 -Exactly -ParameterFilter { $Value -eq 1 }
    }
    It "checks NTP with w32tm /stripchart against time.windows.com before changing anything" {
        $null = Set-OZOLabTimeSource 3>&1
        Should -Invoke -CommandName Invoke-OZOLabW32tm -Times 1 -Exactly -ParameterFilter { ($Arguments -join "|") -eq "/stripchart|/computer:time.windows.com|/samples:3|/dataonly" }
    }
    It "changes nothing when the DC already uses the NTP servers (a rerun)" {
        $script:Fake.Enabled = 0
        $script:Fake.NtpServer = $script:PeerList
        $script:Fake.Type = "NTP"
        $null = Set-OZOLabTimeSource 3>&1
        Should -Invoke -CommandName Invoke-OZOLabW32tm -Times 0 -Exactly
        Should -Invoke -CommandName Set-ItemProperty -Times 0 -Exactly
        Should -Invoke -CommandName Restart-Service -Times 0 -Exactly
    }
    It "keeps the Hyper-V provider on, changes no w32tm setting and warns when <Case>" -ForEach @(
        @{ Case = "every NTP sample is an error"; Exit = 0; Output = @("Tracking time.windows.com [20.101.57.9:123].", "12:00:00, error: 0x800705B4", "12:00:02, error: 0x800705B4") }
        @{ Case = "w32tm /stripchart fails"; Exit = 1; Output = @("The following error occurred: No such host is known. (0x80072AF9)") }
    ) {
        $script:Fake.StripExit = $Exit
        $script:Fake.StripOutput = $Output
        $Warnings = @(Set-OZOLabTimeSource 3>&1 | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
        ($Warnings -join " ") | Should -Match "keeps the Hyper-V host as its time source"
        Should -Invoke -CommandName Invoke-OZOLabW32tm -Times 0 -Exactly -ParameterFilter { $Arguments[0] -eq "/config" }
        Should -Invoke -CommandName Set-ItemProperty -Times 0 -Exactly -ParameterFilter { $Value -eq 0 }
        Should -Invoke -CommandName Set-ItemProperty -Times 1 -Exactly -ParameterFilter { $Path -eq $script:ProviderKey -and $Value -eq 1 }
    }
    It "turns the Hyper-V provider back on and warns when w32tm <Step> fails" -ForEach @(@{ Step = "/config"; Key = "ConfigExit"; Restarts = 1 }, @{ Step = "/resync"; Key = "ResyncExit"; Restarts = 2 }) {
        $script:Fake[$Key] = 5
        $Warnings = @(Set-OZOLabTimeSource 3>&1 | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
        ($Warnings -join " ") | Should -Match ([Regex]::Escape("w32tm " + $Step + " failed with 5"))
        Should -Invoke -CommandName Set-ItemProperty -Times 1 -Exactly -ParameterFilter { $Path -eq $script:ProviderKey -and $Value -eq 1 }
        Should -Invoke -CommandName Restart-Service -Times $Restarts -Exactly -ParameterFilter { $Name -eq "w32time" } -Because "the service restarts after the revert, and after /config only if /config succeeded"
    }
    It "runs w32tm with a local Continue preference, so its errors can't stop the stage" {
        ($ServerAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Invoke-OZOLabW32tm" }, $true)).Body.Extent.Text | Should -Match '\$ErrorActionPreference = "Continue"'
    }
    It "is called in the second stage, after promotion (ADWS answering) and before the stage is marked done" {
        $Function = $ServerAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Invoke-OZOLabSecondBoot" }, $true)
        $Body = $Function.Body.Extent.Text
        $Body.IndexOf("Set-OZOLabTimeSource") | Should -BeGreaterThan $Body.IndexOf("Wait-OZOLabADWS")
        $Body.IndexOf("Set-OZOLabTimeSource") | Should -BeLessThan $Body.IndexOf('New-Item -Path $ConfiguredMarker')
        @(Get-TestCommand -Ast $ServerAst -Name "Set-OZOLabTimeSource").Count | Should -Be 1
    }
}
Describe "Directory configuration JSON" {
    BeforeAll {
        $Json = Get-Content -LiteralPath (Join-Path -Path $RepoRoot -ChildPath "Builds\Server\OZO AD Lab\ozo-ad-lab-configuration.json") -Raw | ConvertFrom-Json
    }
    It "has unique group names" {
        @($Json.ADGroups | Group-Object -Property Name | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name }) | Should -BeNullOrEmpty
    }
    It "defines every parent group before the group that joins it (the directory objects script creates groups in order)" {
        $Seen = @{}
        $Problems = ForEach ($Group in $Json.ADGroups) {
            ForEach ($Parent in $Group.Groups) { If ($Seen.ContainsKey($Parent) -eq $false) { $Group.Name + " -> " + $Parent } }
            $Seen[$Group.Name] = $true
        }
        @($Problems) | Should -BeNullOrEmpty
    }
    It "puts users only in groups it defines" {
        $Names = @($Json.ADGroups | ForEach-Object { $_.Name })
        @($Json.ADUsers | ForEach-Object { $User = $_; $User.Groups | Where-Object { $Names -notcontains $_ } | ForEach-Object { $User.SamAccountName + " -> " + $_ } }) | Should -BeNullOrEmpty
    }
    It "has unique user and OU names" {
        @($Json.ADUsers | Group-Object -Property SamAccountName | Where-Object { $_.Count -gt 1 }) | Should -BeNullOrEmpty
        @($Json.ADOrganizationalUnits | Group-Object -Property { $_.Name + "," + $_.Path } | Where-Object { $_.Count -gt 1 }) | Should -BeNullOrEmpty
    }
}

Describe "Repository contents" {
    It "tracks no Windows SIM catalog (.clg) files and ignores them" {
        Push-Location -LiteralPath $RepoRoot
        Try { @(& git ls-files -- "*.clg") | Should -BeNullOrEmpty } Finally { Pop-Location }
        Get-Content -LiteralPath (Join-Path -Path $RepoRoot -ChildPath ".gitignore") | Should -Contain "WIM/*/*.clg"
    }
}
