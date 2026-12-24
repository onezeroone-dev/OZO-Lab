# Lock root's password when the ISO's key is installed

Status: **Done** 2026-12-12. Built by Linny and proved in nested guests (DECISIONS D25).

Approved by the human, 2026-12-10. Built by Linny, 2026-12-12 (D25); proved in nested guests. The design was
**Inferred** before the build.

- Keep the early expiry as the first step after `set -e`: the safe default
  (PaulBlart's F4).
- Last in the key block, after `authorized_keys` is written, checked and
  logged: lock (`usermod -L root`), then un-expire (`chage -d <date>
  root`), in `chroot /mnt/sysroot` (AlmaLinux) or `/target` (Debian). PAM
  checks expiry, not the lock, so both are needed.
- Nested guests, both distros: key login works at once; `passwd` over SSH
  recovers; no key = unchanged; `su`, `cron`; console refused.
- Tests: `kscheck.py` and `pscheck.py` reject new `chage`/`usermod`, so
  they need a narrow exception. Cases: no key, damaged key or failed
  write = still expired; locked before the key is written fails; locked
  but still expired fails.
- Docs it makes false: both files' headers, OZO-Lab's README first login
  and D19, the Create-VMs and Customize-ISOs READMEs, FIRST-INSTALL.md.
  The refusal wording in FIRST-INSTALL.md is already out of date (D24).
- The nested harness may still be in `%TEMP%\ozo-lun` (`nest.sh`); the WSL
  distro Debian has QEMU now. The Linux suites take about 25 minutes.
- Commela: comments in both `.cfg` files and `run-tests.sh` headers wrap
  badly.
