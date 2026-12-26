# Status: resume here

Last handoff: 2026-12-26 (the member threat model agreed, [THREAT-MODEL.md](THREAT-MODEL.md); documentation only)

**Released: v2.1.1** (2026-12-24, PR #7, squash `a3c9e77`,
https://github.com/onezeroone-dev/OZO-Lab/releases/tag/v2.1.1): DC pin OZOFiles
1.4.0, verified in a real build (Linny, no fault); GPL-3.0-only from this release.

The lab's answer files, kickstart and preseed for OZO Lab (decisions,
release order and cross-repo next steps:
`~/Git/Orchestrator/claude/global-projects/ozo-lab/`). Renamed from
`OZO-AD-Lab` on 2026-12-05; never create a new repo with that name. Everything
inside the AD VMs keeps "AD". **v2.0.0 released 2026-12-13** and **v2.1.0
released 2026-12-19** (both immutable; v2.1.0 squash `5cdc0b7`: build pins
raised after function consolidation, Event Log Provider Setup 1.1.0, ABE fix
D28).

**v2.1.0 was verified in a real build on 2026-12-19:** no build fault (the
paragraph is in [HISTORY.md](HISTORY.md); details in LOG.md).

**Tests:** static `pwsh -NoProfile -File .\Tests\Invoke-Tests.ps1` and the 5.1
equivalent, 229/229 (2026-12-19); Linux
`pwsh -NoProfile -File ./Tests/Invoke-LinuxTests.ps1`, 319 + 326. Contesta's
last audit: 2026-12-19, **green and sound** at 08f1ced (229). No code changed
since.

## Blocker

None.

## Next steps

**From the threat model session of 2026-12-26** (documentation only; these come before the numbered steps below):

- **Commela:** match `SECURITY.md` to the agreed [THREAT-MODEL.md](THREAT-MODEL.md) (agreed 2026-12-26). The points to check are in `~/Git/Orchestrator/claude/reviews/2026-12-26-paulblart-ozo-lab-member-model.md`, "For Commela".
- **A security review of the Windows builds is overdue:** last reviewed 2026-12-05; v2.1.0 and v2.1.1 raised pins and added OZOStrings and event-log setup 1.1.0. Brief PaulBlart with [THREAT-MODEL.md](THREAT-MODEL.md) and the shared model; for that review, the report's "Not done" list (signer matched by subject and issuer strings; Gallery modules have no hash or signer check). Ask the human when.
- **Record slips to fix (documentation only):** the report's "Contradictions in the record or the code" (D21's pins are two releases behind and not marked superseded; `KNOWLEDGE.md:35` line numbers; `KNOWLEDGE-ALMALINUX.md:46`).

0. **Done 2026-12-25:** Implement-Prerequisites 1.0.4 is released and
   defaults to v2.1.1 (the step's text is in [HISTORY.md](HISTORY.md)).
1. **Decided (the human, 2026-12-19): option 1, no build change.** Optional
   for a later cycle: the README and write-up don't say so for everyday cold
   starts (README `:76` only says the client needs the DC running); a
   sentence "start the DC first and wait about 3 minutes" would help
   readers. Ask the human. Background: investigated by
   Linny 2026-12-19 (KNOWLEDGE.md, "DHCP after a cold start"): not a fault.
   The delayed start brings DHCPServer up about 140 s after boot; a client
   started at the same time gives up at about 133 s, sits on 169.254.x and
   heals itself about 7.5 minutes after boot. Option 1 (no build change; the
   cold-start checklist in `claude/labs/ozo-ad-lab.md` now says start the DC
   first, or `Start-Service DHCPServer` early) is in place. Option 2, Linny's
   pick only if cold starts must need no step: a DC startup task that waits
   (bounded) for AD, then starts DHCPServer, keeping the delayed start as the
   fallback; one manual run proved the idea (client served at 76 s). Pshelly
   writes it and its tests (notes in Linny's KNOWLEDGE.md section), OZO-Lab
   v2.2.0, verified by a rebuild and a hands-off cold start.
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
