# Status: resume here

Last handoff: 2026-12-13

The lab's answer files, kickstart and preseed for the OZO Lab rework
(decisions, release order and cross-repo next steps:
`~/Git/Orchestrator/claude/global-projects/ozo-lab/`). Renamed from
`OZO-AD-Lab` on 2026-12-05; never create a new repo with that name. Everything
inside the AD VMs keeps "AD". Next release **v2.0.0** (D6), immutable (D8).

- **2026-12-13, pre-release legal pass done:** Lawra rewrote the README's
  CDDL paragraph to match what the builds do and added the AlmaLinux, Debian,
  Linux and MariaDB trademark lines; Commela edited for house style; Lawra
  confirmed the wording (D26). The README stays pure ASCII (no registered-trademark sign, the human).
- **2026-12-13, full lab rebuild verified:** fresh `C:\ozo-lab` from a `git
  archive` of `development`, all four ISOs and lab VMs rebuilt. D14 Verified
  ("exists after 26 tries"), D15 Verified (final restart, setup task gone,
  autologon off); the Linux twins passed round 5 (global `FIRST-INSTALL.md`).
- **v2.0.0 released 2026-12-13.**

**Tests:** static `pwsh -NoProfile -File .\Tests\Invoke-Tests.ps1` and the 5.1
equivalent, 220/220 (rerun after the README edits 2026-12-13, exit 0); Linux
`pwsh -NoProfile -File ./Tests/Invoke-LinuxTests.ps1`, 319 + 326, about 27
minutes. **Contesta, 2026-12-13 (fourth run): green and sound**; mutant IDs
in LOG.md. The README change since then is documentation only.

## Blocker

None.

## Next steps

0. **v2.1.0 in progress (2026-12-18):** follow `plans/ozo-lab-build-pins-plan-1.md`. Step 1 (pins) is done on `development`. **Step 2: the human rebuilds the AD lab** from a `git archive` of `development` (only the DC and client; Linux unchanged); then Linny checks the DC and Pshelly the client (plan step 2 lists the checks), then Contesta, `merge-release` v2.1.0, then Implement-Prerequisites 1.0.2 pins.
1. **Released v2.0.0 on 2026-12-13** (immutable;
   https://github.com/onezeroone-dev/OZO-Lab/releases/tag/v2.0.0). The tag's
   commit, `fa926cf2b1cc5788b359ee3642ac100ddc12e09f`, goes into
   Implement-Prerequisites next (OVERVIEW.md release step 2a; that repo's
   work, not this one's).
2. **Optional, Linny (Contesta's Low notes, LOG.md entry of 2026-12-13):** an
   AlmaLinux once-only check for the log line (LA9); loosen pscheck's tag
   regex (`Tests/Linux/Debian/pscheck.py:285`) to accept `--tag ozo-guard`,
   `-tozo-guard` and options before `-t`. Not blocking.
3. **The human:** take `Media/ozo-lab-files.jpg` (global
   `writeup-drafts/README.md`).

## Done but unverified

- D13's nupkg path on the client. (The raised pins, the corrected
  configuration, D14 and D15 ran in the 2026-12-13 real build; the DC holds
  one version of each pinned module.)
- M3 (lab VMs reach the LAN through WinNAT) is **Inferred**; closed without a
  test (no agent gets build-host access).

## Open questions

- None. Not scheduled (Linny, outside scope): firewall off on both VMs
  (documented in SECURITY.md); DomainMode/ForestMode 7; `krbtgt` and
  Administrator moved out of `CN=Users`; `Remove-NTFSAccess` may have no
  effect; `netsh dhcp add securitygroups` runs twice.
