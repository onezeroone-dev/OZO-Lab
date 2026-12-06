# Status: resume here

Last handoff: 2026-12-05

Part of the OZO Lab rework (decisions and release order:
`~/Git/Orchestrator/claude/global-projects/ozo-lab/OVERVIEW.md`; cross-repo
next steps: that folder's `STATUS.md`). This repo was renamed from
`OZO-AD-Lab` on 2026-12-05. Never create a new repo called `OZO-AD-Lab`.
Everything inside the AD VMs keeps "AD": the `OZO AD Lab` ISO folder,
`C:\ProgramData\OZO AD Lab` and the task name. The next release is
**v2.0.0** (D6). Immutable releases are on (D8).

Phase 2 step 4 (documentation, licensing, reviews) is done here:
- **Pshelly:** the time-source write only warns; a corrupted stage
  attempt counter now stops the retries instead of looping (PaulBlart's L8
  follow-up). PaulBlart closed L8 (D2).
- **Commela:** README, CHANGELOG v2.0.0 rows, comments and help,
  Acknowledgements (including the Sonic Healthcare thanks).
- **Lawra:** licence and Microsoft-terms wording, SECURITY.md (reviewed by
  PaulBlart). Sample contact is now Avery Example (D10).
- **Dinny:** the new architecture diagram, `Media/ozo-lab-architecture.*`
  (D9).

**Tests (static only):** `pwsh -NoProfile -File .\Tests\Invoke-Tests.ps1`,
and the same with `powershell.exe -NoProfile -ExecutionPolicy Bypass -File`.
Both gave 92/92, exit 0, on 2026-12-05. PSSA on `Builds` gives only the 4
accepted findings. Contesta hasn't audited the suite yet.

## Blocker

None.

## Next steps

1. **Contesta:** audit and official run of `Tests/Invoke-Tests.ps1` on 7 and
   5.1. The suite is static only: nothing exercises behaviour until the
   rebuild. Run her only when no other agent is editing this repo.
2. **At release (global OVERVIEW.md, release order):** set the CHANGELOG
   date (the `2026-Dec-05` rows are placeholders), then tag v2.0.0. Its
   commit SHA goes into `ozo-lab-implement-prerequisites` (step 2a there).
3. **The human:** take `Media/ozo-lab-files.jpg` (Explorer, Details view,
   dark theme, of `C:\ozo-lab` after extracting) to replace
   `ozo-ad-lab-files.jpg`. Write-up changes are in
   `~/Git/Orchestrator/claude/global-projects/ozo-lab/WRITEUP-JOURNAL.md`.
4. **Rebuild the AD lab from scratch.** The human destroys the VMs. Checks
   on the new DC and client are in the global STATUS.md ("Rebuild-day
   checks"). Close the write-up's DFSN known issue if `Get-DfsnRoot` works.

## Done but unverified

- Nothing in `Builds/` has run in a VM since phase 2: stages, retries, the
  attempt counter, DFSN, DHCP, pins, the signature gate, the module cleanup,
  the time source, and the client gate and join.
- M3 (lab VMs reach the LAN through WinNAT) is **Inferred**. The test is in
  `~/Git/Orchestrator/claude/labs/ozo-linux-lab.md`.

## Open questions

- None for the human. Not scheduled (Linny, outside scope):
  - the firewall is off on both VMs (now documented in SECURITY.md);
  - DomainMode and ForestMode are 7;
  - `krbtgt` and Administrator are moved out of `CN=Users`;
  - `Remove-NTFSAccess` may have no effect;
  - `netsh dhcp add securitygroups` runs twice.
