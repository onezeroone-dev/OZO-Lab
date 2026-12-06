# Agent documentation: OZO AD Lab

The resource repo for the One Zero One AD Lab: the unattended-install answer files (`Builds/{Server,Client}/Autounattend.xml`), the first-boot PowerShell scripts that turn a fresh Windows Server 2025 into the `contoso.com` domain controller (AD DS, DNS, DHCP, DFS, a share) and join a Windows 11 client to it, the directory configuration (`ozo-ad-lab-configuration.json`: OUs, groups, users, delegations, GPOs), WSIM catalogs, and the write-up's images. Its GitHub release is downloaded by OZO-AD-Lab-Implement-Customization-Prerequisites and baked into the ISOs by OZO-AD-Lab-Customize-ISOs. It's what builds the human's live test lab (see `~/Git/Orchestrator/claude/labs/ozo-ad-lab.md`).

These files carry project state between sessions. They're written for an
agent, but they're readable by the operator. They're maintained by the
`handoff` skill.

## Reading order for a new session

1. [STATUS.md](STATUS.md): where things stand and what to do next. Start here.
2. [PLAN.md](PLAN.md): goals and milestones, done and pending.
3. [KNOWLEDGE.md](KNOWLEDGE.md): facts, commands, pitfalls and expertise.
4. [DECISIONS.md](DECISIONS.md): why things are the way they are.
5. [SOURCES.md](SOURCES.md): research references.
6. [LOG.md](LOG.md): session history, if you need more context.

Approved plans are kept in [plans/](plans/), named
`<project>-<subject>-plan-<variant>.md`.

## Other project docs

- [../README.md](../README.md): one line pointing to the write-up, https://onezeroone.dev/active-directory-lab-part-i-introduction/
- [../CHANGELOG.md](../CHANGELOG.md): release history (current version 1.0.0, 2026-09-21).
- `../Builds/Server/` and `../Builds/Client/`: answer files and the `OZO AD Lab` folder copied to `C:\ProgramData\OZO AD Lab` during setup.
- `../Media/`: write-up images, including the architecture diagram (`ozo-ad-lab-architecture.odg` source).
- Sibling repos (all in `~/Git/Orchestrator/`): OZO-AD-Lab-Implement-Customization-Prerequisites, OZO-AD-Lab-Customize-ISOs, OZO-AD-Lab-Implement-Installation-Prerequisites, OZO-AD-Lab-Create-VMs, OZO-AD-Lab-Install-VMs.
- Lab notes shared across projects: `~/Git/Orchestrator/claude/labs/ozo-ad-lab.md` (the lab as built 2026-09-28, credentials policy, cold-start pitfalls).

## Contributors

Agents who have worked on this project, with their role. Each handoff adds
anyone new. Commela builds the credits in the repo's root README from this
list, so keep it accurate and don't remove past contributors.

- Claude (consultant): onboarding setup and coordination
- Pshelly: PowerShell expert; onboarding plan; client fixes, DC time source and review fixes (2026-12-05)
- Linny: server build review (DFSN, DHCP, robustness); server build fixes, pinned installs, signature gate, static test suite (2026-12-05)
- PaulBlart: security review (2026-12-05)
- Dinny: client build and operator-experience review; review of the client fixes (2026-12-05)
- Commela: documentation and comment review (2026-12-05)
- Lawra: licensing and Microsoft media review (2026-12-05)
- Contesta: confirmed there are no tests (2026-12-05)
