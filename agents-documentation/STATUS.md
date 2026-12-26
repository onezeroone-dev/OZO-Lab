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

**From the threat model session of 2026-12-26** (documentation only; these come before the numbered steps below):

- **Commela:** match `SECURITY.md` to the agreed [THREAT-MODEL.md](THREAT-MODEL.md) (agreed 2026-12-26). The points to check are in `~/Git/Orchestrator/claude/reviews/2026-12-26-paulblart-ozo-lab-member-model.md`, "For Commela".
- **A security review of the Windows builds is overdue:** last reviewed 2026-12-05; v2.1.0 and v2.1.1 raised pins and added OZOStrings and event-log setup 1.1.0. Brief PaulBlart with [THREAT-MODEL.md](THREAT-MODEL.md) and the shared model; for that review, the report's "Not done" list (signer matched by subject and issuer strings; Gallery modules have no hash or signer check). Ask the human when.
- **Record slips to fix (documentation only):** the report's "Contradictions in the record or the code" (D21's pins are two releases behind and not marked superseded; `KNOWLEDGE.md:35` line numbers; `KNOWLEDGE-ALMALINUX.md:46`).

0. **Implement-Prerequisites 1.0.4** (its repo): `-LabReleaseUri` and
   `-LabReleaseCommit` default to v2.1.1 (`a3c9e77aa3532a792abcd0755fafd15abe585051`);
   until it's published, new labs get v2.1.0 (OZOFiles 1.3.0).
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
