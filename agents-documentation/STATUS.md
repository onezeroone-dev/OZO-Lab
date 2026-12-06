# Status: resume here

Last handoff: 2026-12-05

Part of the OZO Lab rework. Decisions and release order are in
`~/Git/Orchestrator/claude/global-projects/ozo-lab/OVERVIEW.md`, and the
cross-repo next steps are in that folder's `STATUS.md`. This repo was renamed
from `OZO-AD-Lab` on GitHub and locally on 2026-12-05. Never create a new
repo called `OZO-AD-Lab`, or GitHub's redirect breaks. Shared names are now
"OZO Lab". Everything inside the AD VMs keeps "AD": the `OZO AD Lab` ISO
folder, `C:\ProgramData\OZO AD Lab` and the task name.

On 2026-12-05 Linny did phase 2 step 2 here:
- the server build fixes (DFS Namespaces, DHCP pool .101-.254 and delayed
  start, stage markers with up to 3 retries per stage, ADWS wait, idempotent
  steps, the "IT AD Delegates" group fix);
- pinned Gallery installs and an Authenticode gate in both VMs (PaulBlart M2);
- the `.clg` removal and the `cpi:offlineImage` paths;
- an M3 security warning in the README;
- a first static test suite.

The consultant then pinned OZO 1.8.0 in both VM builds. Details:
[KNOWLEDGE.md](KNOWLEDGE.md), [DECISIONS.md](DECISIONS.md) D2-D6. The next
OZO-Lab release is **v2.0.0** (D6).

## Blocker

None.

## Next steps

1. **Step 3 (Pshelly, then Dinny):** Pshelly writes Dinny's client fixes in
   `Builds/Client/`: a domain-join readiness gate and fallback (put it before
   the Gallery installs in `Builds/Client/OZO AD Lab/oobesystem-synchronous.ps1`,
   around `:45`), the restart message, a fixed host name and the first-logon
   settings. The designs are in Dinny's section of
   `~/Git/Orchestrator/claude/global-projects/ozo-lab/REWORK-PHASE1-REVIEW.md`.
   Also add the DC time-source change (Linny, 2026-12-05, verified that
   the DC uses `VM IC Time Synchronization Provider` today). In stage 2,
   after promotion, check the current values first so a rerun changes
   nothing, then:
   - set `HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\TimeProviders\VMICTimeProvider`
     `Enabled` to 0;
   - run `w32tm /config /manualpeerlist:"time.windows.com,0x8 0.pool.ntp.org,0x8 1.pool.ntp.org,0x8" /syncfromflags:manual /reliable:yes /update`;
   - restart w32time and run `w32tm /resync /rediscover`.

   Whether UDP 123 gets out through WinNAT is unverified. Check it with
   `w32tm /stripchart /computer:time.windows.com /samples:3 /dataonly`; if
   NTP can't get out, leave the provider on. Linny reviews this part.
   While she's in the repo, she also confirms Linny's six M2 items (listed in
   KNOWLEDGE.md under M2) and extends `Tests/Static/OZO-Lab.Static.Tests.ps1`.
   Then Dinny reviews the client changes. Only one agent edits this repo at a
   time.
2. **PaulBlart** reviews three things:
   - the M2 implementation and the lab-folder ACL;
   - the L8 deviation: an attempt limit instead of unregistering the task in
     `finally`, because unregistering would stop retries (D2);
   - Linny's `linny` account design for the RPMBuild hosts
     (`~/Git/Orchestrator/claude/labs/ozo-linux-lab.md`, "Hardening after
     PaulBlart's M3").
3. **Step 4:** Commela (README, CHANGELOG with a v2.0.0 entry, comments,
   Acknowledgements), Lawra (licence lines, Microsoft media terms,
   SECURITY.md), then Contesta audits and runs `Tests/Invoke-Tests.ps1`.
4. Publish the `v2.0.0` release. Its tag must match `LabReleaseUri` in
   `ozo-lab-implement-prerequisites`.
5. **Rebuild the AD lab from scratch.** The human destroys the existing VMs,
   and we rebuild through the whole new flow. On the new DC, check:
   - `Get-WindowsFeature FS-DFS-Namespace` and `Get-DfsnRoot`;
   - `Get-DhcpServerv4Scope` (.101-.254) and `sc.exe qc DHCPServer`
     (`DELAYED`);
   - the stage markers and `C:\ProgramData\OZO AD Lab\oobesystem-synchronous.log`.

   If the DFSN check passes, close the write-up's DFSN known issue
   (WRITEUP-JOURNAL.md).

## Done but unverified

- Every behaviour change in `Builds/` is checked only by static tests
  (45/45 on PowerShell 7.6.10 and 5.1, exit 0, 2026-12-05). The same tests
  fail 23 times against the pre-change code. Nothing has run in a VM.
- The WinNAT-to-LAN reach (M3) is **Inferred**. To test it, run
  `nc -zv <rpmbuild-ip> 22` from a Linux lab VM, then check the source
  address in `journalctl -u sshd` on the RPMBuild host.

## Open questions

- None blocking.
- Linny listed these as outside scope; none is scheduled:
  - the firewall is off on both VMs;
  - DomainMode and ForestMode are 7;
  - `krbtgt` and Administrator are moved out of `CN=Users`;
  - `Remove-NTFSAccess` may have no effect;
  - `netsh dhcp add securitygroups` runs twice;
  - the sample contact "William Gates" in the configuration JSON (Lawra).
