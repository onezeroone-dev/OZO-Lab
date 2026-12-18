# OZO-Lab: bump the build pins after function consolidation (plan 1)

Approved by the human 2026-12-18. Phase 4 step 4 of
`~/Git/Orchestrator/claude/plans/orchestrator-function-consolidation-plan-1.md`
("Carried into Phase 4": OZO-Lab build pins; unsigned dev modules on both lab VMs).

## Decisions (the human, 2026-12-18)

- Bump the domain controller and the client pins now.
- Remove the unsigned dev modules (OZO 1.10.0, OZOFiles 1.3.0, OZOStrings 1.5.0) from the lab VMs by **rebuilding the VMs**, not by deleting folders.
- Include `ozo-windows-event-log-provider-setup` 1.1.0 in the same pass. The lab's behaviour changes (log grows to 20 MB, exit 1 on failure, OZOLogger checked), so this is **OZO-Lab v2.1.0** (minor).
- NTFSSecurity stays on 4.2.6 (deliberate hold until 5.0.0 is reviewed).

## Steps

1. **OZO-Lab pins, on `development`.** DC (`Builds/Windows Server/OZO AD Lab/oobesystem-synchronous.ps1`): OZO 1.10.0, OZOFiles 1.3.0, new OZOStrings 1.5.0, `ozo-ad-manage-delegations` 1.0.1, `ozo-ad-manage-directory-objects` 1.0.1, `ozo-windows-event-log-provider-setup` 1.1.0. Client (`Builds/Windows Client/OZO AD Lab/oobesystem-synchronous.ps1`): OZO 1.10.0, event-log setup 1.1.0. Update the static test's requirements table from the 1.0.1/1.1.0 `#Requires` lines, the README's pin table and the CHANGELOG. Static suite on 7 and 5.1.
2. **Rebuild the AD lab** from a `git archive` of `development` (as on 2026-12-13; `claude/labs/ozo-ad-lab.md`). Check on both VMs: pinned versions only, each signature valid, no "unpinned version" warnings, event-log provider 1.1.0 installed and its log working. Run the two 1.0.1 AD scripts on the DC. Linny takes the DC and Pshelly the client.
3. **Release OZO-Lab v2.1.0:** Contesta runs the suite, then `merge-release` (drafts approved by the human; immutable tag).
4. **Implement-Prerequisites 1.0.2:** `-LabReleaseUri` and `-LabReleaseCommit` defaults (the `# RELEASE STEP:` comment) and the tests that assert them; suite; Contesta; `merge-release`; the human publishes; the consultant verifies (`-VerifyOnly` and the nupkg check).
5. **Records:** the consolidation plan's "Resume here", the STATUS files of OZO Systems Automation and OZO Lab, and the standards tracker.

## Progress

- 2026-12-18: plan approved; step 1 done (static 220/220 on 7 and 5.1). Waiting for the human to rebuild the AD lab (step 2).
