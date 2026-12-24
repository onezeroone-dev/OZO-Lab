# OZO-Lab: bump the build pins after function consolidation (plan 1)

Status: **In progress** 2026-12-19. v2.1.0 released; left: Implement-Prerequisites 1.0.2, then the public-path rebuild (PLAN.md M12, STATUS.md).

Approved by the human 2026-12-18. Phase 4 step 4 of
`~/Git/Orchestrator/claude/plans/orchestrator-function-consolidation-plan-1.md`
("Carried into Phase 4": OZO-Lab build pins; unsigned dev modules on both lab VMs).

## Decisions (the human, 2026-12-18)

- Bump the domain controller and the client pins now.
- Remove the unsigned dev modules (OZO 1.10.0, OZOFiles 1.3.0, OZOStrings 1.5.0) from the lab VMs by **rebuilding the VMs**, not by deleting folders.
- Include `ozo-windows-event-log-provider-setup` 1.1.0 in the same pass. The lab's behaviour changes (log grows to 20 MB, exit 1 on failure, OZOLogger checked), so this is **OZO-Lab v2.1.0** (minor).
- NTFSSecurity stays on 4.2.6 (deliberate hold until 5.0.0 is reviewed).

## Decision (the human, 2026-12-19): release first, then rebuild

The human rebuilt the AD lab on 2026-12-19 by the public path (Gallery
scripts, the write-up), which correctly built **v2.0.0**, so it couldn't test
the new pins. New order: release OZO-Lab v2.1.0 and Implement-Prerequisites
1.0.2 first, then the human rebuilds once from the Gallery, which tests the
pins and the public path together. **Accepted cost:** v2.1.0 is tagged
(immutable) before a real build runs it; safeguards are the static suite and
pins that are all published, verified Gallery versions; a fault means v2.1.1.
The old step 2 (a `git archive` build) is dropped. New order: step 3, step 4,
then step 2 on the public path, then step 5.

## Steps

1. **OZO-Lab pins, on `development`.** DC (`Builds/Windows Server/OZO AD Lab/oobesystem-synchronous.ps1`): OZO 1.10.0, OZOFiles 1.3.0, new OZOStrings 1.5.0, `ozo-ad-manage-delegations` 1.0.1, `ozo-ad-manage-directory-objects` 1.0.1, `ozo-windows-event-log-provider-setup` 1.1.0. Client (`Builds/Windows Client/OZO AD Lab/oobesystem-synchronous.ps1`): OZO 1.10.0, event-log setup 1.1.0. Update the static test's requirements table from the 1.0.1/1.1.0 `#Requires` lines, the README's pin table and the CHANGELOG. Static suite on 7 and 5.1.
2. **Rebuild the AD lab** (now after steps 3 and 4: the human, by the public path with Implement-Prerequisites 1.0.2 from the Gallery). Check on both VMs: pinned versions only, each signature valid, no "unpinned version" warnings, event-log provider 1.1.0 installed and its log working. Run the two 1.0.1 AD scripts on the DC. Linny takes the DC and Pshelly the client.
3. **Release OZO-Lab v2.1.0:** Contesta runs the suite, then `merge-release` (drafts approved by the human; immutable tag).
4. **Implement-Prerequisites 1.0.2:** `-LabReleaseUri` and `-LabReleaseCommit` defaults (the `# RELEASE STEP:` comment) and the tests that assert them; suite; Contesta; `merge-release`; the human publishes; the consultant verifies (`-VerifyOnly` and the nupkg check).
5. **Records:** the consolidation plan's "Resume here", the STATUS files of OZO Systems Automation and OZO Lab, and the standards tracker.

## Progress

- 2026-12-18: plan approved; step 1 done (static 220/220 on 7 and 5.1). Waiting for the human to rebuild the AD lab (step 2).
- 2026-12-19: the human rebuilt the AD lab by the public path (v2.0.0; Gallery scripts). Linny (DC) and Pshelly (client) checked that build read-only as a v2.0.0 baseline. The human chose release first, then rebuild (above). Next: step 3.
- 2026-12-19: step 4 done (Implement-Prerequisites 1.0.2 released, published, verified). **Step 2 done:** the human rebuilt from the Gallery; Linny and Pshelly found no build fault in v2.1.0 (LOG.md). Step 5 done in the same handoff. **Plan complete.**
- 2026-12-19: step 3 done. The human folded the ABE fix into v2.1.0 (D28, non-fatal); Contesta green and sound (229); **v2.1.0 released** (squash `5cdc0b7`). Next: step 4 (Implement-Prerequisites 1.0.2).
