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
equivalent, 220/220 (2026-12-18, after the pins); Linux
`pwsh -NoProfile -File ./Tests/Invoke-LinuxTests.ps1`, 319 + 326. Contesta's
last audit: 2026-12-13, green and sound (before the pin change).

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
4. **ABE on `\\contoso.com\Share` (should fix, Pshelly):** off after the
   build (KNOWLEDGE.md). Idea: `Set-DfsnRoot -Path \\contoso.com\Share
   -EnableAccessBasedEnumeration $true` after `Wait-OZOLabDfsnRoot`; check
   Microsoft Learn first; add a static test. For v2.1.1 or later; ask the
   human whether it waits.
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

- **For the human:** the DC's directory is unpopulated (3 users, 3 OUs) and
  shows no trace of the optional directory-objects and delegations steps you
  ran. Where were they run, and what did they print?
- Not scheduled (Linny, outside scope): firewall off on both VMs
  (documented in SECURITY.md); DomainMode/ForestMode 7; `krbtgt` and
  Administrator moved out of `CN=Users`; `Remove-NTFSAccess` may have no
  effect; `netsh dhcp add securitygroups` runs twice.
