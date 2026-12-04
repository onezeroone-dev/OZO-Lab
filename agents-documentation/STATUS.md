# Status: resume here

Last handoff: 2026-12-04

Onboarding. The repo was read for the first time with agents on 2026-12-04 and an onboarding plan was written ([plans/ozo-ad-lab-onboarding-plan-1.md](plans/ozo-ad-lab-onboarding-plan-1.md)). No code, answer files or project docs were changed, and the lab VMs weren't touched. Early observations (unverified) are in [KNOWLEDGE.md](KNOWLEDGE.md). Security-relevant: lab passwords are committed in plain text (DSRM password in the server first-boot script, the domain-join credential in the client answer file, every lab user's password in the configuration JSON). That appears deliberate for a public teaching lab, but needs PaulBlart's review and the human's explicit risk decision. There is no automated test suite, which is a critical gap.

## Blocker

None.

## Next steps

1. Finish M1: follow section (a) of the onboarding plan. Read the write-up from https://onezeroone.dev/active-directory-lab-part-i-introduction/ (especially the Architecture page) and answer the open questions with the human.
2. Ask the human whether PaulBlart should review the committed lab credentials and the build's security posture now (plan, Teammates), and record the human's decision in DECISIONS.md.
3. M2: Pshelly's code review of the four build scripts, plan section (b). Ask Linny about the DHCP cold-start race fix at the same time.
4. M4: build the static Pester suite (JSON, XML and script checks), plan section (d); it needs no lab.
5. M3: Commela's pass, plan section (c).

## Done but unverified

- Nothing executable changed. PSScriptAnalyzer baseline in KNOWLEDGE.md was run 2026-12-04.

## Open questions

- Are the committed lab passwords an accepted, deliberate choice (they're also published on the write-up)? Only the human can accept that risk.
- What consumes `ozo-ad-lab-configuration.json`? No script in the Orchestrator workspace references it; presumably `ozo-ad-manage-directory-objects` and `ozo-ad-manage-delegations` (installed on the DC by the first-boot script) are run by hand per the write-up.
- Should the DHCP cold-start race (lab notes) be fixed here, for example by setting the DHCP Server service to delayed start?
- The CHANGELOG mentions Linux automation scripts and `dnf-automatic`, but no Linux files remain. Should the CHANGELOG say when they were removed?
