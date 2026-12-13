<#
    .SYNOPSIS
    Runs the OZO Linux Lab's tests in WSL.
    .DESCRIPTION
    Runs Tests\Linux\AlmaLinux\run-tests.sh in the WSL distribution AlmaLinux-10 and Tests\Linux\Debian\run-tests.sh in the WSL distribution Debian. They check the kickstart in Builds\AlmaLinux and the preseed in Builds\Debian, and then, with a self-test, that the checks catch broken copies of them. They read files only: they need no lab VM and install nothing. See the top of each run-tests.sh for the packages its distribution needs.

    Exits with 0 only when every suite passed and said so in its last line, 1 when a suite failed, and 2 when a suite couldn't run: WSL, its distribution or a package it needs is missing, or it stopped without giving a result.
    .PARAMETER Suite
    Specifies the suites to run: AlmaLinux, Debian or both. The default is both.
    .EXAMPLE
    pwsh -NoProfile -File .\Tests\Invoke-LinuxTests.ps1
    .EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-LinuxTests.ps1 -Suite Debian
#>
[CmdletBinding()]
Param (
    [Parameter(Mandatory = $false)][ValidateSet("AlmaLinux", "Debian")][String[]]$Suite = @("AlmaLinux", "Debian")
)
# Set the WSL distribution for each suite, and the repo root
$Distros  = @{ "AlmaLinux" = "AlmaLinux-10"; "Debian" = "Debian" }
$RepoRoot = Split-Path -Path $PSScriptRoot -Parent
# Determine if wsl.exe is missing
If ($null -eq (Get-Command -Name "wsl.exe" -CommandType Application -ErrorAction SilentlyContinue)) {
    # wsl.exe is missing; report it and exit
    Write-Error -Message "wsl.exe not found. Install WSL, then the distributions AlmaLinux-10 and Debian." -ErrorAction Continue
    exit 2
}
# List the installed distributions; ask for UTF-8, and strip any NULs, because many wsl.exe builds still write UTF-16LE
$PreviousWslUtf8 = $Env:WSL_UTF8
$Env:WSL_UTF8 = "1"
Try {
    $Installed = @(& wsl.exe --list --quiet 2>$null | ForEach-Object { ($_ -replace "`0", "").Trim() } | Where-Object { $_ -ne "" })
} Finally {
    $Env:WSL_UTF8 = $PreviousWslUtf8
}
# Iterate over the suites; run each, and keep the worst result
$ExitCode = 0
ForEach ($Name in $Suite) {
    # Set the suite's distribution
    $Distro = $Distros[$Name]
    # Determine if the distribution is missing
    If ($Installed -notcontains $Distro) {
        # Distribution is missing; report it and go to the next suite
        Write-Error -Message ("The WSL distribution '" + $Distro + "' isn't installed. Install it with: wsl --install " + $Distro) -ErrorAction Continue
        $ExitCode = 2
        continue
    }
    # Distribution is installed; write a heading to the same stream as the suite's own output, so they stay together when redirected, and run the suite, keeping its output to find its last line
    Write-Output -InputObject ("=== " + $Name + " (WSL " + $Distro + ")")
    $Lines = New-Object -TypeName "System.Collections.Generic.List[String]"
    & wsl.exe -d $Distro -u root --cd $RepoRoot --exec sh ("Tests/Linux/" + $Name + "/run-tests.sh") | ForEach-Object {
        # Keep the line, and pass it on
        $Lines.Add($_)
        $_
    }
    # Get the last line that isn't blank; it's an empty string if there is none
    $LastLine = (@($Lines | Where-Object { [String]::IsNullOrWhiteSpace($_) -eq $false } | Select-Object -Last 1) -join "").Trim()
    # Determine if a check failed; a suite that couldn't run (2) outranks a failed check (1)
    If ($LASTEXITCODE -eq 1) {
        # A check failed; set the exit code to at least 1
        $ExitCode = [Math]::Max($ExitCode, 1)
    # ElseIf determine if the suite didn't pass; every other code, including wsl.exe's own errors, means it couldn't run
    } ElseIf ($LASTEXITCODE -ne 0) {
        # Suite couldn't run; report it and set the exit code to 2
        Write-Error -Message ("The " + $Name + " suite couldn't run (exit code " + $LASTEXITCODE + ").") -ErrorAction Continue
        $ExitCode = 2
    # ElseIf determine if the suite exited 0 without saying that every check passed
    } ElseIf ($LastLine -cnotmatch '^SUMMARY: all checks passed for [1-9][0-9]* [a-z]+\(s\)\.$') {
        # Suite ended early; report it and set the exit code to 2
        Write-Error -Message ("The " + $Name + " suite exited 0 without saying that all its checks passed, so it ended early.") -ErrorAction Continue
        $ExitCode = 2
    }
}
# Exit with the worst result
exit $ExitCode
