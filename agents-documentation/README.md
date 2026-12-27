# Agent documentation: OZO Lab

The resource repo for the One Zero One (OZO) Lab. For the Active Directory lab: the unattended-install answer files (`Builds/{Windows Server,Windows Client}/Autounattend.xml`), the first-boot PowerShell scripts that turn a fresh Windows Server 2025 into the `contoso.com` domain controller (AD DS, DNS, DHCP, DFS, a share) and join a Windows 11 client to it, and the directory configuration (`ozo-ad-lab-configuration.json`: OUs, groups, users, delegations, GPOs). For the Linux lab: the AlmaLinux kickstart and the Debian preseed (`Builds/AlmaLinux`, `Builds/Debian`). Also the write-up's images. Its GitHub release is downloaded by OZO-Lab-Implement-Prerequisites and built into the ISOs by OZO-Lab-Customize-ISOs. It's what builds the human's live test lab (see `~/Git/Orchestrator/claude/labs/ozo-ad-lab.md`).

These files carry project state between sessions. They're written for an
agent, but they're readable by the operator. They're maintained by the
`handoff` skill.

## Reading order for a new session

1. [STATUS.md](STATUS.md): where things stand and what to do next. Start here.
2. [PLAN.md](PLAN.md): goals and milestones, done and pending.
3. [KNOWLEDGE.md](KNOWLEDGE.md): facts, commands, pitfalls and expertise.
4. [DECISIONS.md](DECISIONS.md): why things are the way they are.
5. [THREAT-MODEL.md](THREAT-MODEL.md): what is in and out of scope for security, and the accepted risks. Read it before a security review or a change to `SECURITY.md`.
6. [SOURCES.md](SOURCES.md): research references.
7. [LOG.md](LOG.md): session history, if you need more context.
8. [HISTORY.md](HISTORY.md): finished text moved out of STATUS.md, word for word.

Approved plans are kept in [plans/](plans/), named
`<project>-<subject>-plan-<variant>.md`.

## Other project docs

- [../README.md](../README.md): what the release is, how the builds work, installing the VMs; links the write-up at https://onezeroone.dev/ozo-lab-part-i-introduction/
- [../CHANGELOG.md](../CHANGELOG.md): release history (next release v2.0.0).
- [../SECURITY.md](../SECURITY.md): how to report a vulnerability, and the accepted risks.
- `../Builds/Windows Server/` and `../Builds/Windows Client/`: answer files and the `OZO AD Lab` folder copied to `C:\ProgramData\OZO AD Lab` during setup.
- `../Media/`: write-up images, including the architecture diagram (`ozo-lab-architecture.odg` source and `.jpg` export; `ozo-ad-lab-files.jpg` still awaits the human's replacement screenshot).
- Sibling repos (all in `~/Git/Orchestrator/`): OZO-Lab-Implement-Prerequisites (downloads this release), OZO-Lab-Customize-ISOs, OZO-Lab-Create-VMs.
- Lab notes shared across projects: `~/Git/Orchestrator/claude/labs/ozo-ad-lab.md` (the lab as built 2026-09-28, credentials policy, cold-start pitfalls).

## Contributors

Agents who have worked on this project, with their role. Each handoff adds
anyone new. Commela builds the credits in the repo's root README from this
list, so keep it accurate and don't remove past contributors.

- Claude (consultant): onboarding setup and coordination
- Pshelly: PowerShell expert; onboarding plan; client fixes, DC time source and review fixes; time-source warning and attempt-counter fixes (2026-12-05)
- Linny: server build review (DFSN, DHCP, robustness); server build fixes, pinned installs, signature gate, static test suite (2026-12-05); DC checks of the v2.0.0 and v2.1.0 builds and the ABE behaviour test (2026-12-19); DC and Linux VM checks of the 2.1.1 build (2026-12-24)
- PaulBlart: security review; L8 closure and SECURITY.md review (2026-12-05)
- PaulBlart, Claude (consultant) (2026-12-26): the member threat model, [THREAT-MODEL.md](THREAT-MODEL.md), drafted with the code open, checked against the code and agreed with the human
- PaulBlart, Commela (2026-12-26): security review of the Windows builds; `SECURITY.md`, README and record corrections
- Dinny: client build and operator-experience review; review of the client fixes; the OZO Lab architecture diagram (2026-12-05)
- Commela: documentation and comment review; README, CHANGELOG, help and comments for v2.0.0 (2026-12-05)
- Contesta: test audit and independent runs; static suite audit, green and sound (2026-12-05); D13-D15 mutation audit (2026-12-08); 2.1.1 pre-release run and pin mutants (2026-12-24)
- Lawra: licensing and Microsoft media review; licence and terms wording, SECURITY.md (2026-12-05)
- Linny, Pshelly, Commela, PaulBlart, Contesta (2026-12-09): the Linux lab's kickstart and preseed, their suites and wrapper, docs, security review, official run
- Linny, Pshelly, PaulBlart, Contesta, Commela, Claude (consultant) (2026-12-10): the Linux installers' security fixes and nested installs, raised pins and new tests, security review, audits, documentation pass, coordination
- Lawra, Commela (2026-12-13): pre-release legal pass (CDDL paragraph, Linux and MariaDB trademark lines, D26) and its house-style edit
- Pshelly, Commela, Contesta, Claude (consultant) (2026-12-19): the ABE fix (D28) and the tests closing Contesta's gaps; its wording; three audits ending green and sound; the v2.1.0 release
