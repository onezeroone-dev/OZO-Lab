# OZO-Lab: history

Finished work moved out of STATUS.md so that resuming reads less. Newest snapshot first; each is verbatim.

## 2026-12-26: finished text moved out of STATUS.md (housekeeping)

### The v2.1.0 build verification

**v2.1.0 is verified in a real build (2026-12-19).** The human rebuilt the AD
lab from the Gallery (Implement-Prerequisites 1.0.2), including the optional
directory-objects and delegations steps. Linny (DC) and Pshelly (client) found
**no build fault**, so there's no v2.1.1: v2.1.0 files on both VMs, pins only,
valid signatures, every stage once, no OZOLogger 1001 event, a 20 MB log, the
directory complete (0 misses against the JSON), and ABE working and surviving a
Dfs restart and a full reboot. Details: LOG.md and
`~/Git/Orchestrator/claude/labs/ozo-ad-lab.md` ("2026-12-19 v2.1.0 build
checks"). The build-pins plan (`plans/ozo-lab-build-pins-plan-1.md`) is complete.

### Step 0, Implement-Prerequisites 1.0.4

0. **Implement-Prerequisites 1.0.4** (its repo): `-LabReleaseUri` and
   `-LabReleaseCommit` default to v2.1.1 (`a3c9e77aa3532a792abcd0755fafd15abe585051`);
   until it's published, new labs get v2.1.0 (OZOFiles 1.3.0).
