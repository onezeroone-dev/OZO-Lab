# Status: resume here

Last handoff: 2026-12-10

The lab's answer files, kickstart and preseed for the OZO Lab rework
(decisions, release order and cross-repo next steps:
`~/Git/Orchestrator/claude/global-projects/ozo-lab/`). Renamed from
`OZO-AD-Lab` on 2026-12-05; never create a new repo with that name. Everything
inside the AD VMs keeps "AD". Next release **v2.0.0** (D6), immutable (D8).

- **2026-12-10:** every pin raised to the newest versions (D21), and the lab
  configuration's delegations and passwords corrected (D20).
- **2026-12-09 (D16, D18, D19; Linny):** the Linux installer files are here.
  They refuse anything but a Hyper-V VM and add the ISO's SSH public key for
  root. Tried in nested guests, **not on Hyper-V**. `ozo-lab-customize-isos`
  builds their ISOs.
- **Build test, 2026-12-07/08:** a full AD lab built, each failure fixed
  (D11-D15 in [DECISIONS.md](DECISIONS.md)).

**Tests:** static `pwsh -NoProfile -File .\Tests\Invoke-Tests.ps1` and the 5.1
equivalent, 165/165 (2026-12-10); Linux `pwsh Tests/Invoke-LinuxTests.ps1`,
236 + 247 (2026-12-09). **Contesta hasn't audited** D18-D21's tests; before
them, green and sound.

## Blocker

None.

## Next steps

1. **PaulBlart: review D18 and D19's blocks** in `Builds/AlmaLinux` and
   `Builds/Debian` (the guards, the key blocks), and `extendedKeyUsage` on the
   mail relay's CA.
2. **Contesta: audit** D18 and D19's test cases (`g14`-`g33`, `d26`-`d41`,
   `key01`-`key11`) and the 11 new static tests (D20, D21).
3. **Linux suites, follow-ups:** copy the library's errexit rule to
   `Tests/Linux/AlmaLinux/kscheck.py` (Linny); give `Invoke-LinuxTests.ps1`
   tests, and require the suite's `SUMMARY: all checks passed` line (Pshelly);
   the library follow-ups PS-1 and PS-2 apply to the Debian lab file too.
4. **Pshelly, small:** the server's `$GalleryModules` installs OZOFiles before
   OZOLogger, so `Install-Module` may fetch the *latest* OZOLogger first
   (harmless while it equals the pin). Moving OZOLogger up might avoid it.
   Optional: extend the stray-write check to `setx /M` and the
   `Session Manager\Environment` registry key.
5. **Commela:** README, "The Linux installer files" ("Disks" and "First login"
   predate D18 and D19, and "First login" lacks `-PublicKeyPath`); the
   customizer's old name `ozo-ad-lab-customize-isos` (steps table, Release
   contents, evaluation terms); both installer files' comments.
6. **Next lab rebuild** (the human): read "exists after N tries" in the DC
   transcript (D14); check the client's final restart about 2 minutes after
   its first, that the task removed itself, and autologon (D15).
7. **Lawra, before release:** the README's CDDL sentence, and Linux names
   missing from its Trademarks list.
8. **The human:** take `Media/ozo-lab-files.jpg` (WRITEUP-JOURNAL.md).
9. **Release** (global STATUS): CHANGELOG dates, `merge-release`, v2.0.0; its
   SHA then goes into Implement-Prerequisites (step 2a).

## Done but unverified

- The raised pins and the corrected configuration in a real build.
- D14 and D15 in a real build; D13's nupkg path on the client.
- M3 (lab VMs reach the LAN through WinNAT) is **Inferred**; test in
  `~/Git/Orchestrator/claude/labs/ozo-linux-lab.md`.

## Open questions

- None. Not scheduled (Linny, outside scope): firewall off on both VMs
  (documented in SECURITY.md); DomainMode/ForestMode 7; `krbtgt` and
  Administrator moved out of `CN=Users`; `Remove-NTFSAccess` may have no
  effect; `netsh dhcp add securitygroups` runs twice.
