# Status: resume here

Last handoff: 2026-12-10

The lab's answer files, kickstart and preseed for the OZO Lab rework
(decisions, release order and cross-repo next steps:
`~/Git/Orchestrator/claude/global-projects/ozo-lab/`). Renamed from
`OZO-AD-Lab` on 2026-12-05; never create a new repo with that name. Everything
inside the AD VMs keeps "AD". Next release **v2.0.0** (D6), immutable (D8).

- **2026-12-10 (D22; Linny):** PaulBlart's F1, F4 and F5 fixed in both Linux
  installer files, and proved in nested guests (LOG.md). Not on Hyper-V.
- **2026-12-10:** every pin raised to the newest versions (D21), and the lab
  configuration's delegations and passwords corrected (D20).
- **2026-12-09 (D16, D18, D19; Linny):** the Linux installer files are here.
  They refuse anything but a Hyper-V VM and add the ISO's SSH public key for
  root. Tried in nested guests, **not on Hyper-V**. `ozo-lab-customize-isos`
  builds their ISOs.
- **Build test, 2026-12-07/08:** a full AD lab built, each failure fixed
  (D11-D15 in [DECISIONS.md](DECISIONS.md)).

**Tests:** static `pwsh -NoProfile -File .\Tests\Invoke-Tests.ps1` and the 5.1
equivalent, 220/220; Linux `pwsh Tests/Invoke-LinuxTests.ps1`, 269 + 285. Contesta's run,
2026-12-10: all green, and the tests sound (static 217, Linux 268 + 284; the
last case of each Linux suite, `g50` and `l17`, came after it and passed on its own, as did three of the static tests).

## Blocker

None.

## Next steps

1. **Contesta, small:** the five cases added after the last audit (`g50`,
   `l17`, three static). `l17` can't tell a maximum of 5000 from "no maximum";
   a maximum of 2500 (expect 35538 MB) would catch both (Linny).
2. The reviews, fixes and nested installs of 2026-12-10 are done (D22,
   LOG.md). Nothing is left to code here that's known.
3. **Commela:** README, "The Linux installer files" ("Disks" and "First login"
   predate D18 and D19, and "First login" lacks `-PublicKeyPath`); the
   customizer's old name `ozo-ad-lab-customize-isos` (steps table, Release
   contents, evaluation terms); both installer files' comments, and both
   `run-tests.sh` headers; the exit-code table's code 2 ("or ended before
   saying that its checks passed"); one new sentence (PaulBlart's F6): after a
   suspected compromise, delete the VM **and all its disks**, because a
   reinstall keeps the data disks.
4. **Next lab rebuild** (the human): read "exists after N tries" in the DC
   transcript (D14); check the client's final restart about 2 minutes after
   its first, that the task removed itself, and autologon (D15).
5. **Lawra, before release:** the README's CDDL sentence, and Linux names
   missing from its Trademarks list.
6. **The human:** take `Media/ozo-lab-files.jpg` (WRITEUP-JOURNAL.md).
7. **Release** (global STATUS): CHANGELOG dates, `merge-release`, v2.0.0; its
   SHA then goes into Implement-Prerequisites (step 2a).

## Done but unverified

- The raised pins and the corrected configuration in a real build.
- D14 and D15 in a real build; D13's nupkg path on the client.
- M3 (lab VMs reach the LAN through WinNAT) is **Inferred**; test in
  `~/Git/Orchestrator/claude/labs/ozo-linux-lab.md`.

## Open questions

- None. Not scheduled (Linny, outside scope): firewall off on both VMs
  (documented in SECURITY.md); DomainMode/ForestMode 7; `krbtgt` and
  Administrator moved out of `CN=Users`; `Remove-NTFSAccess` may have no
  effect; `netsh dhcp add securitygroups` runs twice.
