# Status: resume here

Last handoff: 2026-12-10

**New 2026-12-10 (D20):** the lab configuration's delegations and passwords
(static tests now 163/163 on 7 and 5.1; Contesta hasn't audited the 9 new
ones). **Next:** raise the pins (the global `PINS.md`; confirmed).

**New 2026-12-09:** the Windows build folders are `Builds/Windows Client` and
`Builds/Windows Server` (the human; 154/154 on 7 and 5.1).

**New 2026-12-09 (D18, D19; Linny):** the Linux installer
files refuse anything but a Hyper-V VM, with a plain message, and add the ISO's
SSH public key for root. Tests: 236 + 247, exit 0; tried in nested guests.
**Not audited by Contesta; not tried on Hyper-V.**

**New 2026-12-09 (D16):** the Linux lab's kickstart and preseed are in
`Builds/AlmaLinux` and `Builds/Debian`, not usable until
OZO-Lab-Customize-ISOs can build their ISOs. Tests: `pwsh
Tests/Invoke-LinuxTests.ps1` (206 + 220). **Contesta: green and sound.**

Part of the OZO Lab rework (decisions and release order:
`~/Git/Orchestrator/claude/global-projects/ozo-lab/OVERVIEW.md`; cross-repo
next steps: that folder's `STATUS.md`). Renamed from `OZO-AD-Lab` on
2026-12-05; never create a new repo called `OZO-AD-Lab`. Everything inside
the AD VMs keeps "AD" (the `OZO AD Lab` folders and task names). Next
release **v2.0.0** (D6), immutable releases on (D8).

**Build test, 2026-12-07/08:** the first real AD builds since phase 2. Each
failure was fixed here (details in [DECISIONS.md](DECISIONS.md) and
[KNOWLEDGE.md](KNOWLEDGE.md)):
- **D12:** the DC came up as `WIN-…`: build 26100.1742 ignored
  `ComputerName` in the offlineServicing pass. Now in specialize, plus a
  stage 1 guard that refuses to promote unless the name is `dc`.
  **Verified** in the second build (`hostname` = `dc`).
- **D11:** stage 2 waits for the DHCP server; DHCP cmdlets run locally.
  **Verified**: DHCP authorized, scope .101-.254.
- **D13:** `Install-Script` pulled the newest OZOLogger (1.2.0, published
  2026-12-08) over pinned 1.1.0 and PowerShellGet refused it (publisher
  check across the SSL.com → Sectigo certificate change). Pinned scripts
  now come from their exact nupkg with signer checks; OZOLogger is pinned
  to 1.2.0. **Verified** on the DC with the patched script (1.1.0 pin).
- **D14:** `New-DfsnRoot` failed ("One or more parameter values … invalid")
  for several minutes after promotion; Linny proved the config fine and
  created the root by hand. Now a restart-and-retry wait. Not yet run.
- **D15:** the client gets one final restart after a successful join (the
  human's request). Not yet run.
- Verified on the finished DC: both stage markers, `\\contoso.com\Share`
  Online, time source `0.pool.ntp.org`, task removed. Client joined by the
  unattended join within seconds of first logon.

**Tests (static):** `pwsh -NoProfile -File .\Tests\Invoke-Tests.ps1` and the
5.1 equivalent: 154/154. **Contesta (2026-12-08): green and sound**:
every mutant from both her audits killed, including the machine-Path
wrapper bodies (static AST test).

## Blocker

None.

## Next steps

1. **Contesta's audit (2026-12-08, HEAD ecc86bf):** 114/114 on 7 and 5.1,
   PSSA as accepted. **Green but partly hollow:** 9 of 31 mutants survived,
   mostly around D13's signer gate, and a never-give-up D14 loop hangs the
   suite. Pshelly writes her 12 test findings (signer-gate behaviour tests,
   nupkg id check, already-installed shortcut, server/client pin agreement,
   runaway guards, D14 early return and SYSVOL wait, D15 registration
   failure and join state); then Contesta reruns. **Pshelly done**
   (new `Get-/Set-OZOLabMachinePath` wrappers so no test can write the
   real machine Path; a static test pins their bodies). **Contesta:
   green and sound, 154/154.** Optional (Pshelly): extend the stray-write
   check to `setx /M` and the `Session Manager\Environment` registry key.
2. **Commela done (2026-12-08):** comments, D13 header, README (step 6
   timing, restart message, pinned-software signatures, D12/D14 notes),
   CHANGELOG, Acknowledgements; 148/148 after.
3. **Pin review before v2.0.0** (the human): every module and script pin in
   both oobeSystem scripts and the README pin table, once the modules are
   brought to the new standard in a separate session.
4. **Next lab rebuild** (the human; refresh `C:\ozo-lab` from this branch
   first): read "exists after N tries" in the DC transcript (D14); check
   the client's final restart about 2 minutes after its first restart, that
   the task removed itself, and whether autologon still happens (D15).
5. **The human:** take `Media/ozo-lab-files.jpg` (WRITEUP-JOURNAL.md).
6. **Release** (global STATUS): CHANGELOG dates, `merge-release`, tag
   v2.0.0; its SHA then goes into Implement-Prerequisites (step 2a).

7. **Linux suites, follow-ups (2026-12-09, Contesta):** copy the library's
   errexit rule to `Tests/Linux/AlmaLinux/kscheck.py` (Linny); give
   `Invoke-LinuxTests.ps1` tests, and require the suite's `SUMMARY: all checks
   passed` line (Pshelly); the library follow-ups PS-1 and PS-2 apply
   to the Debian lab file too.
8. **Contesta: audit D18 and D19's test cases** (`g14`-`g33`, `d26`-`d41`,
   `key01`-`key11`). **PaulBlart: review both blocks** (he wrote P1).
   **Commela: README, "The Linux installer files"** ("Disks" and "First login"
   predate D18 and D19), and both installer files' comments.
9. **Lawra, before release:** the README's CDDL sentence, and Linux names
   missing from its Trademarks list.

## Done but unverified

- D14 and D15 in a real build; D13's nupkg path on the client.
- M3 (lab VMs reach the LAN through WinNAT) is **Inferred**; test in
  `~/Git/Orchestrator/claude/labs/ozo-linux-lab.md`.

## Open questions

- None for the human. Not scheduled (Linny, outside scope): firewall off on
  both VMs (documented in SECURITY.md); DomainMode/ForestMode 7; `krbtgt`
  and Administrator moved out of `CN=Users`; `Remove-NTFSAccess` may have
  no effect; `netsh dhcp add securitygroups` runs twice.
