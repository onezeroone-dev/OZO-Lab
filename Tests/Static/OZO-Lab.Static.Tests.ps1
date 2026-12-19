# Static checks for the OZO Lab build files. They read the answer files, scripts and configuration JSON; they run nothing in them and need
# no Hyper-V, no lab VM and no network.

BeforeDiscovery {
    $RepoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    $AnswerFiles = @(
        @{ Role = "Server"; Path = Join-Path -Path $RepoRoot -ChildPath "Builds\Windows Server\Autounattend.xml" },
        @{ Role = "Client"; Path = Join-Path -Path $RepoRoot -ChildPath "Builds\Windows Client\Autounattend.xml" }
    )
    $BuildScripts = @(Get-ChildItem -Path (Join-Path -Path $RepoRoot -ChildPath "Builds") -Recurse -Filter "*.ps1" | ForEach-Object { @{ Name = $_.FullName.Substring($RepoRoot.Length + 1); Path = $_.FullName } })
    $OobeScripts = @(
        @{ Role = "Server"; Path = Join-Path -Path $RepoRoot -ChildPath "Builds\Windows Server\OZO AD Lab\oobesystem-synchronous.ps1" },
        @{ Role = "Client"; Path = Join-Path -Path $RepoRoot -ChildPath "Builds\Windows Client\OZO AD Lab\oobesystem-synchronous.ps1" }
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
        $Commands = @(Get-TestCommand -Ast $Ast -Name "Install-Module", "Install-Script", "Install-PackageProvider")
        # Every build script installs something (NuGet in specialize, the Gallery items in oobeSystem); an empty match would check nothing
        $Commands.Count | Should -BeGreaterThan 0
        ForEach ($Command in $Commands) {
            Get-TestParameterValue -Command $Command -Name "RequiredVersion" | Should -Not -BeNullOrEmpty -Because $Command.Extent.Text
            Get-TestParameterValue -Command $Command -Name "MinimumVersion" | Should -BeNullOrEmpty -Because $Command.Extent.Text
        }
    }
    It "never calls Install-Script or Save-Script, which install a script's unversioned module dependencies at their latest Gallery version (OZOLogger 1.2.0 broke the server build, 2026-12-08)" {
        $Ast = Get-TestAst -Path $Path
        @(Get-TestCommand -Ast $Ast -Name "Install-Script", "Save-Script") | ForEach-Object { $_.Extent.Text } | Should -BeNullOrEmpty
    }
    It "installs Gallery modules and scripts only from the PSGallery repository" {
        $Ast = Get-TestAst -Path $Path
        $Commands = @(Get-TestCommand -Ast $Ast -Name "Install-Module", "Install-Script")
        # Determine if this is an oobeSystem script, which installs the Gallery items; the specialize scripts install only NuGet, so an empty match is right there
        If ($Name -like "*oobesystem-synchronous.ps1") { $Commands.Count | Should -BeGreaterThan 0 }
        ForEach ($Command in $Commands) {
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
    Context "Test-OZOLabSignature" {
        BeforeAll {
            # Load the function and the signer allowlist from this script, so the real check runs with Test-Path and Get-AuthenticodeSignature mocked
            $Function = $Ast.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Test-OZOLabSignature" }, $true)
            If ($null -eq $Function) { Throw ("The " + $Role + " script has no Test-OZOLabSignature function.") }
            . ([ScriptBlock]::Create($Function.Extent.Text))
            $Assignment = $Ast.Find({ Param($Node) $Node -is [System.Management.Automation.Language.AssignmentStatementAst] -and $Node.Left.Extent.Text -eq '$AllowedSigners' }, $true)
            If ($null -eq $Assignment) { Throw ("The " + $Role + " script has no signer allowlist.") }
            . ([ScriptBlock]::Create($Assignment.Extent.Text))
            $Signers = @($AllowedSigners)
            # Get-TestSignerValue function; turns a case's short name into a subject or issuer: S0/S1 and I0/I1 are the allowlisted ones, U marks an upper-cased copy, Other is a stranger
            Function Get-TestSignerValue {
                Param ([String]$Name)
                Switch ($Name) {
                    "S0" { Return $Signers[0].Subject }
                    "S1" { Return $Signers[1].Subject }
                    "I0" { Return $Signers[0].Issuer }
                    "I1" { Return $Signers[1].Issuer }
                    "US0" { Return $Signers[0].Subject.ToUpperInvariant() }
                    "UI0" { Return $Signers[0].Issuer.ToUpperInvariant() }
                    "Other" { Return "CN=Someone Else, O=Someone Else, C=US" }
                }
                Throw ("Unknown signer value " + $Name)
            }
        }
        BeforeEach {
            $script:Signature = $null
            Mock -CommandName Test-Path -MockWith { $true }
            Mock -CommandName Get-AuthenticodeSignature -MockWith { $script:Signature }
            Mock -CommandName Write-Warning -MockWith { }
        }
        It "has two allowlisted signers, each with a subject and an issuer" {
            $Signers.Count | Should -Be 2
            ForEach ($Signer in $Signers) {
                $Signer.Subject | Should -Not -BeNullOrEmpty
                $Signer.Issuer | Should -Not -BeNullOrEmpty
            }
        }
        It "returns true for a valid signature from allowlisted signer <Index>" -ForEach @(@{ Index = 0 }, @{ Index = 1 }) {
            $script:Signature = [PSCustomObject]@{ Status = [System.Management.Automation.SignatureStatus]::Valid; SignerCertificate = [PSCustomObject]@{ Subject = $Signers[$Index].Subject; Issuer = $Signers[$Index].Issuer } }
            Test-OZOLabSignature -Path "C:\Lab\ozo-test.ps1" | Should -BeTrue
            Should -Invoke -CommandName Get-AuthenticodeSignature -Times 1 -Exactly -ParameterFilter { $PesterBoundParameters.FilePath -eq "C:\Lab\ozo-test.ps1" }
        }
        It "returns false for status <Status>, subject <Subject> and issuer <Issuer> (<Case>)" -ForEach @(
            @{ Case = "right subject, wrong issuer"; Status = "Valid"; Subject = "S0"; Issuer = "Other" }
            @{ Case = "wrong subject, right issuer"; Status = "Valid"; Subject = "Other"; Issuer = "I0" }
            @{ Case = "subject of one signer, issuer of the other"; Status = "Valid"; Subject = "S0"; Issuer = "I1" }
            @{ Case = "subject differs only in case"; Status = "Valid"; Subject = "US0"; Issuer = "I0" }
            @{ Case = "issuer differs only in case"; Status = "Valid"; Subject = "S0"; Issuer = "UI0" }
            @{ Case = "not signed, allowlisted signer"; Status = "NotSigned"; Subject = "S0"; Issuer = "I0" }
            @{ Case = "hash mismatch, allowlisted signer"; Status = "HashMismatch"; Subject = "S1"; Issuer = "I1" }
        ) {
            $SubjectValue = Get-TestSignerValue -Name $Subject
            $IssuerValue = Get-TestSignerValue -Name $Issuer
            # A case-only difference must really differ, or the case would test nothing
            If ($Subject -like "U*") { $SubjectValue | Should -Not -BeExactly $Signers[0].Subject }
            If ($Issuer -like "U*") { $IssuerValue | Should -Not -BeExactly $Signers[0].Issuer }
            $script:Signature = [PSCustomObject]@{ Status = [System.Management.Automation.SignatureStatus]$Status; SignerCertificate = [PSCustomObject]@{ Subject = $SubjectValue; Issuer = $IssuerValue } }
            Test-OZOLabSignature -Path "C:\Lab\ozo-test.ps1" | Should -BeFalse
            Should -Invoke -CommandName Get-AuthenticodeSignature -Times 1 -Exactly
        }
        It "returns false, without reading a signature, when the file is missing" {
            Mock -CommandName Test-Path -MockWith { $false }
            Test-OZOLabSignature -Path "C:\Lab\missing.ps1" | Should -BeFalse
            Should -Invoke -CommandName Get-AuthenticodeSignature -Times 0 -Exactly
        }
    }
    It "runs the setup script only after the signature check, and never directly by path" {
        $Check = $Text.IndexOf("Test-OZOLabSignature -Path `$EventLogSetupPath")
        $Run = $Text.IndexOf("-File `$EventLogSetupPath")
        $Check | Should -BeGreaterThan -1
        $Run | Should -BeGreaterThan $Check
        $Text | Should -Not -Match '&\s*"C:\\Program Files\\WindowsPowerShell\\Scripts\\ozo-windows-event-log-provider-setup\.ps1"'
    }
}

Describe "Machine Path wrappers in the <Role> oobeSystem script" -ForEach $OobeScripts {
    # Static only: the wrappers read and write the real machine Path, so they are never run here; the behaviour tests mock them
    BeforeAll {
        $Ast = Get-TestAst -Path $Path
        Function Get-TestWrapper {
            # Returns the named function definition, or throws so a missing function fails the test
            Param ($Ast, [String]$Name)
            $Function = $Ast.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq $Name }, $true)
            If ($null -eq $Function) { Throw ("The script has no " + $Name + " function.") }
            Return $Function
        }
        Function Find-TestEnvironmentWrite {
            # Returns every AST node that names a way to write a persistent environment variable
            Param ($Ast)
            # Every member call or reference named SetEnvironmentVariable, static or not, and any string that names it (for a call by reflection or Invoke-Expression), setx or the registry's Session Manager key; a command's name and a bare-word argument are strings too
            Return @($Ast.FindAll({ Param($Node) ($Node -is [System.Management.Automation.Language.MemberExpressionAst] -and $Node.Member.Extent.Text.Trim('"', "'") -eq "SetEnvironmentVariable") -or (($Node -is [System.Management.Automation.Language.StringConstantExpressionAst] -or $Node -is [System.Management.Automation.Language.ExpandableStringExpressionAst]) -and $Node.Value -match "SetEnvironmentVariable|\bsetx\b|Session Manager") }, $true))
        }
    }
    It "Set-OZOLabMachinePath takes one parameter, Value, and its body is exactly the machine-scope SetEnvironmentVariable call" {
        $Function = Get-TestWrapper -Ast $Ast -Name "Set-OZOLabMachinePath"
        @($Function.Body.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath }) | Should -Be @("Value")
        $Function.Body.BeginBlock | Should -BeNullOrEmpty
        $Function.Body.ProcessBlock | Should -BeNullOrEmpty
        $Statements = @($Function.Body.EndBlock.Statements)
        $Statements.Count | Should -Be 1
        $Statements[0].Extent.Text | Should -BeExactly '[Environment]::SetEnvironmentVariable("Path", $Value, "Machine")'
    }
    It "Get-OZOLabMachinePath's body is exactly the machine-scope GetEnvironmentVariable call" {
        $Function = Get-TestWrapper -Ast $Ast -Name "Get-OZOLabMachinePath"
        $Function.Body.ParamBlock | Should -BeNullOrEmpty
        $Function.Body.BeginBlock | Should -BeNullOrEmpty
        $Function.Body.ProcessBlock | Should -BeNullOrEmpty
        $Statements = @($Function.Body.EndBlock.Statements)
        $Statements.Count | Should -Be 1
        $Statements[0].Extent.Text | Should -BeExactly 'Return [Environment]::GetEnvironmentVariable("Path", "Machine")'
    }
    It "writes persistent environment variables (SetEnvironmentVariable, setx or the Session Manager registry key) nowhere but in Set-OZOLabMachinePath" {
        $Function = Get-TestWrapper -Ast $Ast -Name "Set-OZOLabMachinePath"
        $Uses = @(Find-TestEnvironmentWrite -Ast $Ast)
        $Outside = @($Uses | Where-Object { $_.Extent.StartOffset -lt $Function.Extent.StartOffset -or $_.Extent.EndOffset -gt $Function.Extent.EndOffset } | ForEach-Object { "line " + $_.Extent.StartLineNumber + ": " + $_.Extent.Text })
        $Outside | Should -BeNullOrEmpty
        @($Uses | Where-Object { $_ -is [System.Management.Automation.Language.MemberExpressionAst] }).Count | Should -Be 1
    }
    It "would find this stray write: <_>" -ForEach @(
        '[Environment]::SetEnvironmentVariable("Path", "x", "Machine")'
        'setx Path x /M'
        '& "C:\Windows\System32\setx.exe" Path x /M'
        'cmd.exe /c "SETX Path x /M"'
        'cmd.exe /c "setx Path $Value /M"'
        'Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment" -Name Path -Value x'
        'reg.exe add "HKLM\SYSTEM\CurrentControlSet\Control\session manager\Environment" /v Path /d x /f'
        'Set-ItemProperty -Path "$Control\Session Manager\Environment" -Name Path -Value x'
    ) {
        # Parsed only, never run
        @(Find-TestEnvironmentWrite -Ast ([System.Management.Automation.Language.Parser]::ParseInput($_, [Ref]$null, [Ref]$null))) | Should -Not -BeNullOrEmpty
    }
}

Describe "Server build" {
    BeforeAll {
        $Specialize = Get-Content -LiteralPath (Join-Path -Path $RepoRoot -ChildPath "Builds\Windows Server\OZO AD Lab\specialize-synchronous.ps1") -Raw
        $OobePath = Join-Path -Path $RepoRoot -ChildPath "Builds\Windows Server\OZO AD Lab\oobesystem-synchronous.ps1"
        $Oobe = Get-Content -LiteralPath $OobePath -Raw
        $OobeAst = Get-TestAst -Path $OobePath
        # Always stub the DHCP Server and DFS Namespace cmdlets the waits call, with the parameters they use, whether or not their modules are installed; a function wins over a cmdlet, so the mocks wrap these stubs and never the real module (or its WinPSCompat proxy on PowerShell 7)
        $null = New-Item -Path "Function:\script:Get-DhcpServerSetting" -Value { [CmdletBinding()] Param () } -Force
        $null = New-Item -Path "Function:\script:Get-DfsnRoot" -Value { [CmdletBinding()] Param ([String]$Path) } -Force
        $null = New-Item -Path "Function:\script:New-DfsnRoot" -Value { [CmdletBinding()] Param ([String]$TargetPath, [String]$Type, [String]$Path) } -Force
    }
    AfterAll {
        # Remove the stubs so no later test resolves these names to them
        Remove-Item -Path "Function:\script:Get-DhcpServerSetting", "Function:\script:Get-DfsnRoot", "Function:\script:New-DfsnRoot" -ErrorAction SilentlyContinue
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
    It "waits for the DHCP server before the first DHCP call in the second stage" {
        $Function = $OobeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Invoke-OZOLabSecondBoot" }, $true)
        $Body = $Function.Body.Extent.Text
        $Wait = $Body.IndexOf("Wait-OZOLabDhcpServer")
        $Wait | Should -BeGreaterThan -1
        ForEach ($Call in @("netsh dhcp", "Get-DhcpServerInDC", "Add-DhcpServerInDC", "Set-DhcpServerv4DnsSetting", "Get-DhcpServerv4Scope", "Set-DhcpServerv4OptionValue")) {
            $Wait | Should -BeLessThan $Body.IndexOf($Call) -Because "$Call needs the DHCP server running"
        }
    }
    It "restarts and waits for the DHCP server after authorizing it, before configuring it" {
        $Function = $OobeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Invoke-OZOLabSecondBoot" }, $true)
        $Body = $Function.Body.Extent.Text
        $Restart = $Body.IndexOf('Restart-Service -Name "DHCPServer"')
        $Restart | Should -BeGreaterThan $Body.IndexOf("Add-DhcpServerInDC")
        $Body.IndexOf("Wait-OZOLabDhcpServer", $Restart) | Should -BeGreaterThan $Restart
        $Body.IndexOf("Wait-OZOLabDhcpServer", $Restart) | Should -BeLessThan $Body.IndexOf("Set-DhcpServerv4DnsSetting")
    }
    It "starts a stopped DHCP Server service and waits with a bounded timeout" {
        $Function = $OobeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Wait-OZOLabDhcpServer" }, $true)
        $Function | Should -Not -BeNullOrEmpty
        $Body = $Function.Body.Extent.Text
        $Body | Should -Match 'Start-Service -Name "DHCPServer"'
        $Body | Should -Match 'Get-DhcpServerSetting'
        $Body | Should -Match '\$Deadline'
        $Body | Should -Match 'Throw'
        $Body | Should -Not -Match 'Set-Service|sc\.exe'
    }
    It "regression: throws when the DHCP server hasn't answered by the deadline, after waiting" {
        # Load the function itself and run it with stubs: the server never answers, and the clock passes the deadline after the first try
        $Function = $OobeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Wait-OZOLabDhcpServer" }, $true)
        $null = New-Item -Path "Function:\script:Wait-OZOLabDhcpServer" -Value $Function.Body.GetScriptBlock() -Force
        $script:Clock = [DateTime]"2026-01-01T00:00:00"
        Mock -CommandName Get-Date -MockWith { $Now = $script:Clock; $script:Clock = $script:Clock.AddMinutes(11); $Now }
        Mock -CommandName Get-Service -MockWith { throw "The RPC server is unavailable" }
        Mock -CommandName Start-Service -MockWith { }
        # Guard against a never-give-up regression, which would otherwise hang the suite (Pester has no per-test timeout)
        $script:Sleeps = 0
        Mock -CommandName Start-Sleep -MockWith { $script:Sleeps++; If ($script:Sleeps -gt 50) { throw "runaway: the wait loop didn't stop" } }
        Mock -CommandName Write-Host -MockWith { }
        { Wait-OZOLabDhcpServer } | Should -Throw -ExpectedMessage "The DHCP server didn't answer within 10 minutes."
        Should -Invoke -CommandName Get-Service -Times 1 -Exactly
        Should -Invoke -CommandName Start-Sleep -Times 1 -Exactly
    }
    It "adds the DFS root through Wait-OZOLabDfsnRoot, after waiting for ADWS, and never calls New-DfsnRoot directly in the stage (D14)" {
        $Function = $OobeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Invoke-OZOLabSecondBoot" }, $true)
        @(Get-TestCommand -Ast $Function -Name "Wait-OZOLabDfsnRoot").Count | Should -Be 1
        @(Get-TestCommand -Ast $Function -Name "New-DfsnRoot").Count | Should -Be 0
        $Function.Body.Extent.Text.IndexOf("Wait-OZOLabADWS") | Should -BeLessThan $Function.Body.Extent.Text.IndexOf("Wait-OZOLabDfsnRoot")
    }
    It "regression: Wait-OZOLabDfsnRoot restarts Dfs once, retries New-DfsnRoot, logs the tries, and succeeds once accepted (D14)" {
        $Function = $OobeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Wait-OZOLabDfsnRoot" }, $true)
        $Function | Should -Not -BeNullOrEmpty
        $null = New-Item -Path "Function:\script:Wait-OZOLabDfsnRoot" -Value $Function.Body.GetScriptBlock() -Force
        $script:Calls = 0
        Mock -CommandName Get-DfsnRoot -MockWith { $null }
        Mock -CommandName New-DfsnRoot -MockWith { $script:Calls++; If ($script:Calls -lt 3) { throw "One or more parameter values passed to the method were invalid." } }
        Mock -CommandName Test-Path -MockWith { $true }
        Mock -CommandName Restart-Service -MockWith { }
        Mock -CommandName Start-Sleep -MockWith { }
        Mock -CommandName Write-Host -MockWith { }
        { Wait-OZOLabDfsnRoot } | Should -Not -Throw
        Should -Invoke -CommandName Restart-Service -Times 1 -Exactly -ParameterFilter { $Name -eq "Dfs" }
        Should -Invoke -CommandName New-DfsnRoot -Times 3 -Exactly
        Should -Invoke -CommandName Write-Host -Times 2 -Exactly -ParameterFilter { $Object -like "Waiting for DFS Namespace: One or more parameter values*" }
        Should -Invoke -CommandName Write-Host -Times 1 -Exactly -ParameterFilter { $Object -like "*after 3 tries*" }
    }
    It "regression: Wait-OZOLabDfsnRoot throws when the root isn't accepted by the deadline (D14)" {
        $Function = $OobeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Wait-OZOLabDfsnRoot" }, $true)
        $null = New-Item -Path "Function:\script:Wait-OZOLabDfsnRoot" -Value $Function.Body.GetScriptBlock() -Force
        $script:Clock = [DateTime]"2026-01-01T00:00:00"
        Mock -CommandName Get-Date -MockWith { $Now = $script:Clock; $script:Clock = $script:Clock.AddMinutes(11); $Now }
        Mock -CommandName Get-DfsnRoot -MockWith { $null }
        Mock -CommandName New-DfsnRoot -MockWith { throw "One or more parameter values passed to the method were invalid." }
        Mock -CommandName Test-Path -MockWith { $true }
        Mock -CommandName Restart-Service -MockWith { }
        # Guard against a never-give-up regression, which would otherwise hang the suite (Pester has no per-test timeout)
        $script:Sleeps = 0
        Mock -CommandName Start-Sleep -MockWith { $script:Sleeps++; If ($script:Sleeps -gt 50) { throw "runaway: the wait loop didn't stop" } }
        Mock -CommandName Write-Host -MockWith { }
        { Wait-OZOLabDfsnRoot } | Should -Throw -ExpectedMessage "The DFS Namespace service didn't accept the root \\contoso.com\Share within 20 minutes (2 tries)."
        Should -Invoke -CommandName New-DfsnRoot -Times 2 -Exactly
    }
    Context "Wait-OZOLabDfsnRoot paths (D14)" {
        BeforeAll {
            # Load the function from the server script; the DFS Namespace stubs come from the Describe block
            $Function = $OobeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Wait-OZOLabDfsnRoot" }, $true)
            If ($null -eq $Function) { Throw "The server script has no Wait-OZOLabDfsnRoot function." }
            $null = New-Item -Path "Function:\script:Wait-OZOLabDfsnRoot" -Value $Function.Body.GetScriptBlock() -Force
        }
        BeforeEach {
            Mock -CommandName Get-DfsnRoot -MockWith { $null }
            Mock -CommandName New-DfsnRoot -MockWith { }
            Mock -CommandName Test-Path -MockWith { $true }
            Mock -CommandName Restart-Service -MockWith { }
            # Guard against a never-give-up regression, which would otherwise hang the suite (Pester has no per-test timeout)
            $script:Sleeps = 0
            Mock -CommandName Start-Sleep -MockWith { $script:Sleeps++; If ($script:Sleeps -gt 50) { throw "runaway: the wait loop didn't stop" } }
            Mock -CommandName Write-Host -MockWith { }
        }
        It "returns at once, restarting and adding nothing, when the root already exists" {
            Mock -CommandName Get-DfsnRoot -MockWith { [PSCustomObject]@{ Path = "\\contoso.com\Share"; State = "Online" } }
            { Wait-OZOLabDfsnRoot } | Should -Not -Throw
            Should -Invoke -CommandName Restart-Service -Times 0 -Exactly
            Should -Invoke -CommandName New-DfsnRoot -Times 0 -Exactly
            Should -Invoke -CommandName Test-Path -Times 0 -Exactly
            Should -Invoke -CommandName Write-Host -Times 1 -Exactly -ParameterFilter { $Object -eq "The DFS root \\contoso.com\Share already exists." }
        }
        It "waits a bounded time for an unreachable SYSVOL, then carries on: restarts Dfs once and adds the root" {
            # SYSVOL never answers, and the clock passes the 10-minute SYSVOL deadline after the first check
            $script:Clock = [DateTime]"2026-01-01T00:00:00"
            Mock -CommandName Get-Date -MockWith { $Now = $script:Clock; $script:Clock = $script:Clock.AddMinutes(11); $Now }
            Mock -CommandName Test-Path -MockWith { $false }
            { Wait-OZOLabDfsnRoot } | Should -Not -Throw
            Should -Invoke -CommandName Test-Path -Times 1 -Exactly -ParameterFilter { $PesterBoundParameters.LiteralPath -eq "\\contoso.com\SYSVOL" }
            Should -Invoke -CommandName Write-Host -Times 1 -Exactly -ParameterFilter { $Object -eq "Waiting for \\contoso.com\SYSVOL..." }
            Should -Invoke -CommandName Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 15 }
            Should -Invoke -CommandName Restart-Service -Times 1 -Exactly -ParameterFilter { $Name -eq "Dfs" }
            Should -Invoke -CommandName New-DfsnRoot -Times 1 -Exactly
            Should -Invoke -CommandName Write-Host -Times 1 -Exactly -ParameterFilter { $Object -like "*exists after 1 tries*" }
        }
        It "re-checks the root inside the loop and stops adding it once an earlier try created it" {
            # Get-DfsnRoot: nothing at the start and at the first try; the root at the second try, as if the first New-DfsnRoot had worked late
            $script:Lookups = 0
            Mock -CommandName Get-DfsnRoot -MockWith { $script:Lookups++; If ($script:Lookups -ge 3) { [PSCustomObject]@{ Path = "\\contoso.com\Share"; State = "Online" } } }
            $script:Adds = 0
            Mock -CommandName New-DfsnRoot -MockWith { $script:Adds++; If ($script:Adds -eq 1) { throw "One or more parameter values passed to the method were invalid." } }
            { Wait-OZOLabDfsnRoot } | Should -Not -Throw
            Should -Invoke -CommandName New-DfsnRoot -Times 1 -Exactly
            Should -Invoke -CommandName Get-DfsnRoot -Times 3 -Exactly
            Should -Invoke -CommandName Write-Host -Times 1 -Exactly -ParameterFilter { $Object -like "*exists after 2 tries*" }
        }
    }
    It "turns access-based enumeration back on right after Wait-OZOLabDfsnRoot, unconditionally, in the second stage (D28)" {
        $Function = $OobeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Invoke-OZOLabSecondBoot" }, $true)
        $Wait = @(Get-TestCommand -Ast $Function -Name "Wait-OZOLabDfsnRoot")
        $Enable = @(Get-TestCommand -Ast $Function -Name "Enable-OZOLabShareAccessBasedEnumeration")
        $Enable.Count | Should -Be 1
        $Wait.Count | Should -Be 1
        $Wait[0].Extent.StartOffset | Should -BeLessThan $Enable[0].Extent.StartOffset
        # A top-level statement of the stage (not inside an If), so it runs whether the root was just created or already existed
        $Enable[0].Parent.Parent | Should -Be $Function.Body.EndBlock
        # The statement immediately after the wait, so nothing (above all the stage-2 marker write) can come between them
        $Statements = @($Function.Body.EndBlock.Statements)
        $WaitIndex = [Array]::IndexOf($Statements, $Wait[0].Parent)
        $WaitIndex | Should -BeGreaterOrEqual 0 -Because "Wait-OZOLabDfsnRoot is a top-level statement of the stage"
        $WaitIndex | Should -BeLessThan ($Statements.Count - 1)
        [Object]::ReferenceEquals($Statements[$WaitIndex + 1], $Enable[0].Parent) | Should -BeTrue -Because "the ABE call must come right after Wait-OZOLabDfsnRoot"
        # Before the stage-2 marker write, so a restart between them can't skip ABE for good
        $Marker = @(Get-TestCommand -Ast $Function -Name "New-Item" | Where-Object { [String](Get-TestParameterValue -Command $_ -Name "Path") -eq '$ConfiguredMarker' })
        $Marker.Count | Should -Be 1
        $Enable[0].Extent.StartOffset | Should -BeLessThan $Marker[0].Extent.StartOffset
        # The DFS and SMB setters are only in the helper, so the stage itself can't fail on them
        @(Get-TestCommand -Ast $Function -Name @("Set-DfsnRoot", "Set-SmbShare")).Count | Should -Be 0
    }
    Context "Enable-OZOLabShareAccessBasedEnumeration (D28)" {
        BeforeAll {
            # Load the function from the server script
            $Function = $OobeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Enable-OZOLabShareAccessBasedEnumeration" }, $true)
            If ($null -eq $Function) { Throw "The server script has no Enable-OZOLabShareAccessBasedEnumeration function." }
            $null = New-Item -Path "Function:\script:Enable-OZOLabShareAccessBasedEnumeration" -Value $Function.Body.GetScriptBlock() -Force
            # Always stub the DFS Namespace and SMB cmdlets with the parameters the helper uses, whether or not their modules are installed; a function wins over a cmdlet, so the mocks wrap these stubs and never the real module (or its WinPSCompat proxy on PowerShell 7)
            $null = New-Item -Path "Function:\script:Set-DfsnRoot" -Value { [CmdletBinding(SupportsShouldProcess = $true)] Param ([String]$Path, [Boolean]$EnableAccessBasedEnumeration) } -Force
            $null = New-Item -Path "Function:\script:Set-SmbShare" -Value { [CmdletBinding(SupportsShouldProcess = $true)] Param ([String[]]$Name, [String]$FolderEnumerationMode, [Switch]$Force) } -Force
        }
        AfterAll {
            # Remove the stubs so no later test resolves Set-DfsnRoot or Set-SmbShare to them
            Remove-Item -Path "Function:\script:Set-DfsnRoot", "Function:\script:Set-SmbShare" -ErrorAction SilentlyContinue
        }
        BeforeEach {
            Mock -CommandName Set-DfsnRoot -MockWith { }
            Mock -CommandName Set-SmbShare -MockWith { }
            Mock -CommandName Write-Host -MockWith { }
            Mock -CommandName Write-Warning -MockWith { }
        }
        It "turns ABE on for the namespace and its root share, without a prompt, and warns about nothing" {
            { Enable-OZOLabShareAccessBasedEnumeration } | Should -Not -Throw
            Should -Invoke -CommandName Set-DfsnRoot -Times 1 -Exactly -ParameterFilter { $Path -eq "\\contoso.com\Share" -and $EnableAccessBasedEnumeration -eq $true -and $PesterBoundParameters.ErrorAction -eq "Stop" -and $PesterBoundParameters.Confirm -eq $false }
            Should -Invoke -CommandName Set-SmbShare -Times 1 -Exactly -ParameterFilter { @($Name) -contains "Share" -and [String]$FolderEnumerationMode -eq "AccessBased" -and $Force -eq $true -and $PesterBoundParameters.ErrorAction -eq "Stop" }
            Should -Invoke -CommandName Write-Warning -Times 0 -Exactly
        }
        It "sets the namespace before the share, because the DFS Namespace service may rewrite the root share's setting" {
            $script:Order = [System.Collections.Generic.List[String]]::new()
            Mock -CommandName Set-DfsnRoot -MockWith { $script:Order.Add("Set-DfsnRoot") }
            Mock -CommandName Set-SmbShare -MockWith { $script:Order.Add("Set-SmbShare") }
            Enable-OZOLabShareAccessBasedEnumeration
            ($script:Order -join ",") | Should -Be "Set-DfsnRoot,Set-SmbShare"
        }
        It "warns and doesn't throw when Set-DfsnRoot fails, and still sets the share" {
            Mock -CommandName Set-DfsnRoot -MockWith { throw "Access is denied." }
            { Enable-OZOLabShareAccessBasedEnumeration } | Should -Not -Throw
            Should -Invoke -CommandName Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like "*namespace \\contoso.com\Share*left as it was*Access is denied.*" }
            Should -Invoke -CommandName Set-SmbShare -Times 1 -Exactly
        }
        It "warns and doesn't throw when Set-SmbShare fails" {
            Mock -CommandName Set-SmbShare -MockWith { throw "The share doesn't exist." }
            { Enable-OZOLabShareAccessBasedEnumeration } | Should -Not -Throw
            Should -Invoke -CommandName Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like "*share \\dc.contoso.com\Share*left as it was*The share doesn't exist.*" }
        }
        It "doesn't throw even when both fail, so stage 2 isn't counted as failed" {
            Mock -CommandName Set-DfsnRoot -MockWith { throw "boom 1" }
            Mock -CommandName Set-SmbShare -MockWith { throw "boom 2" }
            { Enable-OZOLabShareAccessBasedEnumeration } | Should -Not -Throw
            Should -Invoke -CommandName Write-Warning -Times 2 -Exactly
        }
        It "is idempotent: a rerun sets the same values again and warns about nothing" {
            Enable-OZOLabShareAccessBasedEnumeration
            Enable-OZOLabShareAccessBasedEnumeration
            Should -Invoke -CommandName Set-DfsnRoot -Times 2 -Exactly -ParameterFilter { $EnableAccessBasedEnumeration -eq $true }
            Should -Invoke -CommandName Set-SmbShare -Times 2 -Exactly -ParameterFilter { [String]$FolderEnumerationMode -eq "AccessBased" }
            Should -Invoke -CommandName Write-Warning -Times 0 -Exactly
        }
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
    It "names the computer dc in the specialize pass, and nowhere else" {
        [Xml]$Xml = Get-Content -LiteralPath (Join-Path -Path $RepoRoot -ChildPath "Builds\Windows Server\Autounattend.xml") -Raw
        $Namespace = New-Object -TypeName System.Xml.XmlNamespaceManager -ArgumentList $Xml.NameTable
        $Namespace.AddNamespace("u", "urn:schemas-microsoft-com:unattend")
        $Names = @($Xml.SelectNodes("//u:ComputerName", $Namespace))
        $Names.Count | Should -Be 1
        $Names[0].InnerText | Should -BeExactly "dc"
        $Names[0].ParentNode.GetAttribute("name") | Should -Be "Microsoft-Windows-Shell-Setup"
        $Names[0].ParentNode.ParentNode.GetAttribute("pass") | Should -Be "specialize"
    }
    It "refuses to start stage 1 unless the computer is named dc, before any Gallery install or the forest" {
        $Function = $OobeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Invoke-OZOLabFirstBoot" }, $true)
        $Guard = $Function.Body.Find({ Param($Node) $Node -is [System.Management.Automation.Language.IfStatementAst] -and $Node.Clauses[0].Item1.Extent.Text -match 'COMPUTERNAME' }, $true)
        $Guard | Should -Not -BeNullOrEmpty
        $Body = $Function.Body.Extent.Text
        $GuardAt = $Guard.Extent.StartOffset - $Function.Body.Extent.StartOffset
        $GuardAt | Should -BeLessThan $Body.IndexOf("Install-OZOLabGalleryItem")
        $GuardAt | Should -BeLessThan $Body.IndexOf("Install-ADDSForest")
        # D12: the guard comes right after counting the attempt and registering the rerun task, before any change to the computer
        $Statements = @($Function.Body.EndBlock.Statements)
        $Statements.Count | Should -BeGreaterThan 3
        @($Statements[0..1] | ForEach-Object { $_.PipelineElements[0].GetCommandName() }) | Should -Be @("Step-OZOLabAttempt", "Register-OZOLabTask")
        [Object]::ReferenceEquals($Statements[2], $Guard) | Should -BeTrue
        ForEach ($Change in @("Set-ItemProperty", "reg add", "Set-ExecutionPolicy")) {
            $Body.IndexOf($Change) | Should -BeGreaterThan $GuardAt -Because "$Change changes the computer"
        }
        $Saved = $Env:COMPUTERNAME
        Try {
            $Env:COMPUTERNAME = "WIN-8K4D8B9QU4A"
            { & ([ScriptBlock]::Create($Guard.Extent.Text)) } | Should -Throw "*WIN-8K4D8B9QU4A*not dc*"
            $Env:COMPUTERNAME = "DC"
            { & ([ScriptBlock]::Create($Guard.Extent.Text)) } | Should -Not -Throw
        } Finally {
            $Env:COMPUTERNAME = $Saved
        }
    }
    It "warns, without failing the stage, when the event log provider setup script exits with a non-zero code" {
        $Run = @(Get-TestCommand -Ast $OobeAst -Name "powershell.exe" | Where-Object { $_.Extent.Text -match '-File \$EventLogSetupPath$' })
        $Run.Count | Should -Be 1
        # The statement right after the call, in the same block, must check the exit code
        $Statements = @($Run[0].Parent.Parent.Statements)
        $Index = [Array]::IndexOf($Statements, $Run[0].Parent)
        $Index | Should -BeGreaterThan -1
        $Check = $Statements[$Index + 1]
        $Check | Should -BeOfType ([System.Management.Automation.Language.IfStatementAst])
        $Check.Clauses[0].Item1.Extent.Text | Should -Be '$LASTEXITCODE -ne 0'
        @(Get-TestCommand -Ast $Check.Clauses[0].Item2 -Name "Write-Warning").Count | Should -Be 1
        # A failed setup is logged, not retried: no throw
        $Check.Clauses[0].Item2.Find({ Param($Node) $Node -is [System.Management.Automation.Language.ThrowStatementAst] }, $true) | Should -BeNullOrEmpty
    }
    It "runs the DHCP cmdlets against the local server, not a hard-coded name" {
        $Oobe | Should -Not -Match '-ComputerName\s+"dc\.contoso\.com"'
    }
}

Describe "Client build" {
    BeforeAll {
        [Xml]$ClientXml = Get-Content -LiteralPath (Join-Path -Path $RepoRoot -ChildPath "Builds\Windows Client\Autounattend.xml") -Raw
        $ClientNamespace = New-Object -TypeName System.Xml.XmlNamespaceManager -ArgumentList $ClientXml.NameTable
        $ClientNamespace.AddNamespace("u", "urn:schemas-microsoft-com:unattend")
        $OobePath = Join-Path -Path $RepoRoot -ChildPath "Builds\Windows Client\OZO AD Lab\oobesystem-synchronous.ps1"
        $Oobe = Get-Content -LiteralPath $OobePath -Raw
        $OobeAst = Get-TestAst -Path $OobePath
        $SpecializePath = Join-Path -Path $RepoRoot -ChildPath "Builds\Windows Client\OZO AD Lab\specialize-synchronous.ps1"
        $SpecializeAst = Get-TestAst -Path $SpecializePath
        # Get-TestTopLevelOffset function; returns the start offset of the first top-level statement (outside any function) that calls a command
        Function Get-TestTopLevelOffset {
            Param ($Ast, [String]$Name)
            $Calls = @(Get-TestCommand -Ast $Ast -Name $Name | Where-Object { $Node = $_.Parent; While ($null -ne $Node -and $Node -isnot [System.Management.Automation.Language.FunctionDefinitionAst]) { $Node = $Node.Parent }; $null -eq $Node })
            If ($Calls.Count -eq 0) { Return -1 }
            Return ($Calls | ForEach-Object { $_.Extent.StartOffset } | Measure-Object -Minimum).Minimum
        }
    }
    It "leaves the client's host name to Windows Setup, so any number of clients can be installed from the same ISO without sharing a computer object" {
        $Node = $ClientXml.SelectSingleNode("//u:settings[@pass='specialize']/u:component[@name='Microsoft-Windows-Shell-Setup']/u:ComputerName", $ClientNamespace)
        $Node | Should -Not -BeNullOrEmpty
        $Node.InnerText | Should -BeNullOrEmpty
    }
    It "waits for a domain controller with the domain locator, with a deadline, renewing the DHCP lease while there is no address" {
        $Function = $OobeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Wait-OZOLabDomainController" }, $true)
        $Function | Should -Not -BeNullOrEmpty
        $Body = $Function.Body.Extent.Text
        $Body | Should -Match 'nltest\.exe \("/dsgetdc:" \+ \$DomainName\) /force'
        $Body | Should -Match '\$LASTEXITCODE -eq 0'
        $Body | Should -Match '\$Deadline'
        $Body | Should -Match 'ipconfig\.exe /renew'
        $Oobe | Should -Match '\$DomainName\s+= "contoso\.com"'
    }
    It "waits up to 45 minutes for the domain controller, which may still be building when both VMs start together" {
        $Oobe | Should -Match '(?m)^\$DomainWaitMinutes\s+= 45\r?$'
    }
    It "logs that the client is already in the domain when the unattended join worked" {
        $Oobe | Should -Match 'Write-Host \("Already in " \+ \$DomainName \+ " \(unattended join\)\."\)'
    }
    It "installs the pinned NuGet provider again after the domain controller answers and before the Gallery installs, with the same version as the specialize pass" {
        $SpecializeVersion = ($SpecializeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.AssignmentStatementAst] -and $Node.Left.Extent.Text -eq '$NuGetProviderVersion' }, $true)).Right.Extent.Text
        $OobeVersion = ($OobeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.AssignmentStatementAst] -and $Node.Left.Extent.Text -eq '$NuGetProviderVersion' }, $true)).Right.Extent.Text
        $OobeVersion | Should -Not -BeNullOrEmpty
        $OobeVersion | Should -Be $SpecializeVersion
        $Provider = Get-TestTopLevelOffset -Ast $OobeAst -Name "Install-PackageProvider"
        $Provider | Should -BeGreaterThan (Get-TestTopLevelOffset -Ast $OobeAst -Name "Wait-OZOLabDomainController")
        $Provider | Should -BeLessThan (Get-TestTopLevelOffset -Ast $OobeAst -Name "Install-Module")
    }
    It "records a failure of <_> for the restart message" -ForEach @("Install-PackageProvider", "Install-Module", "Install-OZOLabGalleryScript", "Register-OZOLabFinalRestart") {
        $CommandName = $_
        $Call = @(Get-TestCommand -Ast $OobeAst -Name $CommandName | Where-Object { $Node = $_.Parent; While ($null -ne $Node -and $Node -isnot [System.Management.Automation.Language.FunctionDefinitionAst]) { $Node = $Node.Parent }; $null -eq $Node })[0]
        $Call | Should -Not -BeNullOrEmpty
        # The cmdlets need -ErrorAction Stop to throw; Install-OZOLabGalleryScript and Register-OZOLabFinalRestart are simple functions that throw on every failure, and have no -ErrorAction
        If (@("Install-OZOLabGalleryScript", "Register-OZOLabFinalRestart") -notcontains $CommandName) { (Get-TestParameterValue -Command $Call -Name "ErrorAction").Extent.Text | Should -Be "Stop" }
        $Node = $Call
        While ($null -ne $Node -and $Node -isnot [System.Management.Automation.Language.TryStatementAst]) { $Node = $Node.Parent }
        $Node.CatchClauses[0].Body.Extent.Text | Should -Match '\$HadErrors = \$true'
    }
    It "records a refused or failed event log provider setup, and modules outside the pin table, for the restart message" {
        $Oobe | Should -Match '(?s)Refusing to run.*?\$HadErrors = \$true'
        $Oobe | Should -Match '(?s)The event log provider setup script exited with.*?\$HadErrors = \$true'
        $Oobe | Should -Match '(?s)\$Unpinned = @\(Remove-OZOLabUnpinnedModule\).*?Write-Error -Message \("Modules that aren''t pinned were installed: ".*?\$HadErrors = \$true'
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
        # The join must sit in the Else branch of the check whether the unattended join already worked
        $Guard = $OobeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.IfStatementAst] -and $Node.Clauses[0].Item1.Extent.Text -eq '$Joined -eq $true' -and $null -ne $Node.ElseClause }, $true)
        $Guard | Should -Not -BeNullOrEmpty
        $Calls[0].Extent.StartOffset | Should -BeGreaterThan $Guard.ElseClause.Extent.StartOffset
        $Calls[0].Extent.EndOffset | Should -BeLessThan $Guard.ElseClause.Extent.EndOffset
    }
    It "counts the client as joined only after Add-Computer succeeds, never in a Catch (D15: a failed join gets no extra restart)" {
        $AddComputer = @(Get-TestCommand -Ast $OobeAst -Name "Add-Computer")
        $AddComputer.Count | Should -Be 1
        $Sets = @($OobeAst.FindAll({ Param($Node) $Node -is [System.Management.Automation.Language.AssignmentStatementAst] -and $Node.Left.Extent.Text -eq '$Joined' -and $Node.Right.Extent.Text -eq '$true' }, $true))
        $Sets.Count | Should -Be 1
        # Find the Try statement that holds the assignment; it must sit in its body, after Add-Computer, and the Try must be the one around Add-Computer
        $Try = $Sets[0]
        While ($null -ne $Try -and $Try -isnot [System.Management.Automation.Language.TryStatementAst]) { $Try = $Try.Parent }
        $Try | Should -Not -BeNullOrEmpty
        $Sets[0].Extent.StartOffset | Should -BeGreaterThan $Try.Body.Extent.StartOffset
        $Sets[0].Extent.EndOffset | Should -BeLessThan $Try.Body.Extent.EndOffset
        $Sets[0].Extent.StartOffset | Should -BeGreaterThan $AddComputer[0].Extent.EndOffset
        $AddComputer[0].Extent.StartOffset | Should -BeGreaterThan $Try.Body.Extent.StartOffset
        # No Catch anywhere in the script may assign $Joined at all
        $CatchSets = @($OobeAst.FindAll({ Param($Node) $Node -is [System.Management.Automation.Language.CatchClauseAst] }, $true) | ForEach-Object { $_.Body.FindAll({ Param($Node) $Node -is [System.Management.Automation.Language.AssignmentStatementAst] -and $Node.Left.Extent.Text -eq '$Joined' }, $true) })
        $CatchSets.Count | Should -Be 0
    }
    It "fails loudly, with the manual join command, when no domain controller answers" {
        $Oobe | Should -Match 'Write-Error -Message \("No domain controller for '
        $Oobe | Should -Match 'Add-Computer -DomainName " \+ \$DomainName \+ " -Credential CONTOSO\\Administrator -Restart'
    }
    It "registers the one-shot final restart only when the client joined, before the restart plan (D15)" {
        $Calls = @(Get-TestCommand -Ast $OobeAst -Name "Register-OZOLabFinalRestart")
        $Calls.Count | Should -Be 1
        $Node = $Calls[0]
        While ($null -ne $Node -and $Node -isnot [System.Management.Automation.Language.IfStatementAst]) { $Node = $Node.Parent }
        $Node.Clauses[0].Item1.Extent.Text | Should -Be '$Joined -eq $true'
        $Calls[0].Extent.StartOffset | Should -BeLessThan $Oobe.IndexOf('$RestartPlan = Get-OZOLabRestartPlan')
    }
    It "regression: the final restart task runs at startup as SYSTEM, removes itself before restarting, and is registered once (D15)" {
        # Load the function from the client script; stub the scheduled task cmdlets where the module is missing, so they can be mocked
        $Function = $OobeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Register-OZOLabFinalRestart" }, $true)
        $Function | Should -Not -BeNullOrEmpty
        $null = New-Item -Path "Function:\script:Register-OZOLabFinalRestart" -Value $Function.Body.GetScriptBlock() -Force
        ForEach ($Stub in @("New-ScheduledTaskAction", "New-ScheduledTaskTrigger", "Register-ScheduledTask", "Get-ScheduledTask")) { If ($null -eq (Get-Command -Name $Stub -ErrorAction SilentlyContinue)) { $null = New-Item -Path ("Function:\script:" + $Stub) -Value { Param () } -Force } }
        $script:FinalRestartTaskName = "OZO AD Lab Final Restart"
        $script:FinalRestartMarker = Join-Path -Path $TestDrive -ChildPath "final.done"
        $script:Action = $null
        # The real New-ScheduledTaskAction and New-ScheduledTaskTrigger only build objects; Register-ScheduledTask is mocked and captures them
        Mock -CommandName Register-ScheduledTask -MockWith { $script:Action = $Action[0].Arguments; $script:Trigger = $Trigger[0] }
        Mock -CommandName Get-ScheduledTask -MockWith { $null }
        Mock -CommandName Write-Host -MockWith { }
        Register-OZOLabFinalRestart | Should -BeTrue
        $script:Trigger.CimClass.CimClassName | Should -Be "MSFT_TaskBootTrigger"
        $script:Trigger.Delay | Should -Be "PT2M"
        Should -Invoke -CommandName Register-ScheduledTask -Times 1 -Exactly -ParameterFilter { $User -eq "SYSTEM" -and $TaskName -eq "OZO AD Lab Final Restart" -and $PesterBoundParameters.RunLevel -eq "Highest" }
        $Command = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String(($script:Action -split ' ')[-1]))
        $Command.IndexOf("Unregister-ScheduledTask -TaskName 'OZO AD Lab Final Restart'") | Should -BeGreaterThan -1
        $Command.IndexOf("Unregister-ScheduledTask") | Should -BeLessThan $Command.IndexOf("shutdown.exe /r")
        # A rerun finds the marker and registers nothing; the task has already run and removed itself, so it reports $false
        Register-OZOLabFinalRestart | Should -BeFalse
        Should -Invoke -CommandName Register-ScheduledTask -Times 1 -Exactly
    }
    It "regression: throws, and writes no marker, when the final restart task can't be registered, so a rerun tries again (D15)" {
        # Load the function from the client script; stub the scheduled task cmdlets where the module is missing, so they can be mocked
        $Function = $OobeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Register-OZOLabFinalRestart" }, $true)
        $Function | Should -Not -BeNullOrEmpty
        $null = New-Item -Path "Function:\script:Register-OZOLabFinalRestart" -Value $Function.Body.GetScriptBlock() -Force
        ForEach ($Stub in @("New-ScheduledTaskAction", "New-ScheduledTaskTrigger", "Register-ScheduledTask", "Get-ScheduledTask")) { If ($null -eq (Get-Command -Name $Stub -ErrorAction SilentlyContinue)) { $null = New-Item -Path ("Function:\script:" + $Stub) -Value { Param () } -Force } }
        $script:FinalRestartTaskName = "OZO AD Lab Final Restart"
        $script:FinalRestartMarker = Join-Path -Path $TestDrive -ChildPath "final-failed.done"
        # Registration fails; the function must throw and leave no marker
        Mock -CommandName Register-ScheduledTask -MockWith { throw "Access is denied." }
        Mock -CommandName Get-ScheduledTask -MockWith { $null }
        Mock -CommandName Write-Host -MockWith { }
        { Register-OZOLabFinalRestart } | Should -Throw "*Access is denied*"
        Should -Invoke -CommandName Register-ScheduledTask -Times 1 -Exactly
        Test-Path -LiteralPath $script:FinalRestartMarker | Should -BeFalse
    }
    It "restarts with the planned delay and message, and falls back to Restart-Computer only if that fails" {
        $Oobe | Should -Match '\$RestartPlan = Get-OZOLabRestartPlan -Joined \$Joined -HadErrors \$HadErrors -FinalRestart \$FinalRestart'
        $Shutdown = @(Get-TestCommand -Ast $OobeAst -Name "shutdown.exe")
        $Shutdown.Count | Should -Be 1
        $Shutdown[0].Extent.Text | Should -Be '& shutdown.exe /r /t $RestartPlan.Seconds /c $RestartPlan.Message'
        $Restarts = @(Get-TestCommand -Ast $OobeAst -Name "Restart-Computer")
        # An empty match would leave the fallback unchecked
        $Restarts.Count | Should -BeGreaterThan 0
        ForEach ($Call in $Restarts) {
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

Describe "Client restart message" {
    BeforeAll {
        $OobeAst = Get-TestAst -Path (Join-Path -Path $RepoRoot -ChildPath "Builds\Windows Client\OZO AD Lab\oobesystem-synchronous.ps1")
        $Function = $OobeAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Get-OZOLabRestartPlan" }, $true)
        If ($null -eq $Function) { Throw "The client script has no Get-OZOLabRestartPlan function." }
        . ([ScriptBlock]::Create($Function.Extent.Text))
        $DomainName = "contoso.com"
    }
    It "joined=<Joined>, errors=<HadErrors>, final restart=<FinalRestart>: waits <Seconds> seconds and says so" -ForEach @(
        @{ Joined = $true; HadErrors = $false; FinalRestart = $false; Seconds = 60; Message = "OZO AD Lab client setup is finished, and this computer joined contoso.com. Restarting in 60 seconds." }
        @{ Joined = $true; HadErrors = $true; FinalRestart = $false; Seconds = 60; Message = "OZO AD Lab client setup is finished with errors, and this computer joined contoso.com. Restarting in 60 seconds." }
        @{ Joined = $true; HadErrors = $false; FinalRestart = $true; Seconds = 60; Message = "OZO AD Lab client setup is finished, and this computer joined contoso.com. Restarting in 60 seconds, and once more about three minutes after that startup, so the domain join and Group Policy settle." }
        @{ Joined = $false; HadErrors = $false; FinalRestart = $false; Seconds = 600; Message = "OZO AD Lab client setup is finished, but this computer did NOT join contoso.com. The log and the command to fix it are in C:\ProgramData\OZO AD Lab\oobesystem-synchronous.log. To stop the restart, run: shutdown /a" }
        @{ Joined = $false; HadErrors = $true; FinalRestart = $false; Seconds = 600; Message = "OZO AD Lab client setup is finished with errors, but this computer did NOT join contoso.com. The log and the command to fix it are in C:\ProgramData\OZO AD Lab\oobesystem-synchronous.log. To stop the restart, run: shutdown /a" }
    ) {
        $Plan = Get-OZOLabRestartPlan -Joined $Joined -HadErrors $HadErrors -FinalRestart $FinalRestart
        $Plan.Seconds | Should -Be $Seconds
        $Plan.Message | Should -BeExactly $Message
        $Plan.Message.Length | Should -BeLessThan 512 -Because "shutdown.exe /c accepts at most 512 characters"
    }
}

Describe "Both builds" {
    BeforeAll {
        $ServerAst = Get-TestAst -Path (Join-Path -Path $RepoRoot -ChildPath "Builds\Windows Server\OZO AD Lab\oobesystem-synchronous.ps1")
        $ClientAst = Get-TestAst -Path (Join-Path -Path $RepoRoot -ChildPath "Builds\Windows Client\OZO AD Lab\oobesystem-synchronous.ps1")
        Function Get-TestFunctionText {
            Param ($Ast, [String]$Name)
            $Function = $Ast.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq $Name }, $true)
            If ($null -eq $Function) { Return $null }
            Return ($Function.Extent.Text -replace '\r\n', "`n")
        }
    }
    It "keep identical copies of <_> (M2 item 6: each ISO carries its own copy)" -ForEach @("Test-OZOLabSignature", "Remove-OZOLabUnpinnedModule", "Install-OZOLabGalleryScript", "Get-OZOLabMachinePath", "Set-OZOLabMachinePath") {
        $Server = Get-TestFunctionText -Ast $ServerAst -Name $_
        $Server | Should -Not -BeNullOrEmpty
        $Server | Should -BeExactly (Get-TestFunctionText -Ast $ClientAst -Name $_)
    }
    It "keep identical signer allowlists" {
        $Server = $ServerAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.AssignmentStatementAst] -and $Node.Left.Extent.Text -eq '$AllowedSigners' }, $true).Extent.Text -replace '\r\n', "`n"
        $Client = $ClientAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.AssignmentStatementAst] -and $Node.Left.Extent.Text -eq '$AllowedSigners' }, $true).Extent.Text -replace '\r\n', "`n"
        $Server | Should -BeExactly $Client
    }
    It "pin every module and script that both builds install to the same version" {
        ForEach ($TableName in "GalleryModules", "GalleryScripts") {
            $ServerTable = Get-TestPinTable -Ast $ServerAst -VariableName $TableName
            $ClientTable = Get-TestPinTable -Ast $ClientAst -VariableName $TableName
            $ServerTable | Should -Not -BeNullOrEmpty
            $ClientTable | Should -Not -BeNullOrEmpty
            # Compare every item both builds install
            ForEach ($Key in @($ClientTable.Keys | Where-Object { $ServerTable.Contains($_) })) {
                $ClientTable[$Key] | Should -Be $ServerTable[$Key] -Because ($TableName + " " + $Key + " must match on the server and the client")
            }
        }
        # The items both builds install today; an empty intersection would compare nothing
        ForEach ($Shared in @(@("GalleryModules", "OZO"), @("GalleryModules", "OZOLogger"), @("GalleryScripts", "ozo-windows-event-log-provider-setup"))) {
            (Get-TestPinTable -Ast $ServerAst -VariableName $Shared[0]).Keys | Should -Contain $Shared[1]
            (Get-TestPinTable -Ast $ClientAst -VariableName $Shared[0]).Keys | Should -Contain $Shared[1]
        }
    }
    It "match README's pinned software table: the same items, versions and builds" {
        # README's rows as "item|version|installed on", from the "### Pinned software" heading to the next heading; -Encoding UTF8 because 5.1 reads a file without a BOM as ANSI
        $Readme = @(Get-Content -LiteralPath (Join-Path -Path $RepoRoot -ChildPath "README.md") -Encoding UTF8)
        $Start = [Array]::IndexOf($Readme, "### Pinned software")
        $Start | Should -BeGreaterThan -1
        $Rows = [System.Collections.Generic.List[String]]::new()
        ForEach ($Line in $Readme[($Start + 1)..($Readme.Count - 1)]) {
            If ($Line -match '^#') { Break }
            If ($Line -match '^\|([^|]+)\|([^|]+)\|([^|]+)\|$' -and $Matches[1].Trim() -ne "Item" -and $Matches[1] -notmatch '^-+$') { $Rows.Add($Matches[1].Trim() + "|" + $Matches[2].Trim() + "|" + $Matches[3].Trim()) }
        }
        # The rows the scripts call for: every pinned module and script, "Both" if both builds pin it, "Domain controller" if only the server does
        $Expected = [System.Collections.Generic.List[String]]::new()
        ForEach ($TableName in "GalleryModules", "GalleryScripts") {
            $ServerTable = Get-TestPinTable -Ast $ServerAst -VariableName $TableName
            $ClientTable = Get-TestPinTable -Ast $ClientAst -VariableName $TableName
            ForEach ($Name in $ServerTable.Keys) { $Expected.Add($Name + "|" + $ServerTable[$Name] + "|" + $(If ($ClientTable.ContainsKey($Name)) { "Both" } Else { "Domain controller" })) }
            ForEach ($Name in @($ClientTable.Keys | Where-Object { $ServerTable.ContainsKey($_) -eq $false })) { $Expected.Add($Name + "|" + $ClientTable[$Name] + "|Client") }
        }
        # The NuGet provider isn't a Gallery item; both builds pin it in $NuGetProviderVersion
        $NuGetVersions = @(
            (Get-TestAst -Path (Join-Path -Path $RepoRoot -ChildPath "Builds\Windows Server\OZO AD Lab\specialize-synchronous.ps1")),
            $ClientAst
        ) | ForEach-Object { $_.Find({ Param($Node) $Node -is [System.Management.Automation.Language.AssignmentStatementAst] -and $Node.Left.Extent.Text -eq '$NuGetProviderVersion' }, $true).Right.Extent.Text.Trim('"') }
        $NuGetVersions[1] | Should -Be $NuGetVersions[0]
        $Expected.Add("NuGet package provider|" + $NuGetVersions[0] + "|Both")
        $Rows.Count | Should -BeGreaterThan 0
        (@($Rows | Sort-Object) -join "`n") | Should -BeExactly (@($Expected | Sort-Object) -join "`n")
    }
    It "pin every Gallery module that the pinned scripts require, at that version or later, in the <_> build" -ForEach @("Server", "Client") {
        $Ast = If ($_ -eq "Server") { $ServerAst } Else { $ClientAst }
        $Modules = Get-TestPinTable -Ast $Ast -VariableName "GalleryModules"
        $Scripts = Get-TestPinTable -Ast $Ast -VariableName "GalleryScripts"
        # Each pinned script's Gallery modules and minimum versions, copied from the #Requires lines of that exact release; the build installs no dependencies, so a missing or older module breaks the script
        # The modules that come with Windows (ActiveDirectory, DFSN, DFSR, GroupPolicy) aren't listed. When raising a script's pin, read the new release's #Requires lines and replace its entry here
        $Requirements = @{
            "ozo-ad-manage-delegations 1.0.1"            = @{ "DSACL" = "1.0.0"; "ImportExcel" = "7.8.10"; "OZO" = "1.10.0"; "OZOAD" = "1.1.1"; "OZOFiles" = "1.2.0"; "OZOLogger" = "1.2.1"; "OZOStrings" = "1.5.0" }
            "ozo-ad-manage-directory-objects 1.0.1"      = @{ "ImportExcel" = "7.8.10"; "OZO" = "1.10.0"; "OZOLogger" = "1.2.1"; "OZOStrings" = "1.5.0" }
            "ozo-windows-event-log-provider-setup 1.1.0" = @{}
            # runtime: a module the release installs itself when it runs, at that exact version; event-log setup 1.1.0 installs OZOLogger 1.2.1 and checks its hashes, so a different pin
            # would leave both versions installed after Remove-OZOLabUnpinnedModule has run. The pin must be equal. When raising the setup script's pin, read the new release and replace this entry
            "ozo-windows-event-log-provider-setup 1.1.0 runtime" = @{ "OZOLogger" = "1.2.1" }
        }
        $Scripts | Should -Not -BeNullOrEmpty
        $Modules | Should -Not -BeNullOrEmpty
        ForEach ($Name in $Scripts.Keys) {
            $Release = $Name + " " + $Scripts[$Name]
            # A script pin raised without updating the table fails here
            $Requirements.Keys | Should -Contain $Release -Because "this test must list the modules that each pinned release requires"
            ForEach ($Module in $Requirements[$Release].Keys) {
                $Modules.Keys | Should -Contain $Module -Because ($Release + " requires it")
                [Version]$Modules[$Module] | Should -BeGreaterOrEqual ([Version]$Requirements[$Release][$Module]) -Because ($Release + " requires at least that version of " + $Module)
            }
        }
        # The event log provider setup script installs OZOLogger itself; a raised setup pin without a runtime entry fails here
        $Runtime = "ozo-windows-event-log-provider-setup " + $Scripts["ozo-windows-event-log-provider-setup"] + " runtime"
        $Requirements.Keys | Should -Contain $Runtime -Because "this test must list the modules that the pinned setup script installs when it runs"
        ForEach ($Module in $Requirements[$Runtime].Keys) {
            $Modules[$Module] | Should -Be $Requirements[$Runtime][$Module] -Because ($Runtime + " installs exactly that version of " + $Module)
        }
    }
    It "remove unpinned versions of the pinned modules with Uninstall-Module, after installing the pinned scripts (M2 item 2), in the <_> build" -ForEach @("Server", "Client") {
        $Ast = If ($_ -eq "Server") { $ServerAst } Else { $ClientAst }
        $Function = $Ast.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Remove-OZOLabUnpinnedModule" }, $true)
        $Uninstall = @(Get-TestCommand -Ast $Function -Name "Uninstall-Module")
        $Uninstall.Count | Should -Be 1
        Get-TestParameterValue -Command $Uninstall[0] -Name "RequiredVersion" | Should -Not -BeNullOrEmpty
        $LastScriptInstall = (Get-TestCommand -Ast $Ast -Name "Install-OZOLabGalleryScript" | Where-Object { $_.Extent.StartOffset -gt $Function.Extent.EndOffset -or $_.Extent.EndOffset -lt $Function.Extent.StartOffset } | ForEach-Object { $_.Extent.StartOffset } | Measure-Object -Maximum).Maximum
        # With no Install-OZOLabGalleryScript call the maximum is $null, and any offset is greater than $null
        $LastScriptInstall | Should -Not -BeNullOrEmpty
        $Calls = @(Get-TestCommand -Ast $Ast -Name "Remove-OZOLabUnpinnedModule")
        $Calls.Count | Should -Be 1
        $Calls[0].Extent.StartOffset | Should -BeGreaterThan $LastScriptInstall
    }
    It "return the installed modules outside the pin table from Remove-OZOLabUnpinnedModule (PaulBlart M2 remainder)" {
        $Function = $ServerAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Remove-OZOLabUnpinnedModule" }, $true)
        . ([ScriptBlock]::Create($Function.Extent.Text))
        $GalleryModules = [Ordered]@{ "OZO" = "1.8.0"; "OZOLogger" = "1.1.0" }
        Mock -CommandName Get-InstalledModule -MockWith { [PSCustomObject]@{ Name = "OZO"; Version = "1.8.0" }; [PSCustomObject]@{ Name = "OZOLogger"; Version = "1.1.0" }; [PSCustomObject]@{ Name = "Transitive"; Version = "9.9.9" }; [PSCustomObject]@{ Name = "Another"; Version = "1.0" } } -ParameterFilter { $null -eq $Name }
        Mock -CommandName Get-InstalledModule -MockWith { [PSCustomObject]@{ Name = $Name; Version = $GalleryModules[$Name] } } -ParameterFilter { $null -ne $Name }
        Mock -CommandName Get-Module -MockWith { }
        Mock -CommandName Uninstall-Module -MockWith { }
        @(Remove-OZOLabUnpinnedModule) | Should -Be @("Another", "Transitive")
        Should -Invoke -CommandName Uninstall-Module -Times 0 -Exactly
    }
    Context "Install-OZOLabGalleryScript" {
        BeforeAll {
            ForEach ($FunctionName in "Test-OZOLabSignature", "Install-OZOLabGalleryScript") {
                $Function = $ServerAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq $FunctionName }, $true)
                . ([ScriptBlock]::Create($Function.Extent.Text))
            }
            # The machine Path functions are never loaded from the scripts; these stubs fail closed, so a test without a mock can't write the real machine Path
            Function Get-OZOLabMachinePath { Throw "Stub; every test mocks Get-OZOLabMachinePath." }
            Function Set-OZOLabMachinePath { [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'A fail-closed test stub that changes nothing; it only throws.')] Param ([String]$Value) Throw ("Stub; every test mocks Set-OZOLabMachinePath. Refused to set: " + $Value) }
            $ScriptsDir = Join-Path -Path $Env:ProgramFiles -ChildPath "WindowsPowerShell\Scripts"
            $InstalledPath = Join-Path -Path $ScriptsDir -ChildPath "ozo-test.ps1"
        }
        BeforeEach {
            $Script:NuspecId = "ozo-test"
            $Script:NuspecVersion = "0.0.1"
            $Script:Order = New-Object -TypeName System.Collections.Generic.List[String]
            Mock -CommandName Test-Path -MockWith { $false }
            Mock -CommandName New-Item -MockWith { }
            Mock -CommandName Remove-Item -MockWith { }
            Mock -CommandName Invoke-WebRequest -MockWith { }
            Mock -CommandName Expand-Archive -MockWith { }
            Mock -CommandName Get-Content -MockWith { '<?xml version="1.0"?><package><metadata><id>' + $Script:NuspecId + '</id><version>' + $Script:NuspecVersion + '</version></metadata></package>' }
            Mock -CommandName Test-OZOLabSignature -MockWith { $Script:Order.Add("signature " + $PesterBoundParameters.Path); $true }
            Mock -CommandName Copy-Item -MockWith { $Script:Order.Add("copy") }
            Mock -CommandName Get-OZOLabMachinePath -MockWith { "C:\Windows;C:\Windows\System32;" }
            Mock -CommandName Set-OZOLabMachinePath -MockWith { }
            Mock -CommandName Write-Host -MockWith { }
        }
        It "downloads exactly the pinned package version, without dependency resolution, and checks the script's signature before the copy" {
            # Stop at the copy
            Mock -CommandName Copy-Item -MockWith { $Script:Order.Add("copy"); Throw "stop here" }
            { Install-OZOLabGalleryScript -Name "ozo-test" -Version "0.0.1" } | Should -Throw "stop here"
            Should -Invoke -CommandName Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -eq "https://www.powershellgallery.com/api/v2/package/ozo-test/0.0.1" }
            Should -Invoke -CommandName Test-OZOLabSignature -Times 1 -Exactly -ParameterFilter { $PesterBoundParameters.Path -like '*\content\ozo-test.ps1' }
            $Script:Order.Count | Should -Be 2
            $Script:Order[0] | Should -BeLike '*\content\ozo-test.ps1'
            $Script:Order[1] | Should -Be "copy"
        }
        It "throws, and copies nothing, when the package version isn't the pinned one" {
            $Script:NuspecVersion = "0.0.2"
            { Install-OZOLabGalleryScript -Name "ozo-test" -Version "0.0.1" } | Should -Throw "*is ozo-test 0.0.2*"
            Should -Invoke -CommandName Copy-Item -Times 0 -Exactly
        }
        It "throws, and copies nothing, when the package id isn't the pinned script" {
            $Script:NuspecId = "other"
            { Install-OZOLabGalleryScript -Name "ozo-test" -Version "0.0.1" } | Should -Throw "*is other 0.0.1*"
            Should -Invoke -CommandName Copy-Item -Times 0 -Exactly
        }
        It "throws, and copies nothing, when the downloaded script's signature doesn't check out" {
            Mock -CommandName Test-OZOLabSignature -MockWith { $false } -ParameterFilter { $PesterBoundParameters.Path -like '*\content\ozo-test.ps1' }
            { Install-OZOLabGalleryScript -Name "ozo-test" -Version "0.0.1" } | Should -Throw "Refusing to install ozo-test 0.0.1*"
            Should -Invoke -CommandName Test-OZOLabSignature -Times 1 -Exactly -ParameterFilter { $PesterBoundParameters.Path -like '*\content\ozo-test.ps1' }
            Should -Invoke -CommandName Copy-Item -Times 0 -Exactly
            Should -Invoke -CommandName Set-OZOLabMachinePath -Times 0 -Exactly
        }
        It "downloads nothing when the pinned version is already installed with a good signature" {
            Mock -CommandName Test-Path -MockWith { $true }
            Mock -CommandName Test-ScriptFileInfo -MockWith { [PSCustomObject]@{ Version = [Version]"0.0.1" } }
            Install-OZOLabGalleryScript -Name "ozo-test" -Version "0.0.1"
            Should -Invoke -CommandName Invoke-WebRequest -Times 0 -Exactly
            Should -Invoke -CommandName Copy-Item -Times 0 -Exactly
            Should -Invoke -CommandName Test-OZOLabSignature -Times 1 -Exactly -ParameterFilter { $PesterBoundParameters.Path -eq $InstalledPath }
        }
        It "reinstalls when the installed script is <Case>" -ForEach @(
            @{ Case = "the pinned version with a bad signature"; InstalledVersion = "0.0.1"; InstalledSigned = $false }
            @{ Case = "another version"; InstalledVersion = "0.0.0"; InstalledSigned = $true }
        ) {
            Mock -CommandName Test-Path -MockWith { $true }
            $script:InstalledVersion = $InstalledVersion
            Mock -CommandName Test-ScriptFileInfo -MockWith { [PSCustomObject]@{ Version = [Version]$script:InstalledVersion } }
            $script:InstalledSigned = $InstalledSigned
            Mock -CommandName Test-OZOLabSignature -MockWith { $Script:Order.Add("signature " + $PesterBoundParameters.Path); $script:InstalledSigned } -ParameterFilter { $PesterBoundParameters.Path -eq $InstalledPath }
            # Stop at the copy
            Mock -CommandName Copy-Item -MockWith { Throw "stop here" }
            { Install-OZOLabGalleryScript -Name "ozo-test" -Version "0.0.1" } | Should -Throw "stop here"
            Should -Invoke -CommandName Invoke-WebRequest -Times 1 -Exactly
        }
        It "copies the downloaded script to the AllUsers scripts folder and adds that folder to the machine Path once" {
            Install-OZOLabGalleryScript -Name "ozo-test" -Version "0.0.1"
            Should -Invoke -CommandName Copy-Item -Times 1 -Exactly -ParameterFilter { @($PesterBoundParameters.LiteralPath)[0] -like '*\content\ozo-test.ps1' -and $PesterBoundParameters.Destination -eq $InstalledPath }
            Should -Invoke -CommandName Set-OZOLabMachinePath -Times 1 -Exactly
            Should -Invoke -CommandName Set-OZOLabMachinePath -Times 1 -Exactly -ParameterFilter { $PesterBoundParameters.Value -eq ("C:\Windows;C:\Windows\System32;" + $ScriptsDir) }
        }
        It "leaves the machine Path alone when it already has the AllUsers scripts folder" {
            $script:PathWithScripts = "C:\Windows;" + $ScriptsDir + ";C:\Windows\System32"
            Mock -CommandName Get-OZOLabMachinePath -MockWith { $script:PathWithScripts }
            Install-OZOLabGalleryScript -Name "ozo-test" -Version "0.0.1"
            Should -Invoke -CommandName Copy-Item -Times 1 -Exactly
            Should -Invoke -CommandName Set-OZOLabMachinePath -Times 0 -Exactly
        }
    }
    It "stop the server stage when a module outside the pin table was installed" {
        ($ServerAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Invoke-OZOLabFirstBoot" }, $true)).Body.Extent.Text | Should -Match '(?s)\$Unpinned = @\(Remove-OZOLabUnpinnedModule\)\s*\n\s*If \(\$Unpinned\.Count -gt 0\) \{ Throw'
    }
    It "have no PSScriptAnalyzer warnings in Builds, except the accepted public lab password and the lab's fixed DC name" {
        $Findings = @(Invoke-ScriptAnalyzer -Path (Join-Path -Path $RepoRoot -ChildPath "Builds") -Recurse -Severity Warning, Error -ExcludeRule "PSAvoidUsingConvertToSecureStringWithPlainText", "PSAvoidUsingComputerNameHardcoded")
        ($Findings | ForEach-Object { $_.ScriptName + " " + $_.RuleName + " line " + $_.Line }) -join "; " | Should -BeNullOrEmpty
    }
}

Describe "Server attempt counter" {
    BeforeAll {
        $ServerAst = Get-TestAst -Path (Join-Path -Path $RepoRoot -ChildPath "Builds\Windows Server\OZO AD Lab\oobesystem-synchronous.ps1")
        # Load the counter function from the server script, so its logic can run here with the task removal mocked
        $Function = $ServerAst.Find({ Param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "Step-OZOLabAttempt" }, $true)
        If ($null -eq $Function) { Throw "The server script has no Step-OZOLabAttempt function." }
        . ([ScriptBlock]::Create($Function.Extent.Text))
        # Define the task removal as a stub, so it can be mocked; the real one would remove a scheduled task
        Function Unregister-OZOLabTask { Throw "Stub; every test mocks this command." }
    }
    BeforeEach {
        # The fake lab folder and limit that the function reads from the script's scope
        $LabDir = Join-Path -Path $TestDrive -ChildPath ([Guid]::NewGuid().Guid)
        $null = New-Item -ItemType Directory -Path $LabDir
        $MaxAttempts = 3
        $script:CounterPath = Join-Path -Path $LabDir -ChildPath "stage-2-attempts.txt"
        Mock -CommandName Unregister-OZOLabTask -MockWith { }
        Mock -CommandName Write-Host -MockWith { }
    }
    It "counts attempt <Expected> when the counter <Case>, without removing the task" -ForEach @(
        @{ Case = "is missing"; Content = $null; Expected = 1 }
        @{ Case = "is empty"; Content = ""; Expected = 1 }
        @{ Case = "holds 2"; Content = "2"; Expected = 3 }
    ) {
        If ($null -ne $Content) { Set-Content -LiteralPath $script:CounterPath -Value $Content -NoNewline }
        { Step-OZOLabAttempt -Stage "2" } | Should -Not -Throw
        (Get-Content -LiteralPath $script:CounterPath -TotalCount 1) | Should -Be ([String]$Expected)
        Should -Invoke -CommandName Unregister-OZOLabTask -Times 0 -Exactly
    }
    It "removes the task and throws once the limit is passed" {
        Set-Content -LiteralPath $script:CounterPath -Value "3"
        { Step-OZOLabAttempt -Stage "2" } | Should -Throw "Stage 2 has failed 3 times; stopped retrying.*"
        Should -Invoke -CommandName Unregister-OZOLabTask -Times 1 -Exactly
    }
    It "regression: removes the task and throws the same message when the counter isn't a number, instead of failing at every logon (PaulBlart Low)" {
        Set-Content -LiteralPath $script:CounterPath -Value "abc"
        { Step-OZOLabAttempt -Stage "2" } | Should -Throw "Stage 2 has failed 3 times; stopped retrying.*"
        Should -Invoke -CommandName Unregister-OZOLabTask -Times 1 -Exactly
    }
}

Describe "Server time source" {
    BeforeAll {
        $ServerAst = Get-TestAst -Path (Join-Path -Path $RepoRoot -ChildPath "Builds\Windows Server\OZO AD Lab\oobesystem-synchronous.ps1")
        $ServerText = Get-Content -LiteralPath (Join-Path -Path $RepoRoot -ChildPath "Builds\Windows Server\OZO AD Lab\oobesystem-synchronous.ps1") -Raw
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
        # Keep the function's progress messages ("The DC now takes its time from ...") out of the test run's output
        Mock -CommandName Write-Host -MockWith { }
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
    It "only warns, and never fails the stage, when NTP doesn't get out and turning the Hyper-V provider on fails" {
        $script:Fake.StripExit = 1
        $script:Fake.StripOutput = @("The following error occurred: No such host is known. (0x80072AF9)")
        Mock -CommandName Set-ItemProperty -MockWith { Throw "Injected registry failure" }
        $ErrorActionPreference = "Stop"
        { $null = Set-OZOLabTimeSource 3>&1 } | Should -Not -Throw
        $Warnings = @(Set-OZOLabTimeSource 3>&1 | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
        ($Warnings -join " ") | Should -Match "keeps the Hyper-V host as its time source"
        ($Warnings -join " ") | Should -Match "Injected registry failure"
        Should -Invoke -CommandName Invoke-OZOLabW32tm -Times 0 -Exactly -ParameterFilter { $Arguments[0] -eq "/config" }
    }
    It "turns the Hyper-V provider back on and warns when w32tm /config fails" {
        $script:Fake.ConfigExit = 5
        $Warnings = @(Set-OZOLabTimeSource 3>&1 | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
        ($Warnings -join " ") | Should -Match ([Regex]::Escape("w32tm /config failed with 5"))
        Should -Invoke -CommandName Set-ItemProperty -Times 1 -Exactly -ParameterFilter { $Path -eq $script:ProviderKey -and $Value -eq 1 }
        Should -Invoke -CommandName Restart-Service -Times 1 -Exactly -ParameterFilter { $Name -eq "w32time" }
        Should -Invoke -CommandName Invoke-OZOLabW32tm -Times 0 -Exactly -ParameterFilter { $Arguments[0] -eq "/resync" }
    }
    It "keeps the new configuration and only warns when w32tm /resync fails right after the restart" {
        $script:Fake.ResyncExit = 5
        $Warnings = @(Set-OZOLabTimeSource 3>&1 | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
        ($Warnings -join " ") | Should -Match ([Regex]::Escape("w32tm /resync failed with 5"))
        Should -Invoke -CommandName Set-ItemProperty -Times 0 -Exactly -ParameterFilter { $Value -eq 1 }
        Should -Invoke -CommandName Restart-Service -Times 1 -Exactly -ParameterFilter { $Name -eq "w32time" }
    }
    It "only warns, and never fails the stage, when restarting the time service fails <When>" -ForEach @(@{ When = "during the revert"; Key = "ConfigExit" }, @{ When = "after /config"; Key = $null }) {
        # Determine if /config should fail, so the revert runs
        If ($null -ne $Key) { $script:Fake[$Key] = 5 }
        Mock -CommandName Restart-Service -MockWith { Throw "Injected restart failure" }
        $ErrorActionPreference = "Stop"
        { $null = Set-OZOLabTimeSource 3>&1 } | Should -Not -Throw
        $Warnings = @(Set-OZOLabTimeSource 3>&1 | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
        ($Warnings -join " ") | Should -Match "Injected restart failure"
    }
    It "keeps the Hyper-V provider on and warns when w32tm prints its offsets with a comma decimal separator (another locale)" {
        # The NTP check expects "." in the offsets; under a locale that prints "," it must fall back safely rather than switch
        $script:Fake.StripOutput = @("Tracking time.windows.com [20.101.57.9:123].", "12:00:00, +00,0012345s", "12:00:02, -00,0004321s")
        $Warnings = @(Set-OZOLabTimeSource 3>&1 | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
        ($Warnings -join " ") | Should -Match "keeps the Hyper-V host as its time source"
        Should -Invoke -CommandName Invoke-OZOLabW32tm -Times 0 -Exactly -ParameterFilter { $Arguments[0] -eq "/config" }
        Should -Invoke -CommandName Set-ItemProperty -Times 0 -Exactly -ParameterFilter { $Value -eq 0 }
        Should -Invoke -CommandName Set-ItemProperty -Times 1 -Exactly -ParameterFilter { $Path -eq $script:ProviderKey -and $Value -eq 1 }
        Should -Invoke -CommandName Restart-Service -Times 0 -Exactly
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
        $Json = Get-Content -LiteralPath (Join-Path -Path $RepoRoot -ChildPath "Builds\Windows Server\OZO AD Lab\ozo-ad-lab-configuration.json") -Raw | ConvertFrom-Json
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
    It "gives the permissions in <_> only to groups it defines" -ForEach @("ADOUDelegations", "ADGPOPermissions", "ADDFSNRootPermissions", "ADDFSNFolderPermissions", "ADDFSRPermissions") {
        $Section = $_
        # ADDFSNFolderPermissions and ADDFSRPermissions are empty today, so for them this proves only that the section exists
        # Built-in and well-known groups, which the configuration needn't define; the lab uses none, so add one here only on purpose
        $BuiltIn = @()
        $Names = @($Json.ADGroups | ForEach-Object { $_.Name }) + $BuiltIn
        $Json.PSObject.Properties.Name | Should -Contain $Section
        # Iterate over the section's entries; the GPO permissions name their groups in GroupNames, and the rest in Identities
        ForEach ($Entry in $Json.$Section) {
            $Groups = @(If ($Section -eq "ADGPOPermissions") { $Entry.GroupNames } Else { $Entry.Identities })
            # A misspelled property would leave nothing to check
            $Groups | Should -Not -BeNullOrEmpty -Because ("'" + $Entry.Description + "' must name a group")
            @($Groups | Where-Object { $Names -notcontains $_ }) -join "; " | Should -BeNullOrEmpty -Because ("'" + $Entry.Description + "' must name groups in ADGroups")
        }
    }
    It "gives the permissions on the Share namespace's root to All DFS Delegates, and nothing else" {
        # The test above passes on an empty section, so pin this one's only entry
        @($Json.ADDFSNRootPermissions).Count | Should -Be 1
        $Json.ADDFSNRootPermissions[0].DFSNRoots -join ";" | Should -Be "\\contoso.com\Share"
        $Json.ADDFSNRootPermissions[0].Identities -join ";" | Should -Be "All DFS Delegates"
    }
    It "has unique user and OU names" {
        @($Json.ADUsers | Group-Object -Property SamAccountName | Where-Object { $_.Count -gt 1 }) | Should -BeNullOrEmpty
        @($Json.ADOrganizationalUnits | Group-Object -Property { $_.Name + "," + $_.Path } | Where-Object { $_.Count -gt 1 }) | Should -BeNullOrEmpty
    }
    It "delegates every <Kind> OU, for all departments and for each one, to its own group" -ForEach @(
        @{ Kind = "Groups";           Permission = "FullControlGroups" }
        @{ Kind = "People";           Permission = "FullControlUsers" }
        @{ Kind = "Servers";          Permission = "FullControlComputers" }
        @{ Kind = "Service Accounts"; Permission = "FullControlUsers" }
        @{ Kind = "Workstations";     Permission = "FullControlComputers" }
    ) {
        # Build the delegations that the OUs call for; 13 entries once named another group or OU, copied and pasted from a neighbour
        $TopOU    = "OU=" + $Kind + ",DC=contoso,DC=com"
        $Expected = @("All " + $Kind + " Delegates | " + $Permission + " | " + $TopOU)
        $Expected += $Json.ADOrganizationalUnits | Where-Object { $_.Path -eq $TopOU } | ForEach-Object { $_.Name + " " + $Kind + " Delegates | " + $Permission + " | OU=" + $_.Name + "," + $TopOU }
        $Expected.Count | Should -Be 8
        # Get the delegations on those OUs, and compare
        $Actual = @($Json.ADOUDelegations | Where-Object { ($_.OUs -join ";").EndsWith($TopOU) } | ForEach-Object { ($_.Identities -join ";") + " | " + ($_.Permissions -join ";") + " | " + ($_.OUs -join ";") })
        ($Actual | Sort-Object) -join "`n" | Should -Be (($Expected | Sort-Object) -join "`n")
    }
    It "has no OU delegations beyond the 40 that the OUs call for, and describes each one's own group" {
        @($Json.ADOUDelegations).Count | Should -Be 40
        @($Json.ADOUDelegations | Where-Object { $_.Description.EndsWith(" OU to the " + ($_.Identities -join ";") + " group") -eq $false } | ForEach-Object { $_.Description }) | Should -BeNullOrEmpty
    }
    It "delegates each department's own GPOs to its own group, and all of the lab's GPOs to All GPO Delegates" {
        ForEach ($Entry in $Json.ADGPOPermissions) {
            $Entry.GroupNames.Count | Should -Be 1
            $Department = $Entry.GroupNames[0] -replace " GPO Delegates$", ""
            $Expected = @($Json.ADGroupPolicyObjects | ForEach-Object { $_.Name } | Where-Object { $Department -eq "All" -or $_ -match ("^" + $Department + " (People|Servers|Workstations) Settings$") })
            $Expected | Should -Not -BeNullOrEmpty
            (@($Entry.GPONames) | Sort-Object) -join "`n" | Should -Be (($Expected | Sort-Object) -join "`n")
        }
        @($Json.ADGPOPermissions | ForEach-Object { $_.GroupNames } | Sort-Object -Unique).Count | Should -Be 8
    }
    It "never delegates the default domain policies, which would amount to control of the domain" {
        @($Json.ADGPOPermissions | ForEach-Object { $_.GPONames } | Where-Object { $_ -like "Default Domain*" }) | Should -BeNullOrEmpty
    }
    It "sets the lab users' passwords never to expire" {
        $Json.ADUserDefaults.PasswordNeverExpires | Should -BeOfType [Boolean]
        $Json.ADUserDefaults.PasswordNeverExpires | Should -BeTrue
        @($Json.ADUsers | Where-Object { $null -ne $_.PSObject.Properties["PasswordNeverExpires"] }) | Should -BeNullOrEmpty
    }
}

Describe "Repository contents" {
    It "tracks no Windows SIM catalog (.clg) files and ignores them" {
        Get-Content -LiteralPath (Join-Path -Path $RepoRoot -ChildPath ".gitignore") | Should -Contain "WIM/*/*.clg"
        # Determine if the repo root is the top of its own git work tree; an export without .git can sit inside another work tree (the Orchestrator repo ignores /*), where git ls-files lists nothing and the test would pass vacuously
        $OwnWorkTree = $false
        Try {
            $TopLevel = & git -C $RepoRoot rev-parse --show-toplevel 2>$null
            # Determine if git found a top level; compare it with the repo root as full Windows paths, ignoring case and trailing separators
            If ($LASTEXITCODE -eq 0 -and [String]::IsNullOrWhiteSpace("$TopLevel") -eq $false) {
                $Normalise = { Param ([String]$Path) [System.IO.Path]::GetFullPath($Path.Trim().Replace("/", "\")).TrimEnd("\") }
                $OwnWorkTree = [String]::Equals((& $Normalise "$TopLevel"), (& $Normalise $RepoRoot), [System.StringComparison]::OrdinalIgnoreCase)
            }
        } Catch {
            $OwnWorkTree = $false
        }
        If ($OwnWorkTree -eq $false) {
            Set-ItResult -Skipped -Because "the repo root isn't the top of its own git work tree (an export, perhaps inside another repo), or git isn't available, so its tracked files can't be listed"
            return
        }
        $Tracked = @(& git -C $RepoRoot ls-files -- "*.clg")
        $LASTEXITCODE | Should -Be 0 -Because "git ls-files must succeed for an empty list to mean anything"
        $Tracked | Should -BeNullOrEmpty
    }
}
