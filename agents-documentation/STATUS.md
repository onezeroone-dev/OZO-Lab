# Status: resume here

Last handoff: 2026-12-13

The lab's answer files, kickstart and preseed for the OZO Lab rework
(decisions, release order and cross-repo next steps:
`~/Git/Orchestrator/claude/global-projects/ozo-lab/`). Renamed from
`OZO-AD-Lab` on 2026-12-05; never create a new repo with that name. Everything
inside the AD VMs keeps "AD". Next release **v2.0.0** (D6), immutable (D8).

- **2026-12-13:** Linny closed Contesta's three Low gaps on the disk log line
  (tests and checkers only, neither `.cfg` changed); Contesta's fourth audit
  is **green and sound**. The consultant marked the AlmaLinux log line
  Verified in KNOWLEDGE-ALMALINUX.md (round 4 found it) and added "(sub
  only)" to the AlmaLinux self-test header (Contesta's note).
- **2026-12-12, the real twins:** both Linux lab VMs reinstalled from ISOs
  built with this repo's files; every check passed (global `FIRST-INSTALL.md`,
  round 4), including D24 choosing LUN 0 named `sdb` and `sdc`, D25 and the
  disk log line.
- **Next:** the human rebuilds `C:\ozo-lab` from a `git archive` of this
  repo's `development` and rebuilds all four lab VMs fresh with the three
  script repos (global STATUS, "Next steps").

**Tests:** static `pwsh -NoProfile -File .\Tests\Invoke-Tests.ps1` and the 5.1
equivalent, 220/220; Linux `pwsh -NoProfile -File ./Tests/Invoke-LinuxTests.ps1`,
319 + 326, about 27 minutes. **Contesta, 2026-12-13 (fourth run): green and
sound**, every targeted mutant killed except LD1 (equivalent); mutant IDs in
LOG.md.

## Blocker

None.

## Next steps

1. **Full lab rebuild** (the human; the consultant gave the commands on
   2026-12-13): fresh `C:\ozo-lab` (Implement-Prerequisites KNOWLEDGE.md,
   "Build test with a hand-filled lab folder"), all four ISOs rebuilt, all
   four lab VMs deleted and recreated. Then check: "exists after N tries" in
   the DC transcript (D14); the client's final restart, that the task removed
   itself, and autologon (D15); the global STATUS "Rebuild-day checks"; Linny
   checks the Linux twins (global `FIRST-INSTALL.md` checks) after removing
   their old host keys from the agents' `known_hosts`.
2. **Optional, Linny (Contesta's Low notes, LOG.md top entry):** an
   AlmaLinux once-only check for the log line (LA9); loosen pscheck's tag
   regex (`Tests/Linux/Debian/pscheck.py:285`) to accept `--tag ozo-guard`,
   `-tozo-guard` and options before `-t`. Not blocking.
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
- M3 (lab VMs reach the LAN through WinNAT) is **Inferred**; closed without a
  test (no agent gets build-host access).

## Open questions

- None. Not scheduled (Linny, outside scope): firewall off on both VMs
  (documented in SECURITY.md); DomainMode/ForestMode 7; `krbtgt` and
  Administrator moved out of `CN=Users`; `Remove-NTFSAccess` may have no
  effect; `netsh dhcp add securitygroups` runs twice.
