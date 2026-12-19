# Status: resume here

Last handoff: 2026-12-19

The lab's answer files, kickstart and preseed for OZO Lab (decisions,
release order and cross-repo next steps:
`~/Git/Orchestrator/claude/global-projects/ozo-lab/`). Renamed from
`OZO-AD-Lab` on 2026-12-05; never create a new repo with that name. Everything
inside the AD VMs keeps "AD". **v2.0.0 released 2026-12-13** (immutable).
**v2.1.0 is on `development`:** the build pins raised after function
consolidation (`plans/ozo-lab-build-pins-plan-1.md`, step 1 done).

On 2026-12-19 the human rebuilt the AD lab by the **public path** (Gallery
scripts, the write-up). That correctly built **v2.0.0**, so it couldn't test
the new pins; Linny and Pshelly checked it read-only and it built correctly
(LOG.md). The human then chose **release first, then rebuild** (D27): the
plan's order is now step 3, step 4, then step 2 by the public path.

**Tests:** static `pwsh -NoProfile -File .\Tests\Invoke-Tests.ps1` and the 5.1
equivalent, 229/229 (2026-12-19, after the ABE fix and Contesta's gap tests); Linux
`pwsh -NoProfile -File ./Tests/Invoke-LinuxTests.ps1`, 319 + 326. Contesta's
last audit: 2026-12-19, green with Low gaps (pins only, 220); the gaps are
now filled; her official pre-tag run of the 229 is next.

## Blocker

None.

## Next steps

1. **Release v2.1.0 (plan step 3).** Contesta runs and audits the static
   suite on `development` (7 and 5.1); then `merge-release` (the human
   approves the merge message and release notes; the tag is immutable).
2. **Implement-Prerequisites 1.0.2 (plan step 4),** in
   `~/Git/Orchestrator/OZO-Lab-Implement-Prerequisites`: set
   `-LabReleaseUri` and `-LabReleaseCommit` defaults to v2.1.0's tag and
   commit (the `# RELEASE STEP:` comment), update the tests that assert them;
   suite; Contesta; `merge-release`; the human publishes; the consultant
   verifies (`-VerifyOnly`, nupkg check). Optionally fold in the Confirm
   prompt fix (global OZO Lab STATUS step 7), if the human agrees.
3. **The human rebuilds the AD lab by the public path (plan step 2),** then
   Linny checks the DC and Pshelly the client against the v2.1.0 pins (plan
   step 2 lists the checks; the 2026-12-19 v2.0.0 results are the baseline
   in `~/Git/Orchestrator/claude/labs/ozo-ad-lab.md`, "2026-12-19 build
   checks"). Expect no "OZOLogger not available" event (fixed in event-log
   setup 1.1.0) and a 20 MB log. A fault means v2.1.1.
4. **ABE on `\\contoso.com\Share`: fixed for v2.1.0 (D28, Pshelly;
   wording by Commela).** The human folded it into v2.1.0 and kept release
   first (D27) with the fix non-fatal. Unverified in a build: Linny checks
   it at the rebuild (KNOWLEDGE.md lists the checks, including whether a
   Dfs restart flips the share back).
5. **Optional, Linny:** Contesta's Low notes (LOG.md, 2026-12-13): an
   AlmaLinux once-only check for the log line (LA9); loosen pscheck's tag
   regex (`Tests/Linux/Debian/pscheck.py:285`).
6. **The human:** take `Media/ozo-lab-files.jpg` (global
   `writeup-drafts/README.md`).

## Done but unverified

- The v2.1.0 pins (2026-12-18): static tests only; first real build is step 3.
- M3 (lab VMs reach the LAN through WinNAT) is **Inferred**; closed without a
  test (no agent gets build-host access).

## Open questions

- Answered (the human, 2026-12-19): the DC's directory was unpopulated
  because the optional directory-objects and delegations steps were never
  run, only planned. No defect. Run them at the next rebuild (plan step 2).
- Not scheduled (Linny, outside scope): firewall off on both VMs
  (documented in SECURITY.md); DomainMode/ForestMode 7; `krbtgt` and
  Administrator moved out of `CN=Users`; `Remove-NTFSAccess` may have no
  effect; `netsh dhcp add securitygroups` runs twice.
