# Status: resume here

Last handoff: 2026-12-05

Part of the OZO Lab rework (decisions and release order in
`~/Git/Orchestrator/claude/global-projects/ozo-lab/OVERVIEW.md`). This repo will be
**renamed `OZO-Lab` on GitHub at release time** (release order step 3), not
before: the frozen Gallery script `ozo-ad-lab-implement-customization-prerequisites`
finds this repo's zipball folder by the old name. Never create a new repo
called `OZO-AD-Lab` afterwards, or GitHub's redirect breaks. Shared names
change to "OZO Lab"; everything inside the AD VMs keeps "AD" (the `OZO AD Lab`
ISO folder, `C:\ProgramData\OZO AD Lab`, the task name).

Phase 1 read-only reviews were done on 2026-12-05 (Linny: server build; Dinny:
client build; Commela: docs; Lawra: licensing; Contesta: no tests). Full
findings: `~/Git/Orchestrator/claude/global-projects/ozo-lab/REWORK-PHASE1-REVIEW.md`.
Nothing in this repo has changed. There is still no test suite (critical).

## Blocker

None. Phase 2 work here waits on the human's choices below.

## Next steps

1. Ask the human the open questions below; record answers in DECISIONS.md.
2. Linny fixes the server build (each is in the review, with line numbers):
   install `FS-DFS-Namespace` and make `New-DfsnRoot` idempotent (probable
   cause of the write-up's known issue); DHCP pool to .101-.254 (today .11-.254);
   DHCP delayed start; stage markers, ADWS wait and idempotent steps; the
   duplicate "IT AD Delegates" group in the configuration JSON. Confirm the
   DFSN cause on the next DC boot: `Get-WindowsFeature FS-DFS-Namespace`,
   `Get-Service Dfs`, `C:\ProgramData\OZO AD Lab\oobesystem-synchronous.log`.
3. Pshelly writes the client's domain-join readiness gate and fallback
   (Dinny's design), and a static Pester suite (JSON, XML and script parse
   checks; no lab needed).
4. At the rename: remove the two Windows SIM `.clg` catalogs from `WIM/`
   (Lawra) and ignore `WIM/*/*.clg`; update `cpi:offlineImage` paths to
   `c:/ozo-lab/...`; Commela writes the full README (her outline) with the
   licence, trademark, Microsoft media and public-credentials statements;
   Acknowledgements heading (missing today).
5. Rebuild the AD lab on `ZA-XPS-8940` to verify the build fixes.

## Done but unverified

- Nothing changed in this repo.

## Open questions

- Committed lab passwords: accepted risk for a public teaching lab, or
  prompt/randomise them? PaulBlart should review first (firewall off on both
  VMs, unpinned Gallery installs run as admin at build time, Base64 is not
  protection). Only the human can accept the risk.
- DHCP pool: change the script to .101-.254 (recommended) or the documents?
- Client: fixed host name (`client`), first-logon friction settings, and
  logging on as `CONTOSO\Administrator` rather than the local account?
- Keep the firewall off (lab shortcut) or on with rule groups (a GPO lesson)?
- Replace the sample contact "William Gates" in the configuration JSON with
  an obviously fictional persona (Lawra)?
