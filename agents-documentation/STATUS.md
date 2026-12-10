# Status: resume here

Last handoff: 2026-12-10

The lab's answer files, kickstart and preseed for the OZO Lab rework
(decisions, release order and cross-repo next steps:
`~/Git/Orchestrator/claude/global-projects/ozo-lab/`). Renamed from
`OZO-AD-Lab` on 2026-12-05; never create a new repo with that name. Everything
inside the AD VMs keeps "AD". Next release **v2.0.0** (D6), immutable (D8).

- **2026-12-10 (D24; Linny):** both Linux installer files find the OS disk by
  its SCSI address (LUN 0), because Hyper-V doesn't always call it `sda`.
  Proved in nested guests; **not yet on Hyper-V** (rebuild both ISOs first).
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
equivalent, 220/220; Linux `pwsh Tests/Invoke-LinuxTests.ps1`, 285 + 293.
Linny's run, 2026-12-10: all exit 0. Contesta hasn't audited D24's cases; her last
run (269 + 285) was green and sound.

## Blocker

None.

## Next steps

0. **Root's password (Linny; the human approved it):** with a key in the ISO,
   lock it and don't expire it; without one, as today. Not started; the job
   is [plans/ozo-lab-root-password-plan-1.md](plans/ozo-lab-root-password-plan-1.md).
1. **PaulBlart and Contesta:** D24 (the disk guard) and step 0. Then rebuild the
   ISOs and install them again on Hyper-V.
2. **Next lab rebuild** (the human): read "exists after N tries" in the DC
   transcript (D14); check the client's final restart about 2 minutes after
   its first, that the task removed itself, and autologon (D15).
3. **Lawra, before release:** the README's CDDL sentence, Linux names missing
   from its Trademarks list, and whether the Linux ISOs need a hand-over note
   beside the README's Windows one.
4. **The human:** take `Media/ozo-lab-files.jpg` (WRITEUP-JOURNAL.md).
5. **Release** (global STATUS): CHANGELOG dates, `merge-release`, v2.0.0; its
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
