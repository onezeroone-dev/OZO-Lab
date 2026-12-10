# Tests for Tests\Invoke-LinuxTests.ps1, the Linux suites' runner. A function named wsl.exe, with the alias wsl, stands in for the real one, so
# they need no WSL and run no Linux suite.

BeforeAll {
    $RepoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    $Runner   = Join-Path -Path $RepoRoot -ChildPath "Tests\Invoke-LinuxTests.ps1"
    # Get each suite's real passing summary line, so the runner can't drift from the suites
    $Summary = @{}
    ForEach ($Name in "AlmaLinux", "Debian") {
        $Found = [Regex]::Matches([System.IO.File]::ReadAllText((Join-Path -Path $RepoRoot -ChildPath ("Tests\Linux\" + $Name + "\run-tests.sh"))), '(?m)^echo "(SUMMARY: all checks passed [^"]*)"\r?$')
        If ($Found.Count -ne 1) { Throw ("Expected one passing summary in " + $Name + "'s run-tests.sh; found " + $Found.Count + ".") }
        $Summary[$Name] = $Found[0].Groups[1].Value.Replace('$COUNT', "1")
    }
    Function wsl.exe {
        # Stands in for wsl.exe: lists the distributions, or gives the suite's output and exit code
        # Determine if the distributions are wanted
        If ($args[0] -eq "--list") {
            $Wsl.Distros
            $global:LASTEXITCODE = 0
            Return
        }
        # A suite is wanted; record the call, write the suite's output and set its exit code
        $Wsl.Calls.Add(($args -join " "))
        $Name = ([String]$args[-1]).Split("/")[2]
        $Wsl.Lines[$Name]
        $global:LASTEXITCODE = $Wsl.Codes[$Name]
    }
    # Cover the name without .exe too; otherwise a runner that called wsl would start the real suites
    Set-Alias -Name wsl -Value wsl.exe
    Function Invoke-TestRunner {
        # Runs the runner with the stand-in and returns its output, as strings, and its exit code
        Param ([Hashtable]$Parameters = @{})
        $Output = @(& $Runner @Parameters 2>&1 | ForEach-Object { [String]$_ })
        Return [PSCustomObject]@{ Output = $Output; Text = $Output -join "`n"; ExitCode = $LASTEXITCODE }
    }
}

Describe "Linux suites' runner" {
    BeforeEach {
        # Both distributions are installed and both suites pass, unless a test changes it
        Mock -CommandName Get-Command -ParameterFilter { $Name -eq "wsl.exe" } -MockWith { "wsl.exe" }
        $Wsl = @{
            Distros = @("AlmaLinux-10", "Debian")
            Lines   = @{ "AlmaLinux" = @("alma output", "", $Summary["AlmaLinux"]); "Debian" = @("debian output", "", $Summary["Debian"]) }
            Codes   = @{ "AlmaLinux" = 0; "Debian" = 0 }
            Calls   = New-Object -TypeName "System.Collections.Generic.List[String]"
        }
    }
    It "stands in for WSL under the name <_>" -ForEach @("wsl", "wsl.exe") {
        # The real WSL could only list its distributions here
        $Wsl.Distros = @("stand-in")
        & $_ --list --quiet | Should -Be "stand-in"
    }
    It "exits 0 when both suites pass, and passes on their output in order" {
        $Result = Invoke-TestRunner
        $Result.ExitCode | Should -Be 0
        $Result.Output | Should -Be @("=== AlmaLinux (WSL AlmaLinux-10)", "alma output", "", $Summary["AlmaLinux"], "=== Debian (WSL Debian)", "debian output", "", $Summary["Debian"])
    }
    It "runs each suite as root, from the repo root, in its own distribution" {
        $null = Invoke-TestRunner
        @($Wsl.Calls) | Should -Be @(("-d AlmaLinux-10 -u root --cd " + $RepoRoot + " --exec sh Tests/Linux/AlmaLinux/run-tests.sh"), ("-d Debian -u root --cd " + $RepoRoot + " --exec sh Tests/Linux/Debian/run-tests.sh"))
    }
    It "runs only the suite it is asked for" {
        $Wsl.Distros = @("Debian")
        (Invoke-TestRunner -Parameters @{ Suite = "Debian" }).ExitCode | Should -Be 0
        $Wsl.Calls.Count | Should -Be 1
        $Wsl.Calls[0] | Should -BeLike "-d Debian *"
    }
    It "still exits 0 when blank lines follow the summary" {
        $Wsl.Lines["Debian"] += @("", " ")
        (Invoke-TestRunner).ExitCode | Should -Be 0
    }
    It "exits 2 when the <Suite> suite exits 0 but <Case>" -ForEach @(
        ForEach ($Suite in "AlmaLinux", "Debian") {
            @{ Suite = $Suite; Case = "prints nothing";                      Lines = @() }
            @{ Suite = $Suite; Case = "never prints its summary";            Lines = @("ok: one check", "ok: two checks") }
            @{ Suite = $Suite; Case = "checked no files";                    Lines = @("SUMMARY: all checks passed for 0 file(s).") }
            @{ Suite = $Suite; Case = "its summary reports failures";        Lines = @("SUMMARY: 1 failure(s) in 1 file(s):") }
            @{ Suite = $Suite; Case = "goes on after the summary";           Lines = @("SUMMARY: all checks passed for 1 file(s).", "then this") }
            @{ Suite = $Suite; Case = "its summary is only part of a line";  Lines = @("not ok: SUMMARY: all checks passed for 1 file(s).") }
            @{ Suite = $Suite; Case = "only the self-test says it passed";   Lines = @("SELF-TEST: all 5 case(s) passed.") }
        }
    ) {
        $Wsl.Lines[$Suite] = $Lines
        $Result = Invoke-TestRunner
        $Result.ExitCode | Should -Be 2
        $Result.Text | Should -BeLike ("*The " + $Suite + " suite exited 0 without saying that all its checks passed*")
        # The other suite still runs
        $Wsl.Calls.Count | Should -Be 2
    }
    It "exits <Expected> when the suites exit <Alma> and <Debian>" -ForEach @(
        @{ Alma = 1; Debian = 0; Expected = 1 }
        @{ Alma = 0; Debian = 1; Expected = 1 }
        @{ Alma = 1; Debian = 1; Expected = 1 }
        @{ Alma = 2; Debian = 0; Expected = 2 }
        @{ Alma = 2; Debian = 1; Expected = 2 }
        @{ Alma = 1; Debian = 2; Expected = 2 }
        @{ Alma = 127; Debian = 0; Expected = 2 }
        @{ Alma = 0; Debian = -1; Expected = 2 }
    ) {
        # The summary is there, so only the exit code can fail the run
        $Wsl.Codes = @{ "AlmaLinux" = $Alma; "Debian" = $Debian }
        $Result = Invoke-TestRunner
        $Result.ExitCode | Should -Be $Expected
        # Only a code other than 0 and 1 means that the suite couldn't run
        ($Result.Text -like "*suite couldn't run (exit code*") | Should -Be ($Expected -eq 2)
        $Wsl.Calls.Count | Should -Be 2
    }
    It "exits 1, not 2, when a failed suite prints no summary" {
        $Wsl.Codes["AlmaLinux"] = 1
        $Wsl.Lines["AlmaLinux"] = @("FAIL something")
        $Result = Invoke-TestRunner
        $Result.ExitCode | Should -Be 1
        $Result.Text | Should -Not -BeLike "*ended early*"
    }
    It "exits 2 and still runs the other suite when a distribution is missing" {
        $Wsl.Distros = @("Debian")
        $Result = Invoke-TestRunner
        $Result.ExitCode | Should -Be 2
        $Result.Text | Should -BeLike "*The WSL distribution 'AlmaLinux-10' isn't installed*"
        $Wsl.Calls.Count | Should -Be 1
    }
    It "finds the distributions when wsl.exe lists them with NULs and spaces (UTF-16)" {
        $Wsl.Distros = @("A`0l`0m`0a`0L`0i`0n`0u`0x`0-`01`00`0 ", "`0", "D`0e`0b`0i`0a`0n`0")
        (Invoke-TestRunner).ExitCode | Should -Be 0
    }
    It "puts WSL_UTF8 back as it was" {
        $Before = $Env:WSL_UTF8
        Try {
            $Env:WSL_UTF8 = "test"
            $null = Invoke-TestRunner
            $Env:WSL_UTF8 | Should -BeExactly "test"
        } Finally {
            $Env:WSL_UTF8 = $Before
        }
    }
    It "exits 2 and runs nothing when wsl.exe is missing" {
        Mock -CommandName Get-Command -ParameterFilter { $Name -eq "wsl.exe" } -MockWith { }
        $Result = Invoke-TestRunner
        $Result.ExitCode | Should -Be 2
        $Result.Text | Should -BeLike "*wsl.exe not found*"
        $Wsl.Calls.Count | Should -Be 0
    }
}
