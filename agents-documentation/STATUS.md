# Status: resume here

Last handoff: 2026-12-05

Part of the OZO Lab rework (decisions and release order:
`~/Git/Orchestrator/claude/global-projects/ozo-lab/OVERVIEW.md`; cross-repo
next steps: that folder's `STATUS.md`). This repo was renamed from
`OZO-AD-Lab` on 2026-12-05. Never create a new repo called `OZO-AD-Lab`.
Everything inside the AD VMs keeps "AD": the `OZO AD Lab` ISO folder,
`C:\ProgramData\OZO AD Lab` and the task name. The next release is
**v2.0.0** (D6). Immutable releases are on (D8).

Phase 2 code work is done and reviewed (2026-12-05):
- **Linny:** the server build fixes, pinned installs and signature gate
  (M2).
- **Pshelly:** the client fixes (readiness gate, fallback join, restart
  message, first-logon policies), the DC time source, the module cleanup,
  and the review fixes from Linny, Dinny and PaulBlart.
- **The client host name** stays Windows Setup's choice, so any number of
  clients can be built from one ISO (D7).

Details are in [KNOWLEDGE.md](KNOWLEDGE.md) and [DECISIONS.md](DECISIONS.md).

**Tests (static only):** `pwsh -NoProfile -File .\Tests\Invoke-Tests.ps1`,
and the same with `powershell.exe -NoProfile -ExecutionPolicy Bypass -File`.
Both gave 86/86, exit 0, on 2026-12-05. PSSA on `Builds` gives only the 4
accepted findings: the public lab password twice and `dc.contoso.com` twice.
Contesta hasn't audited the suite yet.

## Blocker

None.

## Next steps

1. **Pshelly, small fix:** in `Builds/Server/OZO AD Lab/oobesystem-synchronous.ps1`,
   `Set-OZOLabTimeSource`'s "NTP doesn't get out" branch still has an
   unwrapped `Set-ItemProperty ... VMICTimeProvider Enabled=1`. Wrap it in a
   Try/Catch that only warns, so the stage never fails over time. Add a test
   and rerun the suite.
2. **Commela:**
   - Write the full README from her phase 1 outline, folding in the
     existing "Security warning" and "Tests" sections.
   - Add a CHANGELOG v2.0.0 entry.
   - Add an `## Acknowledgements` section that credits the consultant and the
     Contributors in [README.md](README.md).
   - Polish the comments.
   - Cover these in the README:
     - after the client restarts, sign in through "Other user" as
       `CONTOSO\Administrator` or a lab user, not the local Administrator
       the sign-in screen offers;
     - the two restart messages, `shutdown /a`, and the manual
       `Add-Computer -DomainName contoso.com -Credential CONTOSO\Administrator -Restart`;
     - starting both VMs together is fine, because the client waits up to
       45 minutes for the DC;
     - the first-logon policies;
     - the DC time source and its NAT fallback;
     - Windows SIM regenerates the `.clg` catalogs, which are no longer
       shipped;
     - an optional RSAT one-liner (untested):
       `Get-WindowsCapability -Online -Name Rsat.ActiveDirectory* | Add-WindowsCapability -Online`.
3. **Lawra:** licence and copyright lines (`Copyright (C) 2025-2026 Andy Lievertz`,
   GPL-2.0-only), Microsoft media terms, SECURITY.md, and merging her
   accepted-risk wording with PaulBlart's. Her open item: the sample contact
   "William Gates" in the configuration JSON.
4. **Contesta:** audit and official run of `Tests/Invoke-Tests.ps1`. The
   suite is static only: nothing exercises behaviour until the rebuild.
5. **At release (global OVERVIEW.md, release order):** tag v2.0.0. Its
   commit SHA then goes into `ozo-lab-implement-prerequisites` (step 2a
   there).
6. **Rebuild the AD lab from scratch.** The human destroys the VMs. Checks
   on the new DC and client are listed in the global STATUS.md ("Rebuild-day
   checks"). Close the write-up's DFSN known issue if
   `Get-DfsnRoot` works.

## Done but unverified

- Nothing in `Builds/` has run in a VM since phase 2: stages, retries, DFSN,
  DHCP, pins, the signature gate, the module cleanup, the time source, and
  the client gate and join.
- M3 (lab VMs reach the LAN through WinNAT) is **Inferred**. The test is in
  `~/Git/Orchestrator/claude/labs/ozo-linux-lab.md`.

## Open questions

- None for the human. Not scheduled (Linny, outside scope):
  - the firewall is off on both VMs;
  - DomainMode and ForestMode are 7;
  - `krbtgt` and Administrator are moved out of `CN=Users`;
  - `Remove-NTFSAccess` may have no effect;
  - `netsh dhcp add securitygroups` runs twice.
