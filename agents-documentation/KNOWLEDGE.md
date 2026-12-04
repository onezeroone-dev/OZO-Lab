# Knowledge

Labels: **Verified** (observed or tested, with evidence) · **Inferred**
(reasoned, not tested) · **Hypothesis** (to be tested)

Never copy a lab password into these files; the source of truth is the write-up's Architecture page (see `~/Git/Orchestrator/claude/labs/ozo-ad-lab.md`, "Credentials").

## Environment and commands

- **No automated test suite exists.** No `tests/` folder and no Pester file. **Verified** (2026-12-04, repo listing).
- Lint: `Invoke-ScriptAnalyzer -Path .\Builds -Recurse`. On 2026-12-04: 3 Errors, all in `Builds/Server/OZO AD Lab/oobesystem-synchronous.ps1`: `PSAvoidUsingConvertToSecureStringWithPlainText` x1 (the DSRM password) and `PSAvoidUsingComputerNameHardcoded` x2 (`dc.contoso.com` in DHCP cmdlets). The other three scripts were clean. **Verified** (PSScriptAnalyzer 1.25.0, PowerShell 7.6.10).
- All four build scripts parse without errors. **Verified** (2026-12-04, PowerShell parser).
- `ozo-ad-lab-configuration.json` parses with `ConvertFrom-Json`: 43 OUs, 88 groups, 21 users, 40 OU delegations, 24 GPOs, 8 GPO permission sets, 1 contact. **Verified** (2026-12-04).
- The build scripts run inside the VMs during Windows setup; testing them for real means rebuilding the lab, which only the human does (lab notes, "Expiry and rebuild"). **Verified** (lab notes).

## Architecture and key facts

- Build flow (both VMs): `Autounattend.xml` windowsPE installs the single-edition image; specialize runs `robocopy "D:\OZO AD Lab" "C:\ProgramData\OZO AD Lab"` then `specialize-synchronous.ps1`; oobeSystem autologs on as Administrator and runs `oobesystem-synchronous.ps1`. Transcripts go to `C:\ProgramData\OZO AD Lab\*.log`. **Verified** (answer files).
- Server specialize: static IP 172.16.1.2/24, gateway 172.16.1.1, DNS 1.1.1.1, suffix `contoso.com`; installs AD DS, DHCP, DFS Replication, FSRM and RSAT. **Verified**.
- Server oobeSystem, first boot (detected by the transcript file not existing): enables RDP with NLA, sets execution policy RemoteSigned, installs DSACL, ImportExcel, NTFSSecurity, OZO, OZOAD, OZOLogger and three OZO scripts from the PowerShell Gallery (unpinned versions), runs `ozo-windows-event-log-provider-setup`, runs `Install-ADDSForest` (`contoso.com`, `CONTOSO`, mode 7), registers an at-logon scheduled task to rerun itself, restarts. Second boot: reverse lookup zone, DHCP authorisation and scope (172.16.1.11-254 effective, gateway .1, DNS .2), moves default users and groups out of `CN=Users` into new OUs, creates `C:\Share` with NTFS permissions and a DomainV2 DFS root `\\contoso.com\Share`, removes the task, restarts. **Verified** (reading).
- Server autologon count is 2 (first and second boot); client is 1. **Verified** (answer files).
- Client: specialize enables the local Administrator; the answer file joins `contoso.com` during setup (`UnattendedJoin`); oobeSystem enables RDP and installs OZO, OZOLogger and the event log provider. **Verified**.
- Both answer files disable the Windows Firewall Domain profile. **Verified**.
- No build script in this repo applies `ozo-ad-lab-configuration.json`, and nothing in the Orchestrator workspace references it. **Verified** (grep 2026-12-04). How it's applied is an open question. **Hypothesis**: by `ozo-ad-manage-directory-objects` and `ozo-ad-manage-delegations`, run by hand per the write-up.
- `.gitignore` excludes ISOs, WIMs and the extracted ISO contents the Customize-ISOs step copies into `Builds/*`. **Verified**.

## Pitfalls and fixes

- **Plain-text lab credentials in the repo:** the DSRM password is a literal in `Builds/Server/OZO AD Lab/oobesystem-synchronous.ps1` line 36; the client answer file's `UnattendedJoin` credential is plain text (line 118) and is the same string; every user in the configuration JSON has a plain-text `Password`; the Administrator passwords in both answer files use `PlainText false`, which is only Base64 encoding, not encryption. **Verified** (reading; values deliberately not recorded here). Appears intentional for a public teaching lab whose write-up publishes the credentials; risk acceptance belongs to the human.
- **No error handling in the build scripts:** no `Try`/`-ErrorAction Stop`; a failed step is visible only in the transcript, and the second-boot script removes its scheduled task and restarts even if earlier steps failed. **Verified** (reading).
- **First/second boot detection** relies on whether the transcript log exists; deleting or failing to create it reruns the forest install path. **Inferred**.
- **DHCP cold-start race** (DHCP refuses to serve until AD confirms authorisation) is documented in the lab notes, with "a permanent fix belongs in the OZO-AD-Lab build". **Verified** there (2026-12-03).
- The second-boot `Get-ADObject -Filter *` plus `Where-Object { $_.ObjectClass.ToLower() -eq ... }` would read better and filter left as `-Filter "ObjectClass -eq 'group'"`. **Verified** (reading); a nit.

## Developed expertise

- None yet beyond the observations above.

## Hypotheses to test

- The lab notes count 25 users and 44 OUs in the live directory, while the JSON has 21 users and 43 OUs; the difference is probably built-in accounts and the OUs the build script creates. **Hypothesis**: reconcile during M1 (read-only queries in the lab, only if it's already running).
