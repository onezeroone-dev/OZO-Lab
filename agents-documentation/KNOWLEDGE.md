# Knowledge

Labels: **Verified** (observed or tested, with evidence) · **Inferred**
(reasoned, not tested) · **Hypothesis** (to be tested)

Never copy a lab password into these files; the source of truth is the write-up's Architecture page (see `~/Git/Orchestrator/claude/labs/ozo-ad-lab.md`, "Credentials").

## Environment and commands

- **Tests (static only, added by Linny 2026-12-05):** `pwsh -NoProfile -File .\Tests\Invoke-Tests.ps1` and `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-Tests.ps1`. Needs Pester 5.5+ and PSScriptAnalyzer; no elevation, Hyper-V or network. Checks: answer-file XML and `cpi:offlineImage` paths, script parse and PSSA errors, Gallery pins (`-RequiredVersion`, `-Repository PSGallery`, exact literal versions, NTFSSecurity 4.2.6), Authenticode check before the event log provider setup, DFSN role, DHCP pool .101-.254 and delayed start, guarded one-time steps, ADWS wait, stage markers, JSON group uniqueness and order, no tracked `.clg`. 45/45 pass in PowerShell 7.6.10 and 5.1 (Pester 6.2.0), exit 0; 23 fail against the pre-change `HEAD` (22f63f5), exit 23. **Verified** 2026-12-05. Nothing exercises the scripts' behaviour: that needs a lab rebuild. **Since then:** 92/92 on both editions, exit 0 (2026-12-05, after the time-source and attempt-counter fixes). After Pshelly's fixes from Contesta's audit (2026-12-05): still 92/92 on both editions, exit 0. The decimal-separator comment test is now a behaviour test (a comma-decimal stripchart keeps the Hyper-V provider and warns). The `.clg` test is skipped, with a reason, unless `git -C <repo> rev-parse --show-toplevel` (normalised) is the repo root, so an export without `.git` inside another work tree (the Orchestrator repo ignores `/*`) no longer passes vacuously; it fails if `git ls-files` fails. Proven 2026-12-05 by an export inside a scratch repo: old test Passed, new test Skipped. The runner now writes a warning naming each skipped test and its reason; skips don't change the exit code. Still 92/92 on both editions, exit 0 (Pshelly, 2026-12-05).
- General PowerShell and Pester pitfalls, including how to start the 5.1 run correctly, are in `~/Git/Orchestrator/claude/knowledge/powershell-pitfalls.md` (moved there 2026-12-05).
- Lint: `Invoke-ScriptAnalyzer -Path .\Builds -Recurse -Severity Warning,Error` gives only the 4 accepted findings on 2026-12-05 (end of step 4): `PSAvoidUsingConvertToSecureStringWithPlainText` twice (the public lab password, client and server oobeSystem) and `PSAvoidUsingComputerNameHardcoded` twice (`dc.contoso.com`). Since 2026-12-07 only the 2 `ConvertTo-SecureString` findings remain (DHCP `-ComputerName` removed; Pshelly, PSSA 1.25.0). **Verified** (Pshelly). Earlier, after the phase 2 changes: the same 3 accepted Errors, plus `PSAvoidUsingWriteHost` warnings in the server oobeSystem script (deliberate: the output goes to the transcript, and functions there must not emit to the pipeline). On 2026-12-04: 3 Errors, all in `Builds/Windows Server/OZO AD Lab/oobesystem-synchronous.ps1`: `PSAvoidUsingConvertToSecureStringWithPlainText` x1 (the DSRM password) and `PSAvoidUsingComputerNameHardcoded` x2 (`dc.contoso.com` in DHCP cmdlets). The other three scripts were clean. **Verified** (PSScriptAnalyzer 1.25.0, PowerShell 7.6.10).
- All four build scripts parse without errors. **Verified** (2026-12-04, PowerShell parser).
- `ozo-ad-lab-configuration.json` parses with `ConvertFrom-Json`: 43 OUs, 88 groups (87 after the duplicate "IT AD Delegates" was merged on 2026-12-05), 21 users, 40 OU delegations, 24 GPOs, 8 GPO permission sets, 1 contact. **Verified** (2026-12-04). The contact is the fictional "Avery Example" (`+1-206-555-0100`) since 2026-12-05; it was "William Gates" (the human's decision, after Lawra).
- The build scripts run inside the VMs during Windows setup; testing them for real means rebuilding the lab, which only the human does (lab notes, "Expiry and rebuild"). **Verified** (lab notes).

- **Linux tests (2026-12-09):** `pwsh -NoProfile -File ./Tests/Invoke-LinuxTests.ps1` (7 or 5.1)
  runs the kickstart and preseed suites in WSL (`AlmaLinux-10`, `Debian`).
  Exit 0 passed, 1 a check failed, 2 couldn't run or ended before its passing
  `SUMMARY` line. About 27 minutes (2026-12-12). Since
  D22 (2026-12-10): 269 AlmaLinux cases and 285 Debian, of which Contesta ran
  268 + 284, exit 0 (`g50` and `l17` came after; her audits are in LOG.md). Static: 220 (three came after her run). **Verified**. Since D25 (2026-12-12): 294 + 302, Linny's run, exit 0; not audited yet. After Contesta's D24/D25 gaps were closed (2026-12-12): 307 + 314, Linny's run, exit 0.
  Knowledge: [KNOWLEDGE-ALMALINUX.md](KNOWLEDGE-ALMALINUX.md),
  [KNOWLEDGE-DEBIAN.md](KNOWLEDGE-DEBIAN.md).

## Architecture and key facts

- Build flow (both VMs): `Autounattend.xml` windowsPE installs the single-edition image; specialize runs `robocopy "D:\OZO AD Lab" "C:\ProgramData\OZO AD Lab"` then `specialize-synchronous.ps1`; oobeSystem autologs on as Administrator and runs `oobesystem-synchronous.ps1`. Transcripts go to `C:\ProgramData\OZO AD Lab\*.log`. **Verified** (answer files).
- Server specialize: static IP 172.16.1.2/24, gateway 172.16.1.1, DNS 1.1.1.1, suffix `contoso.com`; installs AD DS, DHCP, DFS Replication, FSRM and RSAT. **Verified**. Since 2026-12-05 (phase 2, Linny) it also installs DFS Namespaces (`FS-DFS-Namespace`, the likely cause of the write-up's `New-DfsnRoot` known issue) and the NuGet provider pinned to 2.8.5.208. **Unverified in a build.**
- **DC time source (Pshelly, 2026-12-05):** public NTP when it gets out, otherwise the Hyper-V host's time provider. Every write in `Set-OZOLabTimeSource` only warns, so the stage never fails over time. **Unverified in a build.**
- **Server oobeSystem since 2026-12-05 (phase 2, not yet run in a build):** stage chosen from `stage-2-configured.done`, then `stage-1-forest-installed.done` newer than the last boot (restart pending), then `Win32_ComputerSystem.DomainRole` >= 4 (second stage), else first stage. The at-logon task is registered at the start of stage 1; a failed stage doesn't restart and is retried at the next logon, at most 3 times per stage (`stage-<n>-attempts.txt`), then the task is removed. A counter file that doesn't hold a whole number counts as the limit reached, so it can't loop forever (PaulBlart's L8 follow-up; D2). Lab folder ACL set to Administrators and SYSTEM full, Users read. Gallery installs pinned (tables at the top of each oobeSystem script); the event log provider setup runs only after an Authenticode check (Valid plus subject and issuer allowlist), in a child `powershell.exe`. Waits up to 15 minutes for ADWS. DHCP pool 172.16.1.101-254, no exclusion, `DHCPServer` delayed start. Every one-time step is guarded.
- Server oobeSystem before 2026-12-05, first boot (detected by the transcript file not existing): enables RDP with NLA, sets execution policy RemoteSigned, installs DSACL, ImportExcel, NTFSSecurity, OZO, OZOAD, OZOLogger and three OZO scripts from the PowerShell Gallery (unpinned versions), runs `ozo-windows-event-log-provider-setup`, runs `Install-ADDSForest` (`contoso.com`, `CONTOSO`, mode 7), registers an at-logon scheduled task to rerun itself, restarts. Second boot: reverse lookup zone, DHCP authorisation and scope (172.16.1.11-254 effective, gateway .1, DNS .2), moves default users and groups out of `CN=Users` into new OUs, creates `C:\Share` with NTFS permissions and a DomainV2 DFS root `\\contoso.com\Share`, removes the task, restarts. **Verified** (reading).
- Server autologon count is 2 (first and second boot); client is 1. **Verified** (answer files).
- Client: specialize enables the local Administrator; the answer file joins `contoso.com` during setup (`UnattendedJoin`); oobeSystem enables RDP and installs OZO, OZOLogger and the event log provider. **Verified**.
- Both answer files turn Windows Firewall off for all three profiles (Server `Autounattend.xml:121-123`, Client `:106-108`; server lines corrected 2026-12-26), and both oobeSystem scripts turn Remote Desktop on. **Verified** 2026-12-05 (Commela, PaulBlart). Both answer files set `AcceptEula` and `HideEULAPage`, so Setup accepts Microsoft's terms unseen; the README says installing the VMs accepts them (Lawra).
- No build script in this repo applies `ozo-ad-lab-configuration.json`, and nothing in the Orchestrator workspace references it. **Verified** (grep 2026-12-04). How it's applied is an open question. **Hypothesis**: by `ozo-ad-manage-directory-objects` and `ozo-ad-manage-delegations`, run by hand per the write-up.
- `.gitignore` excludes ISOs, WIMs and the extracted ISO contents the Customize-ISOs step copies into `Builds/*`. **Verified**.

## Pitfalls and fixes

- **Plain-text lab credentials in the repo:** the DSRM password is a literal in `Builds/Windows Server/OZO AD Lab/oobesystem-synchronous.ps1` line 36; the client answer file's `UnattendedJoin` credential is plain text (line 118) and is the same string; every user in the configuration JSON has a plain-text `Password`; the Administrator passwords in both answer files use `PlainText false`, which is only Base64 encoding, not encryption. **Verified** (reading; values deliberately not recorded here). Appears intentional for a public teaching lab whose write-up publishes the credentials; risk acceptance belongs to the human.
- **No error handling in the build scripts (before 2026-12-05):** no `Try`/`-ErrorAction Stop`; a failed step is visible only in the transcript, and the second-boot script removes its scheduled task and restarts even if earlier steps failed. **Verified** (reading). Fixed in the server oobeSystem script on 2026-12-05; the client scripts are still unguarded (Dinny's and Pshelly's work).
- **First/second boot detection (before 2026-12-05)** relied on whether the transcript log exists. Replaced by stage markers and the domain role on 2026-12-05.
- **`ozo-ad-lab-configuration.json` group order matters:** `ozo-ad-manage-directory-objects` creates groups in file order and adds each to its `Groups` (these are *parent* groups, not members) right after creating it, and skips a group that already exists. So a parent must appear earlier in the file, and a duplicate entry is silently ignored. "IT AD Delegates" was listed twice; only the first (the "All ..." parents) took effect. Merged into one entry, at the second position, with both parent lists, on 2026-12-05. **Verified** (reading `ozo-ad-manage-directory-objects.ps1` 0.0.1).
- **DHCP cold-start race** (DHCP refuses to serve until AD confirms authorisation) is documented in the lab notes, with "a permanent fix belongs in the OZO-AD-Lab build". **Verified** there (2026-12-03). The server build sets `DHCPServer` to Automatic (Delayed Start) since 2026-12-05. That fixed the server side (no 1046/1059 on 2026-12-19) but leaves the client on 169.254.x.x for about 7.5 minutes after a cold start: see "DHCP after a cold start (2026-12-19)".
- The second-boot `Get-ADObject -Filter *` plus `Where-Object { $_.ObjectClass.ToLower() -eq ... }` would read better and filter left as `-Filter "ObjectClass -eq 'group'"`. **Verified** (reading); a nit.

## Developed expertise

- **Architecture diagram:** `Media/ozo-lab-architecture.odg` is a native LibreOffice Draw file, drawn by Dinny on 2026-12-05 in Atkinson Hyperlegible (bundled with LibreOffice, referenced, not embedded), with Okabe-Ito blue for the AD lab and orange for the Linux lab. Export: `soffice --headless --convert-to 'jpg:draw_jpg_Export:{"PixelWidth":{"type":"long","value":"1200"},"PixelHeight":{"type":"long","value":"675"}}' --outdir Media Media\ozo-lab-architecture.odg` (1200x675, about 75 KB, chosen to replace the 1092x672 write-up image). The human edits the ODG directly. **Verified**.

## M2 (pinned installs and the signature gate): items for Pshelly to confirm

Written by Linny on 2026-12-05; none of these has run in a VM. The line numbers below predate Commela's comment pass (step 4) and have shifted; search by function name.

- Line map, server `Builds/Windows Server/OZO AD Lab/oobesystem-synchronous.ps1`: pin tables `:16-29`, signer allowlist `:31-34`, `Install-OZOLabGalleryItem` `:37-57`, `Test-OZOLabSignature` `:59-75`, warning about unpinned extra versions `:137-140`, gate `:143-146` (throws, so the stage fails and is retried), run `:147` in a child `powershell.exe`. Client `oobesystem-synchronous.ps1`: pins `:4-10`, allowlist `:12-15`, `Test-OZOLabSignature` `:17-36`, installs `:45-55`, gate and run `:57-62` (a bad signature logs an error and the build continues, because the client has no retry). NuGet pins: server `specialize-synchronous.ps1` `:4`, `:14-16`; client `:2`, `:6-8`. **Update 2026-12-26:** most of these line numbers no longer match, so search by name instead: `$GalleryModules`, `$GalleryScripts`, `$AllowedSigners`, `$NuGetProviderVersion`, `$EventLogSetupPath` (the gate and the run) and the function names. Since the map was written, scripts are installed by `Install-OZOLabGalleryScript` (D13), and `Remove-OZOLabUnpinnedModule` removes extra versions of pinned modules instead of only warning.
- **Pins (2026-12-10, D21):** DSACL 1.0.0, ImportExcel 7.8.10, NTFSSecurity 4.2.6 (stays until 5.0.0 is reviewed), OZO 1.9.1, OZOAD 1.1.1, OZOFiles 1.2.0, OZOLogger 1.2.1; scripts ozo-ad-manage-delegations 1.0.0, ozo-ad-manage-directory-objects 1.0.0, ozo-windows-event-log-provider-setup 1.0.1. Raise scripts and modules together: the scripts' `#Requires` refuse older modules. A static test holds a copy of each pinned script's `#Requires`, so a script pin can't be raised without updating it. A VM with modules signed by the old certificate is rebuilt, not upgraded. **Update 2026-12-26:** these versions are D21's, and some have been raised since; the current ones are in `$GalleryModules` and `$GalleryScripts` in the two `oobesystem-synchronous.ps1` scripts.
- Earlier pins (Gallery checked 2026-12-05, superseded): DSACL 1.0.0, ImportExcel 7.8.10, NTFSSecurity 4.2.6, OZO 1.8.0 (raised from 1.7.0 by the consultant after the human published 1.8.0 on 2026-12-05), OZOAD 1.0.0, OZOFiles 1.1.0 (a hidden dependency of ozo-ad-manage-delegations, now explicit), OZOLogger 1.1.0 (raised to 1.2.0 on 2026-12-08, the human's decision; see D13); scripts ozo-ad-manage-delegations 0.0.1, ozo-ad-manage-directory-objects 0.0.1, ozo-windows-event-log-provider-setup 1.0.1; NuGet provider 2.8.5.208 (pinned by version only: `-Repository` doesn't apply to `Install-PackageProvider`). Every OZO module release means bumping these tables and rebuilding the ISOs.
- Allowlist: the signer allowlist in both oobeSystem scripts holds the human's two code-signing identities (Sectigo and SSL.com). Their subjects, issuers, what each signed and the SSL.com expiry are recorded once, in OZO-Publish-PowerShell's KNOWLEDGE.md, "Code-signing identities" (moved there 2026-12-05). Today the allowlist gates only the event log provider setup.
- **Module order doesn't matter in `$GalleryModules` (Pshelly, 2026-12-10).** OZOFiles requires OZO 1.6.0 and OZOLogger 1.1.0 or later (no others in the table require a pinned one), so installing it may also fetch the latest of both. Putting them first wouldn't stop that: the build uses `Install-Module -Force`, and PowerShellGet 1.0.0.1 tells its provider about installed modules, and skips installed dependencies, only without `-Force` (`PSModule.psm1` lines 10606 and 10785). `Remove-OZOLabUnpinnedModule` removes the extra versions. **Verified** by reading the source; not run.
- **Install-Script ignores the pins for dependencies (Verified 2026-12-08, Pshelly).** A script's `RequiredModules` without a version (`ozo-ad-manage-delegations` 0.0.1: OZO, OZOAD, OZOFiles, OZOLogger; `ozo-ad-manage-directory-objects` 0.0.1: ImportExcel, OZO, OZOLogger) make `Install-Script` (PowerShellGet 1.0.0.1 and 2.2.5) resolve each to the latest Gallery release, even when a pinned version is installed. `Save-Script` does the same (checked: it saved OZOLogger 1.2.0). Neither has `-SkipDependencies`. On 2026-12-08 OZOLogger 1.2.0 (Sectigo-signed `.psm1`, unsigned `.psd1`, no catalog) was refused by the publisher check against the catalog-signed 1.1.0, and stage 1 failed. Fix (D13): `Install-OZOLabGalleryScript` downloads `https://www.powershellgallery.com/api/v2/package/<name>/<version>`, checks the nuspec id and version and the Authenticode signer allowlist, copies the `.ps1` to `$Env:ProgramFiles\WindowsPowerShell\Scripts` and adds that folder to the machine Path. `Get-InstalledScript` doesn't list these scripts and `Update-Script` won't touch them, which suits pins. Item (2) below is answered: it does reinstall them.
- **OZOLogger 1.2.0 pin (2026-12-08).** Rechecked by Pshelly on 2026-12-08, from both a `Save-Module` copy and the raw nupkg downloaded from the Gallery API: `OZOLogger.psm1` is Valid, signed by Sectigo `CN=Lievertz Andrew Hubert` (on the allowlist); `OZOLogger.psd1` is `NotSigned` and has no `# SIG # Begin signature block`; there's no `.cat`. So the published 1.2.0 `.psd1` isn't signed, whatever the publishing process intends; worth checking in OZO-Publish-PowerShell. The lab's signer allowlist gates only the scripts (`Test-OZOLabSignature`), not modules; modules rely on `Install-Module`'s own checks. On a fresh VM 1.2.0 is the only version, so the publisher check has nothing to compare against. On a VM that already has 1.1.0 (such as the current DC), remove 1.1.0 first.
- **"WARNING: Removing unpinned version 1.9.1 of OZO." is expected in the DC's
  stage-1 transcript** (v2.1.0 build, Linny, 2026-12-19, **Verified**): it's
  `Remove-OZOLabUnpinnedModule` doing its job after OZOFiles 1.3.0 pulled an
  extra OZO in; the end state has only the pins. Why 1.9.1 rather than the
  latest 1.10.0 is a **Hypothesis**: PowerShellGet 1.0.0.1 may compare the
  versions as strings. Expect the line on every build while OZO is 1.10 or
  later; it isn't a failure. **Outdated from `d522c1e` (OZOFiles 1.4.0
  pin) on:** OZOFiles 1.4.0 requires only OZOLogger 1.1.0, not OZO, and the
  2026-12-24 build's log (`C:\ProgramData\OZO AD Lab\oobesystem-synchronous.log`)
  has no such warning (Linny, **Verified**). Its install fetches OZOLogger at
  the Gallery's latest, so expect "Removing unpinned version ... of OZOLogger"
  once an OZOLogger newer than the pin is published; that's by design.
- **Before releasing OZO Lab v2.0.0, revisit every module and script pin in every OZO Lab script.** The human is bringing the modules up to a new standard in a separate session; most will get a minor version bump (decided 2026-12-08).
- **Every module a pinned script needs must be in `$GalleryModules`.** The scripts no longer pull anything in, so a new dependency in a bumped script pin must be pinned too, or the script fails at run time.
- To confirm: (1) `Get-PackageProvider -ListAvailable -Name NuGet` doesn't prompt to bootstrap under PackageManagement 1.0.0.1 as SYSTEM in specialize; (2) PowerShellGet 1.0.0.1 `Install-Script` doesn't reinstall dependency modules already present; (3) the "overridden by a more specific scope" error from `Set-ExecutionPolicy` is caught and the result checked with `Get-ExecutionPolicy` (**Verified** in the real build, 2026-12-07: stage 1 passed and stage 2 ran); (4) `[String]$Result.Status -ne "Success"` is the right test on `Install-ADDSForest`; (5) `Write-Host` in the server oobeSystem script (deliberate: output goes to the transcript and functions mustn't emit to the pipeline); (6) `Test-OZOLabSignature` is duplicated between server and client (a shared file would need copying onto both ISOs).
- The build runs `ozo-windows-event-log-provider-setup` in a child `powershell.exe` without importing OZOLogger first, because of an unpinned module install in that script (recorded in OZO-Windows-Event-Log-Provider-Setup's KNOWLEDGE.md, moved there 2026-12-05).

## Hypotheses to test

- The lab notes count 25 users and 44 OUs in the live directory, while the JSON has 21 users and 43 OUs; the difference is probably built-in accounts and the OUs the build script creates. **Hypothesis**: reconcile during M1 (read-only queries in the lab, only if it's already running).

## DC misnamed, so DHCP failed in stage 2 (build test, 2026-12-07)

- **Seen** (transcript, DC, stage 2 attempt 1, ~12 s after logon): `Add-DhcpServerInDC` authorized the server but warned `Failed to initiate the authorization check ... The RPC server is unavailable. (1722)`; then `Set-DhcpServerv4DnsSetting` threw `Failed to get DNS setting for DHCP server dc.contoso.com`. **Verified** (transcript).
- **Real cause (Verified, human's investigation on the VM, 2026-12-07):** the DC was named `WIN-8K4D8B9QU4A`, not `dc`, although the answer file on the ISO and `C:\Windows\Panther\unattend.xml` held `<ComputerName>dc</ComputerName>` in the **offlineServicing** pass. setupact.log: new setup engine (MOUPG `ComputerName`/`UnattendComputerName`), then `Callback_ComputerName_Validate:Computer name is WIN-8K4D8B9QU4A`. Media: Server 2025 evaluation build 26100.1742. `dc.contoso.com` didn't exist, so `-ComputerName "dc.contoso.com"` DHCP calls failed (1722) and the server, authorized as dc.contoso.com/172.16.1.2, stayed `IsAuthorized : False` (events 1046/1059); clients got no address. The 1.0.0 lab, same answer file, was named `dc`. **Inferred:** this setup engine doesn't apply offlineServicing Shell-Setup `ComputerName` from Autounattend; not confirmed in Microsoft docs.
- **Fix (Pshelly, 2026-12-07):** `ComputerName` moved to specialize Shell-Setup (its documented home; Microsoft lists offlineServicing and specialize as valid, see SOURCES) and the offlineServicing entry removed, so there's one source of truth; stage 1 throws before anything else unless `$Env:COMPUTERNAME` is `dc` (counted attempt, retried at next logon, task removed after 3); DHCP cmdlets drop `-ComputerName` and run locally. Tests: 3 new, fail on old code (exit 3); 98/98 on 7 and 5.1, exit 0. Not yet run in a build. Kept although the name was the real cause: it's bounded, cheap, and the restart after authorizing still makes the authorization check run now rather than at the next boot; whether it's ever needed is unverified.
- **Earlier theory, superseded:** the DHCPServer service wasn't running or answering yet. Start type at that point: nothing in the build set it before stage 2 (specialize only runs `Install-WindowsFeature DHCP` and `netsh dhcp add securitygroups`), so it was the role's default (Automatic, per Microsoft default; not checked on the VM); stage 2 itself sets delayed-auto only after authorizing. Why an Automatic service wasn't up 12 s after logon on the first boot as a DC is unconfirmed (still starting, or stopped after failing its authorization check). Check `Get-Service DHCPServer` and the System log (source DhcpServer) at the next build if it recurs.
- **DHCP wait kept** (Pshelly, 2026-12-07): `Wait-OZOLabDhcpServer` starts the service if stopped (start type untouched) and polls `Get-DhcpServerSetting` every 15 s, up to 10 minutes, then throws; called before the first DHCP call and again after `Restart-Service DHCPServer`, which follows authorization and the delayed-auto change so the authorization check runs with the service up. Static tests: 3 new, fail on the old code (exit 3), 95/95 on 7 and 5.1, exit 0. Not yet run in a build. Kept although the name was the real cause: it's bounded, cheap, and the restart after authorizing still makes the authorization check run now rather than at the next boot; whether it's ever needed is unverified.

## Audit gap tests (2026-12-07)

- `Wait-OZOLabDhcpServer` is tested by behaviour: the function is loaded from the AST, `Get-Date` is mocked to jump 11 minutes per call, `Get-Service` throws; the test expects "The DHCP server didn't answer within 10 minutes." Mutant Throw→Write-Host fails it. The D12 guard test checks statement order in `Invoke-OZOLabFirstBoot`'s end block; mutant (guard moved after the RDP lines) fails it. **Verified** (Pshelly). Mutant runs in an export fail the `.clg` test as well; that is expected outside a repo.

## DFS root after the promotion boot (2026-12-08)

- Seen and diagnosed by Linny: `\\contoso.com\Share` creation failed with MI RESULT 4 about 6 minutes after the promotion boot, succeeded ~15 minutes later unchanged; details in `~/Git/Orchestrator/claude/labs/ozo-ad-lab.md`, "DFS Namespace after a fresh build (2026-12-08)". Fix D14 (Pshelly): `Wait-OZOLabDfsnRoot`. The transcript line `The DFS root \\contoso.com\Share exists after N tries.` measures the delay: record N at the next rebuild. Not yet run in a build.
- Tests (Pshelly, 2026-12-08): 3 for D14 (call site and order; behaviour: fails twice then succeeds, one Dfs restart, logs; behaviour: `Get-Date` jumps 11 min per call, expects the throw with `20 minutes (2 tries)`), 2 for D15 (call guarded by ` -eq True` and before the restart plan; behaviour with the real `New-ScheduledTask*` object builders and a mocked `Register-ScheduledTask`: boot trigger, `PT2M`, SYSTEM, decoded command unregisters before `shutdown`, rerun registers nothing), plus a new restart-message case. 11 fail on the old scripts (exit 11); 114/114 on 7 and 5.1, exit 0. The D15 behaviour test needs the ScheduledTasks module (Windows).

- **2026-12-19, v2.0.0 by the public path:** 27 tries, about 13 minutes
  (26 on 2026-12-13). **Verified** (DC transcript).
- **ABE is off on `\\contoso.com\Share` after the build** although stage 2
  creates the share with `-FolderEnumerationMode AccessBased`: the share
  reads Unrestricted and `Get-DfsnRoot` has no ABE flag. **Verified**
  2026-12-19 (Linny). Cause **Inferred**: creating the domain root resets
  it. Whether earlier builds had ABE: unknown.
- **ABE fix (D28) verified in the v2.1.0 build (Linny, 2026-12-19).**
  The transcript has both "Access-based enumeration is on ..." lines and no
  warning. `(Get-DfsnRoot \\contoso.com\Share).Flags` is exactly
  `AccessBased Enumeration`, `(Get-SmbShare Share).FolderEnumerationMode` is
  `AccessBased`, and `dfsutil property abe \\contoso.com\Share` says "ABDE
  ENABLED". All of these stayed on after `Restart-Service Dfs -Force` and
  after a full reboot of the DC. So the service doesn't rewrite the share
  at startup; the v2.0.0 reset happened when the root was created
  (**Inferred**). **Verified**.
- **ABE behaviour (Linny, 2026-12-19, Verified):** a standing fixture is
  on the DC: `C:\Share\ABE-Test-Admins-Only` (protected; SYSTEM,
  Administrators, Domain Admins full) and `C:\Share\ABE-Test-Everyone`
  (inherits, plus Domain Users `(OI)(CI)(RX)`). From the client, through
  either `\\contoso.com\Share` or `\\dc.contoso.com\Share`, `msantos` lists
  only ABE-Test-Everyone and the Administrator lists both. Opening the hidden
  folder by full path gives *not found*, not access denied; creating a file
  inside it gives access denied (0x80070005), while a missing folder gives
  path not found (0x80070003). Use the create test to prove a folder is
  hidden rather than missing.
- **`C:\Share` grants Domain Users read on the root folder only** (no
  `(OI)(CI)`), so a folder created under it isn't readable by Domain Users
  unless granted. **Verified** (Linny, 2026-12-19). Intended: D30.
  The full list on the DC (`icacls`, 2026-12-26, **Verified**): CREATOR OWNER,
  SYSTEM, Administrators and Domain Admins full, inherited by what's created
  under it; Domain Users read, this folder only; no `BUILTIN\Users` entry, so
  the build's `Remove-NTFSAccess` calls work.
- **`Get-DfsnRoot` fails for minutes after a DC boot** ("Can't enumerate DFS
  namespaces ... One or more parameter values passed to the method were
  invalid"), still at 3 minutes; `dfsutil` works and clients reach the
  namespace. **Inferred:** the same delay the build waits out. After a boot,
  check with `dfsutil` or wait. (Linny, 2026-12-19.)
- **ABE fix (D28, Pshelly, 2026-12-19), as built:** stage 2
  calls `Enable-OZOLabShareAccessBasedEnumeration` right after
  `Wait-OZOLabDfsnRoot` (including when the root already existed): first
  `Set-DfsnRoot -Path \\contoso.com\Share -EnableAccessBasedEnumeration
  $true`, then `Set-SmbShare -Name Share -FolderEnumerationMode AccessBased
  -Force`, each in its own `Try`; a failure is a `Write-Warning` and the
  stage carries on. Microsoft Learn ("Enable access-based enumeration on a
  namespace"; `Set-DfsnRoot`) documents the namespace setting as the way to
  turn ABE on for a namespace, and share-level ABE for the files inside
  folder targets; it doesn't say whether the DFS Namespace service rewrites
  the root share's own setting. That it does (and so reset it) is
  **Inferred**; the share is set second, so both end on either way.
  **At the rebuild, check on dc:** `(Get-SmbShare -Name Share).FolderEnumerationMode`
  is `AccessBased`; `(Get-DfsnRoot -Path \\contoso.com\Share).Flags`
  includes `AccessBased Enumeration` (exact flag text **Unverified**); the
  transcript has both "Access-based enumeration is on ..." lines and no
  "Couldn't turn on access-based enumeration" warning; and whether a
  `Restart-Service Dfs` or a reboot leaves both on (if the share flips back
  to Unrestricted after a reboot, the service does rewrite it, and only the
  namespace setting matters).
- Tests (Pshelly, 2026-12-19): 7 for D28 (call site after
  `Wait-OZOLabDfsnRoot` as a top-level stage statement, no setters in the
  stage; both setters with `-ErrorAction Stop`, `-Confirm:$false`/`-Force`;
  namespace before share; each failing warns without throwing; both failing;
  rerun). Red on the old script: 7 failed, exit 8. 227/227 on 7.6.11 and
  5.1, exit 0.

## Client final restart (D15, 2026-12-08)

- Task `OZO AD Lab Final Restart`, marker `C:\ProgramData\OZO AD Lab\final-restart-registered.done`. Not yet run in a build: check at the next client build that the task fires ~2 min after the first restart, removes itself, and the client comes back once more. Whether autologon still happens after the extra restart (`LogonCount` 1) is **unverified**.

## Audit gap tests for D13-D15 (2026-12-08)

- Written by Pshelly from Contesta's audit of ecc86bf (9 of 31 mutants survived, one hung the suite). 148/148 on PowerShell 7.6.10 and 5.1 (Pester 6.2.0), runner exit 0 on both. **Verified**.
- Mutation check with Contesta's mutants on a scratch copy: M2, M4, M6, M7, M8, M9, M11, M13, M15, M16b, M16c, M18, M24, M26, M27, M28 all fail the suite now; M13 (D14 never gives up) and M16c (SYSVOL wait unbounded) fail red with "runaway", no hang; baseline green. **Verified**.
- New behaviour tests: `Test-OZOLabSignature` from each script's AST with its real allowlist (true for each signer; false for subject/issuer mismatch, crossed signers, case-only differences, NotSigned, HashMismatch, missing file); `Install-OZOLabGalleryScript` nuspec id, path-specific signature mock on `content\<name>.ps1` checked before the copy, the already-installed shortcut (bad signature or other version reinstalls), success path (copy source and destination, machine Path added once, left alone when present); server/client pin agreement for every item both install; D14 early return, bounded SYSVOL wait, in-loop re-check; D15 registration failure (throws, no marker), `RunLevel Highest`, `$Joined = $true` only in the `Try` after `Add-Computer`; runaway guards (`Start-Sleep` mock throws after 50 calls) in every mocked-clock wait test.
- **Code change for testability (behaviour unchanged):** both oobeSystem scripts now read and write the machine Path through `Get-OZOLabMachinePath` and `Set-OZOLabMachinePath` (thin wrappers around `[Environment]`), because the static .NET call can't be mocked. The tests never load the real wrappers: they define fail-closed stubs that throw, then mock them, so no test (and no mutant that skips a guard) can write the real machine Path. Before this, a mutant that skipped the signature check (M1, M2) ran on into the real `SetEnvironmentVariable("Path", ..., "Machine")` under the test; unelevated it most likely threw, but nothing guaranteed that. **Verified** by reading; the wrappers are in the "identical copies" test.
- **Machine Path wrappers, static test (Pshelly, 2026-12-08, from Contesta's rerun):** the wrapper bodies are never executed (they'd write the real Path), so `Describe "Machine Path wrappers in the <Role> oobeSystem script"` checks each script's AST: `Set-OZOLabMachinePath` has the one parameter `Value` and its body is exactly `[Environment]::SetEnvironmentVariable("Path", $Value, "Machine")`; `Get-OZOLabMachinePath`'s body is exactly `Return [Environment]::GetEnvironmentVariable("Path", "Machine")`; no `SetEnvironmentVariable` member reference or string naming it appears anywhere else in the script. Contesta's surviving mutants N2 (Set writes User scope), N3 (Get reads Process scope) and N4 (Set body emptied) now fail on a scratch copy; baseline green. The stray-call check was proved on in-memory parsed variants (static, quoted member name, string), not by writing a mutant file. The server time-source tests now mock `Write-Host`, so "The DC now takes its time from ..." no longer leaks into the run output. **154/154** on PowerShell 7 and 5.1, runner exit 0 on both (a scratch copy without `.git` shows 153, the `.clg` test skipped by design). **Verified**.
- Test-file PSScriptAnalyzer findings are Pester-scoping false positives (`PSUseDeclaredVarsMoreThanAssignments`, `PSReviewUnusedParameter`), 22 now against 21 before; the lint standard covers `Builds` only, which still gives just the 2 accepted `ConvertTo-SecureString` findings.

## Contesta's mutants of the Linux suites (2026-12-09; harness not kept)

Official runs, all exit 0: `Invoke-LinuxTests.ps1` 206/206 (AlmaLinux) and
220/220 (Debian); `Invoke-Tests.ps1` 154/154 on 7 and 5.1. **Green and sound;
no coverage that still applies was lost in the move.**

- **AlmaLinux. Killed:** LC1 no `set -e`; LC2 URL header; LC3 GRUB line
  without ip; LC4 password yes; LC5 renamed to an opted-in name; LC6 no chage;
  LC7 IP; LC8 empty passwords; LK1/LK2 header check off / web-server part off;
  LK3 opt-in for all; LK4 empty passwords; LK6 GRUB ip. **Survived:** LK5
  non-shell SSH section (another lab rule looks to cover it; not confirmed).
- **Debian. Killed:** DC2 max; DC3 password yes; DC4 no chage; DC6 URL header;
  DK1 header check; DK2 max ok; DK3 empty passwords; DK4 boot-line URL.
  **Survived:** DC1 no `set -e`; DC5 guided 45 GB.

## DHCP after a cold start (2026-12-19, Linny)

Three cold starts of the v2.1.0 lab (DC and client started together), read-only on the build. Times are seconds after each VM's boot.

- **DHCPServer doesn't fail; it is delayed.** Config as the build intended: `START_TYPE 2 AUTO_START (DELAYED)`, `DelayedAutostart` 1, depends on RpcSs, Tcpip, SamSs, EventLog, EventSystem only; no triggers; `sc.exe qfailure` RESTART 120 s, RESTART 300 s, reset 900 s (exit 0 each). Stopped until ~137-143 s, then Running; System log 1056 (no DNS credentials), 7036 running, 1044 (authorized) within the same second. No 7000-7043 errors, no 1046/1059, no stop afterwards. Earlier boots today show the same ~2 min 15 s gap (19:18:49 to 19:21:04, 19:59:14 to 20:01:29, 20:23:48 to 20:26:05). **Verified**. So every "DHCPServer Stopped after a cold start" note was a check made inside that window. **Inferred** for the earlier sessions (their timings weren't recorded).
- **The client loses the race by seconds.** Client gives up at ~133 s (Dhcp-Client/Admin 1001, error 0x79, "will continue to try"), sits on 169.254.233.68, and retries 5 minutes later: 172.16.1.101 at 20:37:36, exactly 5 min 5 s after the 1001 and ~7 min 18 s after boot, with no help. **Verified**. Why it doesn't keep its unexpired 8-day lease (gateway check) is not checked.
- **Starting DHCPServer as soon as the DC accepts PowerShell Direct (~55 s, the "credential is invalid" phase ends) works:** Running at 61 s, 1044 at once (no 1046), and the client had 172.16.1.101 at 76 s with no 1001 and no renew; `nltest /dsgetdc:contoso.com` found `dc.contoso.com`. **Verified** (one run). That is the evidence for a startup-task fix.
- Microsoft: a delayed auto-start service starts "after other auto-start services are started plus a short delay ... There is no specific time guarantee"; a demand start shortly after boot starts it at once (Learn, `SERVICE_DELAYED_AUTO_START_INFO`). Recovery actions don't apply: the service never fails.
