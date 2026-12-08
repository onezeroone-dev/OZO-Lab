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
Contesta's final official run (2026-12-05) was **green and sound**: 92/92 on 7 and 5.1, exit 0. Her audit found the
`.clg` test passing vacuously outside git and the comment-pinning test;
Pshelly fixed both (the `.clg` test now skips unless the repo root is its
own git top level; a comma-decimal behaviour test replaced the comment pin),
added count > 0 guards to the AST loops, and made the runner warn about each
skipped test. PSSA on `Builds` gives only the 4 accepted findings.

## Blocker

None.

## Next steps

1. **Build test from the local `development` branch** (global STATUS step 1):
   the human hand-fills `C:\ozo-lab` from a `git archive` of this branch
   (commands: Implement-Prerequisites KNOWLEDGE.md, "Build test with a
   hand-filled lab folder") and rebuilds the AD lab. Checks on the new DC
   and client are in the global STATUS.md ("Rebuild-day checks"). Close the
   write-up's DFSN known issue if `Get-DfsnRoot` works.
2. **The human:** take `Media/ozo-lab-files.jpg` (Explorer, Details view,
   dark theme, of `C:\ozo-lab` after extracting) to replace
   `ozo-ad-lab-files.jpg`. Write-up changes are in
   `~/Git/Orchestrator/claude/global-projects/ozo-lab/WRITEUP-JOURNAL.md`.
3. **Release** (global STATUS step 3): set the CHANGELOG date (the
   `2026-Dec-05` rows are placeholders), `merge-release`, tag **v2.0.0**.
   This repo goes first; its commit SHA then goes into
   `ozo-lab-implement-prerequisites` (step 2a there).

## Done but unverified

- Nothing in `Builds/` has run in a VM since phase 2: stages, retries, the
  attempt counter, DFSN, DHCP, pins, the signature gate, the module cleanup,
  the time source, and the client gate and join.
- M3 (lab VMs reach the LAN through WinNAT) is **Inferred**. The test is in
  `~/Git/Orchestrator/claude/labs/ozo-linux-lab.md`.

- Before the v2.0.0 release: revisit every module and script pin in every OZO Lab script; the human is bringing the modules up to a new standard in a separate session, and most get a minor bump (2026-12-08).

## Open questions

- None for the human. Not scheduled (Linny, outside scope):
  - the firewall is off on both VMs (now documented in SECURITY.md);
  - DomainMode and ForestMode are 7;
  - `krbtgt` and Administrator are moved out of `CN=Users`;
  - `Remove-NTFSAccess` may have no effect;
  - `netsh dhcp add securitygroups` runs twice.
