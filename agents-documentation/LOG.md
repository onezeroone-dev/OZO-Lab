# Session log

Newest first. Use 3–6 lines per session.

## 2026-12-10 (handoff: first install on Hyper-V)

- Agents: the consultant, Linny, Commela.
- First install of both customized ISOs on Hyper-V. AlmaLinux: every check passes, 8 of 8 restarts, with the OS disk not `sda` on 5. Debian: installed; its root checks wait for a password. Debian's installer had LUN 0 as `sdc` on 3 of 11 starts.
- The human approved locking root's password when a key is installed (not started), accepted four published risks (D23) and replaced `Media/Hyper-V-Manager-04.png`.

## 2026-12-10 (Linny: the OS disk is found by its SCSI address)

- The first AlmaLinux install on Hyper-V was refused on 1 of 2 starts: LUN 0 was `sdc`. Both guards now choose the one disk at LUN 0 (D24). New self-test cases: AlmaLinux `n17`-`n20`, `g51`-`g62`; Debian `d63`-`d73`; `d20`, `d21` and `p14` (a guard that reads `sdb` by name) removed.
- Nested guests in the WSL distro Debian (which now has QEMU and OVMF), the OS disk at LUN 0 of a second controller and two data disks on the first, so it came up as `sdc` at `1:0:0:0`: both installs chose `sdc`; the data disks' images stayed at 0 bytes, and each installed system booted and answered on SSH. Refused as meant, with all images at 0 bytes: two disks at LUN 0 (AlmaLinux); a 10 GiB LUN 0 beside a 40 GiB LUN 1 (Debian). One Debian install first stopped at "Select and install software": a package download was reset; a second try passed.
- The checks now stop at the first case that times out, because each would wait 10 seconds.
- Not run by Contesta yet.

## 2026-12-10 (handoff)

- Agents: the consultant, Contesta, Commela, PaulBlart.
- The human's answers built, audited and documented (entries below). PaulBlart also checked SECURITY.md. New questions are in the global STATUS.md.

## 2026-12-10 (Commela: documentation pass)

- Agents: Commela. Comments and prose only.
- README: both labs introduced; "The Linux installer files" rewritten from D16, D18, D19, D22 (start, disks, first login, PaulBlart's F6 sentence); the customizer's current name; exit code 2; the test section split up. With a key, `ssh -t` changes the expired password (D19 and both headers agree; the old README text predated D19).
- Installer headers: the customizer builds the ISOs now; Secure Boot off in both. Both `run-tests.sh` headers: the lab-only checks split into bullets.
- "Installing the VMs" is now "Installing the Windows VMs"; nothing linked to it.
- Static 220/220 on 7 and 5.1; Linux 269 + 285; all exit 0 (not a Contesta run).

## 2026-12-10 (Contesta: the last five cases; green and sound)

- Agents: the consultant (`l17`'s new maximum of 2500), Contesta (run and audit). Static 220/220 on 7 and 5.1; Linux 269 + 285; all exit 0.
- **Mutants killed, `wsl` stand-in (2 tests):** W01 no alias; W02 alias to the real `wsl.exe`; W03 function renamed; W05 `--list` not recognised. W07, the runner calling `wsl`: 33/33 pass without starting the real WSL, as meant.
- **Killed, Share root permissions:** D01 section emptied; D02 other root; D03 second root; D04 other group; D05 second group; D06 no groups; D07 second entry; D08 section renamed; D09, D10 `DFSNRoots`, `Identities` misspelled. D11, an unknown extra property, survived: fine.
- **Killed by `g50` (`kscheck.py`):** G01 (X24) a guard with no loop counts as ended; G02 it's run unchanged; G03 check only if there's a loop; G04 check removed; G05 only a timeout counts. G06, G07 (an `until` loop with an `exit 1` accepted) survived: fine, the check is only stricter than it must be.
- **Killed by `l17` (`pscheck.py`):** P01 (L16) maximum read as none, which the old `l17` passed; P02 growth ignored; P03 priority used; P04 `min` for `max`; P07 growth replaces the rest; P08 left out; P09 added to the minimum; P11 average; P12 never grows; P13 group is its minimums. P05, P06, P10 survived: equivalent for any sensible recipe.

## 2026-12-10 (the whole session: review, fixes, nested installs, audits)

- Agents: the consultant, PaulBlart, Linny, Pshelly, Contesta.
- PaulBlart on D18 and D19: nothing critical or high. F1, F4 and F5 fixed (D22); F6 is a README sentence (STATUS step 2). F2, F3 and I4 concern the mail relay: the Debian hands-off plan in OZO-Lab-Customize-ISOs.
- During Contesta's first audit a mutation script overwrote a file in the installed Pester module; repaired and checked (claude/knowledge/powershell-pitfalls.md).

## 2026-12-10 (Contesta's re-run and audit: green and sound)

- Agents: Contesta (audit), Linny (two cases). No installer file changed. Her run: static 217, Linux 268 + 284, exit 0.
- **Earlier mutants, all killed:** A01-A03, A06-A10, A16, A16b, A23, A32, B01, B02, B04, B05, B07, B08, B08b, B09, B09b, B14, B15, B15b, B23, B24, S08, S08b.
- **New, killed:** A40 `exit 0` after the loop; A41 no `exit 1`; A45 sleep backgrounded; A46 break when tail ends; A50 Python `%pre` first; B42 break when tail ends; B44 other owner name; B46 `include_command`; B47 empty `early_command`; B51-B56 layout values; X01-X03, X05, X06, X21-X23, X25-X29 wait-stub checkers gutted; L01-L03, L06-L15 `check_layout_fits` gutted; R04-R06, R08-R19 runner; S08d, S08g, S08h.
- **Survived, fine:** A42-A44, A47-A49, B40, B41, B45, B50, L04, L05, R01-R03, R07 (waits over 20 good sleeps; contrived or equivalent).
- **Survived, now killed:** L16 (Debian `l17`), X24 (AlmaLinux `g50`); Linux 269 + 285, the new cases run alone. S08i (`ADDFSNRootPermissions` emptied), killed by Pshelly, whose runner stand-in now covers `wsl` too; static 220/220 on 7 and 5.1.

## 2026-12-10 (PS-2: the Debian layout fits its minimum disk)

- Agents: Linny. No installer file changed.
- `pscheck.py` (`check_layout_fits`): the recipe's minimum sizes fit the header's minimum disk, and `guided_size` (or its percentage) fits the volume group on it. Checked against partman-auto 177 and partman-auto-lvm 103's source: a recipe too large for the disk is skipped without a question, so d-i uses one of its own.
- Nine failing cases (`l08`-`l16`; all fail on the old check) and one that must pass (`p21`); Debian 274 to 284. Run: the `l` cases, `p15`-`p21` and the baseline, not the full suite. AlmaLinux already has this check (`g11`).

## 2026-12-10 (small PowerShell items)

- Agents: Pshelly. No build file changed.
- Tests, 165 to 217: permissions go only to groups the configuration defines (S08, S08b); the stray-write check also finds `setx` and the `Session Manager` key; `Invoke-LinuxTests.ps1` has tests (`OZO-Lab.LinuxRunner.Tests.ps1`, no WSL) and needs each suite's last line to be its passing `SUMMARY`, else exit 2.
- Each fails on the old runner (14 of 31) or on mutants of a copy (an undefined group in each of three sections, which the old tests passed; runner without `^`, with 0 files, exit 1, output dropped, `-u nobody`, no `Max`, no NUL strip, first line; a stray `setx` and registry write in each build script).
- Static 217/217 on 7 and 5.1; Linux 268 + 274, exit 0.

## 2026-12-10 (Contesta's audit of D18-D22's tests, second half)

- Agents: Linny. No installer file changed.
- **Mutants that survived, now killed** (22 new cases; run against the old checks in a copy, all 22 fail): the reason line, A08, A09, B05 (`g43`-`g47`, `d57`-`d60`); exact SMBIOS strings, A06, B04 (`g48`, `d61`) and A07 (`g49`, `d62`); Debian's `ssh-keygen` outside `chroot /target`, B15, B15b (Debian `key13`, `key14`); the fingerprint log, A23 (AlmaLinux `key12`-`key15`) and B14 (Debian `key15`, `key16`).
- **The stale `/tmp/tmp*-ks.cfg` files:** `ksvalidator` left one per run (confirmed). The suite now points its `TMPDIR` at the work folder (`x08`), and the AlmaLinux WSL's old ones are deleted, except 22 copies of other projects' kickstarts.
- Linux suites 268 + 274, exit 0; static 165/165 on 7 and 5.1.

## 2026-12-10 (Contesta's audit of D18-D22's tests, first half fixed)

- Agents: Contesta (audit), Linny.
- **Must fix:** the suites' good `sleep` killed the guard at once, so waits that end passed. It now succeeds 20 times first. New `exit 1` after AlmaLinux's wait, checked.
- **Mutants that survived, now killed** (run in copies; baselines pass): wait ends after a good sleep, A01/B01 (`g38`, `d51`), A02/B02 and A03 (same checks); wait of 9 rounds, A32/B24 (`g39`, `d52`); a command before `chage`, A16 and A16b (`t38`, and `t39` for an earlier `%post`); a partman answer not taken back, B07, B08, B08b, B23 (`d53`, `d54`; new list `HARMLESS_PARTMAN`); `preseed/early_command`, B09, B09b (`d55`, `d56`); a second `%pre` or a `%pre-install`, A10 (`g41`, `g42`). `g40`: no `exit 1`.
- Linux suites 256 + 264; static 165/165 on 7 and 5.1. No installs: the AlmaLinux `exit 1` is untried in a guest (reached only if the wait ends).

## 2026-12-10 (nested installs of D22)

- Agents: Linny.
- D22 proved in nested UEFI guests on `ozo-lab-alma10`, both files byte for byte as in the working tree: full installs with a throwaway key, refused guards with their waits killed, and late failures (Debian: a damaged key; AlmaLinux: a copy with `false` in `%post`). No defects; no code changed, so no suite run.
- Corrected in the notes: a seen `device_remove_lvm=false` is never asked again (D22 said it would be); safe.
- Not covered: Hyper-V, Secure Boot, the ISOs' own menus.

## 2026-12-10 (PaulBlart's findings in the Linux installers)

- Agents: PaulBlart (review), Linny.
- D22: F1, F4 and F5 fixed in both installer files, each with tests that fail on the old files. The library's errexit rule copied to the AlmaLinux suite, whose AlmaLinux 10 guest fixture gained the library's `set -euo pipefail`.
- Linux suites 249 + 258; static 165/165 on 7 and 5.1. No installs: nested ones are a separate job.

## 2026-12-10 (pins)

- Agents: the consultant, Pshelly.
- D21: every pin raised; both AD scripts' Gallery packages checked (signatures valid, signer on the allow-list). New static test: each module a pinned script requires is pinned high enough. 165/165 on 7 and 5.1. Mutants, all killed: old OZOAD, missing OZOFiles, script pin raised alone.

## 2026-12-09 (Linux guards and the ISO's SSH key)

- Agents: Linny.
- D18 and D19 built in both installer files, with tests (236 + 247, exit 0) and nested-guest installs and refusals; static suite 154/154 on 7.
- The customizer's side (menus, boot lines, archive) is in OZO-Lab-Customize-ISOs' linux-isos plan, step 3.

## 2026-12-09 (Windows build folders renamed)

- Agents: the consultant.
- The human renamed `Builds/Client` and `Builds/Server` to `Builds/Windows Client` and `Builds/Windows Server`. 154/154 on 7 and 5.1 (run by the consultant).

## 2026-12-09 (Linux installers move here)

- Agents: the consultant, Linny, Pshelly, Commela, PaulBlart, Contesta.
- The lab kickstart, preseed and their suites moved in (D16), with the Debian swap fix. Pshelly fixed `Invoke-LinuxTests.ps1`'s exit codes. PaulBlart: no secrets.
- Contesta: green and sound (206 + 220 Linux, 154 static on 7 and 5.1); nothing applicable lost in the move.

## 2026-12-08 (round finished: green and sound)

- Agents: consultant, Pshelly, Contesta
- Contesta's rerun at 148: green and sound; all of her mutants killed (M1-M30 incl. M13 red, not hung; new N1, N5-N7). Gap: Path-wrapper bodies (N2 User scope, N3 Process scope, N4 empty Set) survived.
- Pshelly added an AST test pinning both wrapper bodies and "no other SetEnvironmentVariable", and mocked `Write-Host` in "Server time source": 154/154. Contesta's quick rerun: green and sound, N2-N4 killed; "no other writes" proven in memory with `Parser::ParseInput` (a file mutant was refused by the auto-mode classifier).
- Harness and mutant files: scratchpad only (`mutate.ps1`, `mutants.psd1`, `mutants2.psd1`, `mutants3.psd1`, `mutants-n2n4.psd1`); not durable.

## 2026-12-08 (Contesta audit D13-D15, gaps filled, docs pass)

- Agents: consultant, Contesta, Pshelly, Commela
- Contesta: 114/114 but partly hollow (9/31 mutants survived, one hang). Pshelly added 34 tests and the `Get-/Set-OZOLabMachinePath` wrappers: 148/148, all 16 mutants killed.
- Commela's docs pass (D13 header, README pins/restart/D12/D14, CHANGELOG, Acknowledgements). The human chose "about three minutes" for the D15 restart message; Pshelly made it (message, `.DESCRIPTION`, test, README quote; 148/148). Contesta's rerun is next.

## 2026-12-08 (build test: DC name, Gallery pins, DFS, client restart)

- Agents: consultant, Pshelly, Linny, Contesta
- Real AD builds: the DC came up misnamed (D12), stage 2 hit DHCP by name (D11), `Install-Script` pulled OZOLogger 1.2.0 and PowerShellGet refused it (D13; OZOLogger pinned to 1.2.0), and `New-DfsnRoot` failed right after promotion (Linny diagnosed, created the root by hand; D14 retry). D15 adds a final client restart. The DC finished: both markers, DFS root Online, NTP source; the client joined at once. 114/114; Contesta audited through D12 (green and sound, gaps filled).

## 2026-12-08 (DFS root wait and client final restart)

- Agents: consultant, Pshelly (from Linny's DFS diagnosis)
- D14: `Wait-OZOLabDfsnRoot` in the DC's stage 2. D15: one-shot final restart on a joined client; README updated.
- Tests: 5 new and 1 case added; 11 fail on the old scripts; 114/114 on PowerShell 7 and 5.1, exit 0. Not yet run in a build.

## 2026-12-08 (OZOLogger pin 1.2.0)

- Agents: consultant, Pshelly
- Human's decision: OZOLogger pinned to 1.2.0 in both oobeSystem scripts and the README. Rechecked: 1.2.0 `.psd1` NotSigned (no signature block), `.psm1` Valid Sectigo. All pins revisited before v2.0.0.

## 2026-12-08 (build test: OZOLogger 1.2.0 broke stage 1)

- Agents: consultant, Pshelly
- `Install-Script` pulled the new OZOLogger 1.2.0 as an unversioned dependency of the pinned OZO scripts; the publisher check refused it. Pinned scripts now installed by `Install-OZOLabGalleryScript` without dependency resolution (D13). 10 new or changed tests fail on the old scripts; 108/108 on 7 and 5.1.

## 2026-12-07 (Contesta's audit gaps)

- Agents: Pshelly
- Tests only: behavioural `Wait-OZOLabDhcpServer` deadline test (stubbed clock passes the deadline; asserts the throw); D12 guard test now requires the guard as the third statement, right after Step-OZOLabAttempt and Register-OZOLabTask, before Set-ItemProperty, reg add and Set-ExecutionPolicy. Guard was already there; no script change. Each test kills its mutant. 99/99 on 7 and 5.1.

## 2026-12-07 (build test: DC misnamed)

- Agents: consultant, Pshelly
- Real cause of the stage 2 failure: DC named `WIN-8K4D8B9QU4A` (offlineServicing `ComputerName` ignored by build 26100.1742 media). `ComputerName` moved to specialize, stage 1 refuses a wrong name, DHCP cmdlets run locally (D12, D11 corrected). 3 tests; 98/98 on 7 and 5.1.

## 2026-12-07 (build test: DHCP wait fix)

- Agents: consultant, Pshelly
- The first build test failed on the DC in stage 2: `Set-DhcpServerv4DnsSetting` couldn't reach the DHCP server (RPC unavailable). Added `Wait-OZOLabDhcpServer` and a restart after authorization (D11); 3 static tests, 95/95 on 7 and 5.1.
- Added `.gitattributes` (`* text=auto eol=crlf`) and renormalized, in its own commit. KNOWLEDGE M2 item (3) verified in the build.

## 2026-12-05 (OZO Lab rework, phase 2 step 4: Contesta's audit)

- Agents: consultant, Contesta, Pshelly, Commela
- Contesta audited the static suite: the `.clg` test passed vacuously outside git, and one test pinned a comment. Pshelly fixed both (skip unless the repo root is its own git top level; a comma-decimal behaviour test), added count > 0 guards and a skip warning in the runner.
- Commela: exit-code, `-Output Detailed`, skip-warning and Pester `-Force` lines in the README. Contesta's final official run: green and sound, 92/92 on 7 and 5.1.
- The human chose a build test from the local `development` branches before any release, with `C:\ozo-lab` hand-filled from a local `git archive` of OZO-Lab (global OVERVIEW.md, "Build test before release").

## 2026-12-05 (OZO Lab rework, phase 2 step 4)

- Agents: consultant, Pshelly, Commela, Dinny, Lawra, PaulBlart
- Pshelly: the time-source write only warns; a non-numeric attempt counter stops the retries. PaulBlart closed L8 and reviewed SECURITY.md. Static suite 92/92 on both editions.
- Commela wrote the README, CHANGELOG and comments; Lawra the licence and terms wording and SECURITY.md; the sample contact is now Avery Example (D10).
- Dinny redrew the architecture diagram as `ozo-lab-architecture` (D9). The onboarding plan was marked superseded and renamed. Write-up links now use the renamed `ozo-lab-part-*` posts.

## 2026-12-05 (OZO Lab rework, phase 2 step 3b and reviews)

- Agents: consultant, Pshelly, Dinny, Linny, PaulBlart
- Pshelly: client gate, fallback join, restart message, first-logon policies, DC time source, `Remove-OZOLabUnpinnedModule`, Linny's six M2 items; then fixes from the Dinny, Linny and PaulBlart reviews. Static suite 86/86 on both editions.
- The human reverted the fixed client name so any number of clients can be built (D7) and turned on GitHub immutable releases (D8).

## 2026-12-05 (OZO Lab rework, phase 2 step 2)

- Agents: consultant, Linny
- Linny made the server build fixes, M2 pins and signature gate, the `.clg` removal and `cpi:offlineImage` paths, the README security warning (M3), and a static suite (45/45 on 7.6.10 and 5.1; 23 failures against the old code).
- The consultant pinned OZO 1.8.0 in both VM builds once the human published it. The human accepted 3 retries per stage and the server/client signature behaviour (D2, D3), and chose v2.0.0 for the next release (D6).
- Nothing has run in a VM; the AD lab will be rebuilt from scratch once every repo is ready.

## 2026-12-05 (OZO Lab rework, phase 1)

- Agents: consultant, Linny, Dinny, Commela, Lawra, Contesta
- The human decided the OZO Lab rework (merges, "OZO Lab" naming, frozen old Gallery names, OZO-AD-Lab renamed OZO-Lab at release); see `~/Git/Orchestrator/claude/global-projects/ozo-lab/OVERVIEW.md`.
- Read-only phase 1 reviews of this repo; findings in `~/Git/Orchestrator/claude/global-projects/ozo-lab/REWORK-PHASE1-REVIEW.md`. Nothing in the repo changed.
- STATUS.md rewritten for the rework.

## 2026-12-04

- Agents: consultant, Pshelly
- Onboarded the repo: read the README, CHANGELOG, answer files (secrets redacted), build scripts and configuration JSON; ran PSScriptAnalyzer and parser baselines (3 Errors in the server first-boot script).
- Created `agents-documentation/` and the onboarding plan; recorded the build flow and early findings (plain-text lab credentials, no error handling, DHCP race fix pending) in KNOWLEDGE.md.
- No code, answer files or project docs changed; lab VMs not touched. No test suite exists (critical).
