# Status: resume here

Last handoff: 2026-12-12

The lab's answer files, kickstart and preseed for the OZO Lab rework
(decisions, release order and cross-repo next steps:
`~/Git/Orchestrator/claude/global-projects/ozo-lab/`). Renamed from
`OZO-AD-Lab` on 2026-12-05; never create a new repo with that name. Everything
inside the AD VMs keeps "AD". Next release **v2.0.0** (D6), immutable (D8).

- **2026-12-12, the real twins:** the human reinstalled both Linux lab VMs
  (`OZO Linux Lab AlmaLinux` and `Debian`, existing VMs) from ISOs built with
  this repo's final files of that day. Every check passed (global
  `FIRST-INSTALL.md`, round 4): D25, D24 (the installers named LUN 0 `sdb`
  and `sdc`; the guard chose it), Debian's new swap layout, and the new disk
  log line (where: KNOWLEDGE-ALMALINUX.md and KNOWLEDGE-DEBIAN.md). Their
  checkpoints are deleted and disabled (the human, 2026-12-12).
- **2026-12-12 (Linny, Commela):** stricter settle check, `key32`/`key33`,
  both guards log the disk they chose; comments and docs pass; the README
  warns never to attach a data disk at SCSI LUN 0 (D24, accepted risk).
- **2026-12-12 (D25):** with the ISO's key, root's password becomes `!` and
  its expiry is lifted. **2026-12-10 (D24):** the OS disk is found by LUN 0.

**Tests:** static `pwsh -NoProfile -File .\Tests\Invoke-Tests.ps1` and the 5.1
equivalent, 220/220; Linux `pwsh -NoProfile -File ./Tests/Invoke-LinuxTests.ps1`,
316 + 321, about 27 minutes. **Contesta, 2026-12-12 (third run): green with
gaps**, no defect in either `.cfg`, three Low gaps (mutants in LOG.md).

## Blocker

None.

## Next steps

1. **Linny, small (Contesta's three Low gaps, LOG.md 2026-12-12 top entry):**
   (a) a case where the log write fails (AlmaLinux stderr to `/dev/full`,
   Debian a `logger` stub exiting 1): exit 0, no wait, disk still chosen;
   (b) Debian logs exactly once, and nothing when only the second
   `debconf-set` fails; (c) pscheck expects `-t ozo-guard`. Optional: no log
   when writing `/tmp/ozo-disk.cfg` fails; `sub` refusing an old string that
   occurs twice. Also KNOWLEDGE-DEBIAN: grep `The OS disk` in
   `/var/log/installer/syslog`, not `ozo-guard` over the folder (it floods
   from `cdebconf/questions.dat`). Then Contesta reruns. Comments in the
   AlmaLinux key section can't sit between lines a self-test substitution
   matches (LOG.md, Commela).
2. **Next lab rebuild** (the human): read "exists after N tries" in the DC
   transcript (D14); check the client's final restart, that the task removed
   itself, and autologon (D15).
3. **Lawra, before release:** the README's CDDL sentence, Linux names missing
   from its Trademarks list, and a hand-over note for the Linux ISOs.
4. **The human:** take `Media/ozo-lab-files.jpg` (global
   `writeup-drafts/README.md`).
5. **Release** (global STATUS): CHANGELOG dates (the v2.0.0 row's date is
   provisional), `merge-release`, v2.0.0; its SHA then goes into
   Implement-Prerequisites (step 2a).

## Done but unverified

- The raised pins and the corrected configuration in a real build.
- D14 and D15 in a real build; D13's nupkg path on the client.
- M3 (lab VMs reach the LAN through WinNAT) is **Inferred**; test in
  `~/Git/Orchestrator/claude/labs/ozo-linux-lab.md`.
- D24 at the installer stage: each Hyper-V install chose `sda`, so no install
  yet shows the guard choosing a disk with another name (nested guests did).

## Open questions

- None. Not scheduled (Linny, outside scope): firewall off on both VMs
  (documented in SECURITY.md); DomainMode/ForestMode 7; `krbtgt` and
  Administrator moved out of `CN=Users`; `Remove-NTFSAccess` may have no
  effect; `netsh dhcp add securitygroups` runs twice.
