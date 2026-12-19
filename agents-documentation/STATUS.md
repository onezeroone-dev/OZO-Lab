# Status: resume here

Last handoff: 2026-12-19

The lab's answer files, kickstart and preseed for OZO Lab (decisions,
release order and cross-repo next steps:
`~/Git/Orchestrator/claude/global-projects/ozo-lab/`). Renamed from
`OZO-AD-Lab` on 2026-12-05; never create a new repo with that name. Everything
inside the AD VMs keeps "AD". **v2.0.0 released 2026-12-13** and **v2.1.0
released 2026-12-19** (both immutable; v2.1.0 squash `5cdc0b7`: build pins
raised after function consolidation, Event Log Provider Setup 1.1.0, ABE fix
D28).

**v2.1.0 is verified in a real build (2026-12-19).** The human rebuilt the AD
lab from the Gallery (Implement-Prerequisites 1.0.2), including the optional
directory-objects and delegations steps. Linny (DC) and Pshelly (client) found
**no build fault**, so there's no v2.1.1: v2.1.0 files on both VMs, pins only,
valid signatures, every stage once, no OZOLogger 1001 event, a 20 MB log, the
directory complete (0 misses against the JSON), and ABE working and surviving a
Dfs restart and a full reboot. Details: LOG.md and
`~/Git/Orchestrator/claude/labs/ozo-ad-lab.md` ("2026-12-19 v2.1.0 build
checks"). The build-pins plan (`plans/ozo-lab-build-pins-plan-1.md`) is complete.

**Tests:** static `pwsh -NoProfile -File .\Tests\Invoke-Tests.ps1` and the 5.1
equivalent, 229/229 (2026-12-19); Linux
`pwsh -NoProfile -File ./Tests/Invoke-LinuxTests.ps1`, 319 + 326. Contesta's
last audit: 2026-12-19, **green and sound** at 08f1ced (229). No code changed
since.

## Blocker

None.

## Next steps

1. **The human: should the DHCP cold-start fault become a fix for the next
   release?** After a cold start of the AD lab, DHCPServer on the DC is
   Stopped (five cold starts in a row, Linny, 2026-12-19); this time the client
   fell back to 169.254.x until Linny ran `Start-Service DHCPServer` and the
   client `ipconfig /renew`. The lab notes have a cold-start checklist for it;
   a build fix (delayed start, or a recovery action, or a startup task) would
   remove the step. If yes: Linny investigates why it stops (the build sets a
   delayed start, KNOWLEDGE.md "Environment and commands"), Pshelly writes the
   fix and tests, OZO-Lab v2.1.1 or v2.2.0.
2. **Low, Pshelly (next cycle):** test `New-DfsnRoot`'s arguments in the
   D14 tests (Contesta's E14: `-Type DomainV2` survived); replace the client
   D15 scheduled-task "stub only when missing" with a module check.
3. **Optional, Linny:** Contesta's Low notes (LOG.md, 2026-12-13): an
   AlmaLinux once-only check for the log line (LA9); loosen pscheck's tag
   regex (`Tests/Linux/Debian/pscheck.py:285`).
4. **Optional, the human:** a calmer DFS Namespace wait message (27 tries,
   about 13 minutes, both builds; global `REBUILD-2026-12-19.md` item 8).
5. **The human:** take `Media/ozo-lab-files.jpg` (global
   `writeup-drafts/README.md`).

## Done but unverified

- M3 (lab VMs reach the LAN through WinNAT) is **Inferred**; closed without a
  test (no agent gets build-host access).
- The client unattended join still fails (no network in specialize); the
  `Add-Computer` fallback joins it. Working as designed, both builds.

## Open questions

- Is it intended that `C:\Share` grants Domain Users read on the root folder
  only (no `(OI)(CI)`), so nothing created under it is readable by Domain
  Users unless granted? (Linny, 2026-12-19; KNOWLEDGE.md, ABE section.)
- Not scheduled (Linny, outside scope): firewall off on both VMs
  (documented in SECURITY.md); DomainMode/ForestMode 7; `krbtgt` and
  Administrator moved out of `CN=Users`; `Remove-NTFSAccess` may have no
  effect; `netsh dhcp add securitygroups` runs twice.
