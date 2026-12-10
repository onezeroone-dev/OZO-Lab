# Session log

Newest first. Use 3–6 lines per session.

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
