# Plan

## Goal

The lab build is understood, reviewed, documented to the house standard and covered by an automated test suite: static checks of the answer files, configuration and scripts that run on any workstation, plus a separate opt-in post-build verification that runs in the lab when the human rebuilds it. The live lab and the write-up keep working.

## Milestones

Legend: `[x]` done · `[~]` in progress · `[ ]` pending · `[-]` dropped

- [x] **M1: Understand the project**: build phases (windowsPE, specialize, oobeSystem first and second boot), what each script configures, how the configuration JSON is applied, how the release reaches the ISOs. Started 2026-12-04 (first read done). Plan: [plans/ozo-lab-onboarding-plan-1.md](plans/ozo-lab-onboarding-plan-1.md), section (a). Done 2026-12-05 through the phase 1 reviews (M5).
- [-] **M2: Initial code review**: Pshelly's review of the build scripts and answer files grouped must fix / should fix / consider, with PSScriptAnalyzer results. Plan section (b). Folded into M5, M7 and M8 on 2026-12-05.
- [-] **M3: Comments and documentation pass with Commela**: house comment style in the build scripts, README and CHANGELOG. Plan section (c). Folded into M9 on 2026-12-05.
- [-] **M4: Automated test suite**: static Pester suite plus an opt-in lab verification set. Plan section (d). Folded into M7 on 2026-12-05: the static suite exists (`Tests/Invoke-Tests.ps1`). The opt-in lab set wasn't built; the rebuild-day checks in the global STATUS.md cover it by hand.

## Plan variants

| Plan file | Status | Notes |
|---|---|---|
| `plans/ozo-lab-build-pins-plan-1.md` | In progress | v2.1.0 build pins (M12); approved by the human 2026-12-18 |
| `plans/ozo-lab-root-password-plan-1.md` | Done 2026-12-12 | Lock root's password when the ISO's key is installed (D25); approved by the human 2026-12-10 |
| `plans/ozo-lab-onboarding-plan-1.md` | Superseded | Onboarding plan written by Pshelly 2026-12-04 (as `ozo-ad-lab-onboarding-plan-1.md`); never approved, superseded by the OZO Lab rework on 2026-12-05 |

## OZO Lab rework (from 2026-12-05)

Cross-repo plan and release order: `~/Git/Orchestrator/claude/global-projects/ozo-lab/OVERVIEW.md`. M2-M4 above are now delivered through these milestones.

- [x] **M5: Phase 1 reviews.** 2026-12-05: Linny, Dinny, Commela, Lawra, Contesta and PaulBlart; findings in `~/Git/Orchestrator/claude/global-projects/ozo-lab/REWORK-PHASE1-REVIEW.md`.
- [x] **M6: Rename to OZO-Lab.** 2026-12-05, on GitHub and locally.
- [x] **M7: Server build fixes, M2 pins and signature gate, static suite** (Linny). 2026-12-05; 45/45 static tests on both editions. Unverified in a build.
- [x] **M8: Client fixes, DC time source and review fixes** (Pshelly; reviewed by Dinny, Linny and PaulBlart). 2026-12-05; static suite 86/86 on both editions. Unverified in a build.
- [x] **M9: Reviews:** PaulBlart done 2026-12-05 (M2, the ACL and L8 closed; Lows fixed). Commela (README, CHANGELOG, comments) and Lawra (licence, terms, SECURITY.md) done 2026-12-05; Dinny redrew the diagram (D9). Contesta audited the suite; her final official run was green and sound, 92/92 on both editions (2026-12-05). Release is next.
- [x] **M10: Release v2.0.0.** 2026-12-13 (tag v2.0.0).
- [x] **M11: Rebuild the AD lab from scratch** and verify the build fixes on the new DC. 2026-12-13 (D14, D15 Verified; STATUS of that date).
- [~] **M12: v2.1.0, build pins after function consolidation** ([plans/ozo-lab-build-pins-plan-1.md](plans/ozo-lab-build-pins-plan-1.md)). Pins done 2026-12-18; ABE fix (D28) added and **v2.1.0 released 2026-12-19** (Contesta green and sound, 229). Left: Implement-Prerequisites 1.0.2, then the public-path rebuild (D27).
