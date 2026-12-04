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
