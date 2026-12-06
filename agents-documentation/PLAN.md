# Plan

## Goal

The lab build is understood, reviewed, documented to the house standard and covered by an automated test suite: static checks of the answer files, configuration and scripts that run on any workstation, plus a separate opt-in post-build verification that runs in the lab when the human rebuilds it. The live lab and the write-up keep working.

## Milestones

Legend: `[x]` done · `[~]` in progress · `[ ]` pending · `[-]` dropped

- [~] **M1: Understand the project**: build phases (windowsPE, specialize, oobeSystem first and second boot), what each script configures, how the configuration JSON is applied, how the release reaches the ISOs. Started 2026-12-04 (first read done). Plan: [plans/ozo-ad-lab-onboarding-plan-1.md](plans/ozo-ad-lab-onboarding-plan-1.md), section (a)
- [ ] **M2: Initial code review**: Pshelly's review of the build scripts and answer files grouped must fix / should fix / consider, with PSScriptAnalyzer results. Plan section (b)
- [ ] **M3: Comments and documentation pass with Commela**: house comment style in the build scripts, README and CHANGELOG. Plan section (c)
- [ ] **M4: Automated test suite**: none exists (critical). Static Pester suite plus an opt-in lab verification set. Plan section (d)

## Plan variants

| Plan file | Status | Notes |
|---|---|---|
| `plans/ozo-ad-lab-onboarding-plan-1.md` | Draft | Onboarding plan written by Pshelly 2026-12-04; awaiting the human's review |

## OZO Lab rework (from 2026-12-05)

Cross-repo plan and release order: `~/Git/Orchestrator/claude/global-projects/ozo-lab/OVERVIEW.md`. M2-M4 above are now delivered through these milestones.

- [x] **M5: Phase 1 reviews.** 2026-12-05: Linny, Dinny, Commela, Lawra, Contesta and PaulBlart; findings in `~/Git/Orchestrator/claude/global-projects/ozo-lab/REWORK-PHASE1-REVIEW.md`.
- [x] **M6: Rename to OZO-Lab.** 2026-12-05, on GitHub and locally.
- [x] **M7: Server build fixes, M2 pins and signature gate, static suite** (Linny). 2026-12-05; 45/45 static tests on both editions. Unverified in a build.
- [x] **M8: Client fixes, DC time source and review fixes** (Pshelly; reviewed by Dinny, Linny and PaulBlart). 2026-12-05; static suite 86/86 on both editions. Unverified in a build.
- [~] **M9: Reviews:** PaulBlart done 2026-12-05 (M2, the ACL and L8 closed; Lows fixed). Commela, Lawra and Contesta's audit and run are next.
- [ ] **M10: Release v2.0.0.**
- [ ] **M11: Rebuild the AD lab from scratch** and verify the build fixes on the new DC.
