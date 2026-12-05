# Session log

Newest first. Use 3–6 lines per session.

## 2026-12-05 (OZO Lab rework, phase 1)

- Agents: consultant, Linny, Dinny, Commela, Lawra, Contesta
- The human decided the OZO Lab rework (merges, "OZO Lab" naming, frozen old Gallery names, OZO-AD-Lab renamed OZO-Lab at release); see `~/Git/Orchestrator/claude/global-projects/ozo-lab/OVERVIEW.md`.
- Read-only phase 1 reviews of this repo; findings in `~/Git/Orchestrator/claude/global-projects/ozo-lab/REWORK-PHASE1-REVIEW.md`. Nothing in the repo changed.
- STATUS.md rewritten for the rework.

## 2026-12-04

- Agents: consultant, Pshelly
- Onboarded the repo: read the README, CHANGELOG, answer files (secrets redacted), build scripts and configuration JSON; ran PSScriptAnalyzer and parser baselines (3 Errors in the server first-boot script).
- Created `agents-documentation/` and the onboarding plan; recorded the build flow and early findings (plain-text lab credentials, no error handling, DHCP race fix pending) in KNOWLEDGE.md.
- No code, answer files or project docs changed; lab VMs not touched. No test suite exists (critical).
