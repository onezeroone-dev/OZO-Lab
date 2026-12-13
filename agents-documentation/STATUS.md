# Status: resume here

Last handoff: 2026-12-12

The lab's answer files, kickstart and preseed for the OZO Lab rework
(decisions, release order and cross-repo next steps:
`~/Git/Orchestrator/claude/global-projects/ozo-lab/`). Renamed from
`OZO-AD-Lab` on 2026-12-05; never create a new repo with that name. Everything
inside the AD VMs keeps "AD". Next release **v2.0.0** (D6), immutable (D8).

- **2026-12-12 (D25; Linny):** with the ISO's key installed, root's password
  is replaced by `!` (`usermod -p '!'`) and its expiry lifted (`chage -d -1`);
  without a key, as before. PaulBlart: sound, his L1 and L2 closed.
- **2026-12-12, second Hyper-V install** (results in the global
  `FIRST-INSTALL.md`): Debian passes every check, D24 and D25 included.
  AlmaLinux passes every check **only with `ip=` added to the boot line by
  hand**: without DHCP on `OZO Lab NAT` (DC off) its installer can't reach the
  repo. The fix is in `OZO-Lab-Customize-ISOs`, not here.
- **2026-12-10 (D24):** both installers find the OS disk by SCSI LUN 0, now
  also after `udevadm settle`. On Hyper-V the OS disk moved between `sda`,
  `sdb` and `sde` across cold starts and always booted.

**Tests:** static `pwsh -NoProfile -File .\Tests\Invoke-Tests.ps1` and the 5.1
equivalent, 220/220; Linux `pwsh -NoProfile -File ./Tests/Invoke-LinuxTests.ps1`,
307 + 314, about 27 minutes. **Contesta, 2026-12-12: green with gaps**, no
defects, every gap Low (mutants in LOG.md).

## Blocker

None here. AlmaLinux's ISO needs the Customize-ISOs fix and a rebuild.

## Next steps

1. **Linny, small (Contesta's Low gaps, tests only):** AlmaLinux self-test
   `key32` (the single un-expiry wrapped in `if grep -qw ozo.unexpire
   /proc/cmdline; then ...; fi`, expect the policy failure) and optionally
   `key33` (`if true`); `is_settle` (`kscheck.py` ~:2020, `pscheck.py` ~:1693)
   to require depth 0, reject a trailing `&` and `-E`/`--exit-if-exists`, one
   case each. Also: `KNOWLEDGE-ALMALINUX.md:57` from Inferred to Verified
   (2026-12-12, Hyper-V, DC off, the `ip=` line worked). Optional: log the
   chosen disk on success in both guards, so each install records its name.
   Then Contesta reruns.
2. **Commela:** comments in both `.cfg` key sections, D25 and the
   `run-tests.sh` headers (new wording; the plan noted bad wrapping), and the
   README test-time sentence. README/KNOWLEDGE mustn't suggest `usermod -U`
   (it exits 0 but doesn't unlock).
3. **Next lab rebuild** (the human): read "exists after N tries" in the DC
   transcript (D14); check the client's final restart, that the task removed
   itself, and autologon (D15).
4. **Lawra, before release:** the README's CDDL sentence, Linux names missing
   from its Trademarks list, and a hand-over note for the Linux ISOs.
5. **The human:** take `Media/ozo-lab-files.jpg` (global
   `writeup-drafts/README.md`).
6. **Release** (global STATUS): CHANGELOG dates (a v2.0.0 row dated
   2026-Dec-12 was added early; fix the date at release), `merge-release`,
   v2.0.0; its SHA then goes into Implement-Prerequisites (step 2a).

## Done but unverified

- The raised pins and the corrected configuration in a real build.
- D14 and D15 in a real build; D13's nupkg path on the client.
- M3 (lab VMs reach the LAN through WinNAT) is **Inferred**; test in
  `~/Git/Orchestrator/claude/labs/ozo-linux-lab.md`.
- D24 at the installer stage: each Hyper-V install chose `sda`, so no install
  yet shows the guard choosing a disk with another name (nested guests did).

## Open questions

- None. Not scheduled (Linny, outside scope): firewall off on both VMs
  (documented in SECURITY.md); DomainMode/ForestMode 7; `krbtgt` and
  Administrator moved out of `CN=Users`; `Remove-NTFSAccess` may have no
  effect; `netsh dhcp add securitygroups` runs twice.
