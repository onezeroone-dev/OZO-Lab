<#
    .SYNOPSIS
    Runs the OZO Lab static tests.
    .DESCRIPTION
    Imports Pester 5.5 or later explicitly (Windows PowerShell 5.1 ships with Pester 3.4) and PSScriptAnalyzer, then runs every test in the Tests\Static folder. The tests only read the build files, and run Invoke-LinuxTests.ps1 with a stand-in for wsl.exe: they need no elevation, no Hyper-V, no lab VM, no WSL and no network. Exits with 0 only when the whole run passed; otherwise with the number of failed tests, containers and blocks (at least 1). Writes a warning naming each skipped test, with the reason given to Set-ItResult -Skipped -Because, if any; skipped tests don't change the exit code.
    .PARAMETER Output
    Specifies the Pester output verbosity: None, Normal, Detailed or Diagnostic. The default is Normal.
    .EXAMPLE
    pwsh -NoProfile -File .\Tests\Invoke-Tests.ps1
    .EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-Tests.ps1
#>
[CmdletBinding()]
Param (
    [Parameter(Mandatory = $false)][ValidateSet("None", "Normal", "Detailed", "Diagnostic")][String]$Output = "Normal"
)
# Import Pester 5.5 or later and PSScriptAnalyzer; a missing module fails the run rather than skipping tests
Import-Module -Name Pester -MinimumVersion 5.5.0 -ErrorAction Stop
Import-Module -Name PSScriptAnalyzer -ErrorAction Stop
# Configure and run Pester
$Configuration = New-PesterConfiguration
$Configuration.Run.Path = (Join-Path -Path $PSScriptRoot -ChildPath "Static")
$Configuration.Run.PassThru = $true
$Configuration.Output.Verbosity = $Output
$Result = Invoke-Pester -Configuration $Configuration
# Iterate over the skipped tests; warn about each one, so a skip is never silent, without changing the exit code
ForEach ($Test in @($Result.Skipped | Where-Object { $null -ne $_ })) {
    # Get the reason that Set-ItResult -Skipped -Because recorded; a test skipped with -Skip, or without -Because, records none
    $Reason = (@($Test.ErrorRecord | Where-Object { $null -ne $_ } | ForEach-Object { $_.Exception.Message -replace '^is skipped(, because |$)', '' } | Where-Object { [String]::IsNullOrWhiteSpace($_) -eq $false }) -join "; ")
    # Determine if no reason was recorded
    If ([String]::IsNullOrEmpty($Reason) -eq $true) {
        # No reason; say so
        $Reason = "no reason given"
    }
    # Warn, naming the test and the reason
    Write-Warning -Message ("Skipped: " + $Test.ExpandedPath + " (" + $Reason + ")")
}
Write-Verbose -Message ("PowerShell " + $PSVersionTable.PSVersion + ", Pester " + (Get-Module -Name Pester).Version)
# A container that fails to load leaves its tests uncounted, so check the overall result
If ($Result.Result -ne "Passed") {
    exit ([Math]::Max(1, ($Result.FailedCount + $Result.FailedContainersCount + $Result.FailedBlocksCount)))
}
exit 0
