# Session log

Newest first. Use 3–6 lines per session.

## 2026-12-26, sixth session (Windows builds reviewed; `SECURITY.md`; `C:\Share`)

Agents: the consultant, PaulBlart (review), Commela (documents).
- PaulBlart, round one on the Windows builds: no critical, high or medium; L1 (OZOFiles brings in the newest OZOLogger until the build removes it), I1, I2 noted in THREAT-MODEL.md. Report in Orchestrator `claude/reviews/`.
- Commela: `SECURITY.md`, `README.md` and record slips. Static suite 229 passed, exit 0 (7).
- The human: `C:\Share` closed to domain users below the top folder is intended (D30); `icacls` on the lab DC confirms it.
- The consultant's mistake, undone: the Orchestrator paths in THREAT-MODEL.md were taken out and put back the same day: they are there by design (`~/Git/Orchestrator/claude/reviews/2026-12-25-paulblart-threat-model-inheritance.md`).

## 2026-12-26 (consultant: member threat model agreed)

- Agents: the consultant; PaulBlart (drafted the file and its report earlier the same day).
- The member threat model agreed with the human, choice by choice (D29): tier Published; the pass-through disk accepted; D3 moved out of the risk table; Debian's HTTP security source Low, checked on the lab VM.
- Wording fix by the consultant: only administrators can change the DC's `C:\ProgramData\OZO AD Lab` (Users may read it; server `oobesystem-synchronous.ps1:574`).
- Documentation only: no code changed, no suite run. The new file is ASCII; links checked.

## 2026-12-23 to 2026-12-24 (2.1.1: OZOFiles 1.4.0 pin)

- **Released v2.1.1** (2026-12-24, PR #7, squash `a3c9e77`, https://github.com/onezeroone-dev/OZO-Lab/releases/tag/v2.1.1);
  also switched to GPL-3.0-only (LICENSE, README, CHANGELOG). `development` rebuilt.

Agents: the consultant, Linny (post-build checks), Contesta (pre-release run).
- DC pin OZOFiles 1.3.0 -> 1.4.0 (`d522c1e`; the human's decision). The human
  rebuilt both labs from it; Linny: no fault, the 1.9.1 unpinned-OZO warning
  gone (`claude/labs/ozo-ad-lab-history.md`, "2026-12-24 build checks").
- Contesta at `d63db58`: green and sound, 229/229 on 7.6.11 and 5.1, exit 0.
  Pin mutants M1-M8, 7 killed; M7 (a well-formed but unpublished pin typed the
  same in script and README) survives: only a build or an optional live
  Gallery-existence test could catch it. Not tested (Low, optional): module
  pins against each other's requirements (OZOFiles 1.4.0 needs OZOLogger 1.1.0+).

## 2026-12-19 (README credit: Claude only)

Agents: the consultant, Commela (README edit), Lawra (wording review).
- Acknowledgements in the root README now credits Claude (Anthropic) and Claude Code only,
  not individual agents (the human's decision; wording rules in Orchestrator
  `claude/agents/commela.md`). Contributors below stays the internal record.
- Documentation only; no tests run. Before a release, check the credit's versions
  ("Version N was" versus "and later") still match.

## 2026-12-19 (consultant, Linny: DHCP after a cold start)

- Agents: the consultant, Linny.
- Linny's three cold starts: not a fault. DHCPServer's delayed start brings it up about 140 s after boot; a client started at the same time gives up at about 133 s and heals itself about 7.5 minutes after boot. Detail: KNOWLEDGE.md, "DHCP after a cold start".
- The human chose option 1 (no build change; start the DC first). Cold-start checklist updated in `claude/labs/ozo-ad-lab.md`.

## 2026-12-19 (consultant: v2.1.0 rebuild checked; ABE verified)

- Agents: the consultant, Linny (DC; ABE test), Pshelly (client).
- The human rebuilt the AD lab from the Gallery (Implement-Prerequisites 1.0.2, its D32 verified: no "Create Directory" prompts) and ran the directory-objects and delegations steps.
- Linny, DC: v2.1.0 files (SHA-256 of the `git archive` form; raw LF blobs differ), pins only (OZO 1.10.0, OZOFiles 1.3.0, OZOStrings 1.5.0, scripts 1.0.1 and setup 1.1.0), every stage once, no 1001 event, 20 MB log; directory 0 misses (44 OUs with Domain Controllers, 24 users, 141 groups, 26 GPOs, 40/40 delegations, 45 GPO permissions); ABE on and surviving a Dfs restart and a reboot; dcdiag DFSREvent and SystemLog build-window noise only. New: "Removing unpinned version 1.9.1 of OZO" (KNOWLEDGE.md).
- Pshelly, client `WIN-TQOMHMJBEKF`, 172.16.1.101: v2.1.0 files, pins only (OZO 1.10.0, OZOLogger 1.2.1), no 1001, 20 MB log, `Add-Computer` fallback join again, D15 final-restart task ran and deleted itself. The setup's `ozo-messages.dll` is unsigned (built locally, **Inferred**).
- ABE behaviour test with a standing fixture (KNOWLEDGE.md): works. DHCPServer Stopped after the cold start again (STATUS step 1). No build fault: no v2.1.1.

## 2026-12-19 (consultant: v2.1.0 released)

- Agents: the consultant, Pshelly (ABE fix D28; tests), Commela (wording), Contesta (three runs).
- The human: the DC directory was empty because the optional steps weren't run (no defect); fold ABE into v2.1.0, keep release first with the fix non-fatal.
- Contesta: 220 green with gaps (pins; mutants P1-P10, README drift survived) -> gaps filled -> 229 green with gaps (A1-A21, P8-P9b, R1-R7; A20 survived) -> fixed -> **229/229 green and sound at 08f1ced** (E0-E16; E14 survived, below). Mutant definitions are in her reports as summarised here; next time keep a list in `Tests/` or here.
- **Released v2.1.0:** PR #6, squash `5cdc0b7`, https://github.com/onezeroone-dev/OZO-Lab/releases/tag/v2.1.0. `development` rebuilt from `main`.
- Open, Low (Pshelly, next cycle): E14, no test checks `New-DfsnRoot`'s arguments (`-Type DomainV2`, path, target, `-ErrorAction Stop`); the client D15 scheduled-task stubs still use "stub only when missing" (dead code on Windows; inconsistent only).

## 2026-12-19 (consultant: public-path rebuild checked; release-first order)

- Agents: the consultant, Linny (DC), Pshelly (client).
- The human rebuilt the AD lab from the Gallery scripts and the write-up; Implement-Prerequisites 1.0.1 downloaded v2.0.0 (`fa926cf`), so the build has v2.0.0 pins. Linny and Pshelly, read-only: both VMs match tag v2.0.0 by SHA-256, exact pins, signatures valid, every stage done, DFS root after 27 tries.
- Found: ABE off on `\\contoso.com\Share` (KNOWLEDGE.md); event-log setup 1.0.1's false "OZOLogger not available" (fixed in 1.1.0); DC directory unpopulated though the human ran the optional steps (asked).
- The human chose release first, then rebuild (D27); plan updated. Linux twins not installed (ISO access; global OZO Lab STATUS step 6).

## 2026-12-18 (consultant: build pins bumped for v2.1.0)

- Agents: the consultant.
- Plan `plans/ozo-lab-build-pins-plan-1.md` approved by the human: DC pins OZO 1.10.0, OZOFiles 1.3.0, OZOStrings 1.5.0 (new), the two AD scripts 1.0.1; client OZO 1.10.0; both event-log setup 1.1.0; NTFSSecurity held at 4.2.6. Static test requirements table, README pin table, CHANGELOG 2.1.0 rows.
- Static suite 220/220 on 7 and 5.1. The builds already treat a nonzero exit from the event-log setup script as warn (DC) or error (client), so no logic changed.
- The human chose to rebuild the VMs (not delete the dev modules) and does the rebuild; next is plan step 2.

## 2026-12-13 (consultant: v2.0.0 released)

- Agents: the consultant.
- CHANGELOG: every 2.0.0 row dated 2026-Dec-13 (the human). PR #5 squash-merged (merge commit `fa926cf2b1cc5788b359ee3642ac100ddc12e09f`); release v2.0.0 (immutable): https://github.com/onezeroone-dev/OZO-Lab/releases/tag/v2.0.0. `development` rebuilt from `main`.

## 2026-12-13 (consultant: pre-release legal pass; handoff)

- Agents: the consultant, Lawra, Commela.
- Lawra (global STATUS step 7): README CDDL paragraph rewritten to match the builds (AlmaLinux prebuilt kmod from zfsonlinux.org, `cfg:341-355`; Debian `zfs-dkms`, `cfg:277-282`); AlmaLinux, Debian, Linux and MariaDB trademark lines added (D26). Commela: plain-language pass (DKMS spelled out, "kABI-tracking kmod" dropped); Lawra confirmed the meaning holds.
- The human: no rename of "OZO Linux Lab" (a description), no registered-trademark sign (README stays pure ASCII). Static suite 220/220, exit 0, after both edits.

## 2026-12-13 (consultant: full lab rebuild verified)

- Agents: the consultant, Linny.
- The human rebuilt `C:\ozo-lab` and all four lab VMs from the development scripts. Linny: Linux twins round 5, every check passed (global FIRST-INSTALL.md). Consultant, PowerShell Direct read-only: D14 26 tries; D15 passed; DC services, DFS root, one version per pinned module; client joined, TPM and Secure Boot (global STATUS step 6).

## 2026-12-13 (consultant: handoff; disk-log gaps closed)

- Agents: the consultant, Linny, Contesta.
- Linny closed Contesta's three Low gaps and both optional items (entry below); Contesta's fourth audit green and sound, mutant IDs in her entry.
- Consultant: KNOWLEDGE-ALMALINUX's log-line hypothesis now Verified (FIRST-INSTALL.md round 4: `program.log`, `journal.log`, `ks-script-*.log`); "(sub only)" in the AlmaLinux self-test header (comment only, `sh -n` passes, LF kept).
- Next: the human rebuilds `C:\ozo-lab` and all four lab VMs fresh.

## 2026-12-12 (Contesta: fourth audit, Linny's disk-log gap fixes)

- Static `Invoke-Tests.ps1` 220/220 on 7.6.11 and 5.1.26100 (Pester 6.2.0), exit 0. Linux `Invoke-LinuxTests.ps1` (WSL AlmaLinux-10 Python 3.12.16, Debian Python 3.13.5): self-tests 319/319 and 326/326, both files pass, exit 0. **Green and sound**, with two notes. Nothing tests the KNOWLEDGE files; the consultant's edit needs no run.
- Mutants, my own driver (each on HEAD's checkers and on the new ones). HEAD killed none of these; the new checkers killed LA1 (`|| :` dropped; full and closed stderr both report it), LA2 (`|| exit 1`), LA3 (logged before the `cat`), LA8 (`cat ... || :`; this was also a gap before), LD2, LD4 (in the loop), LD5 (`-t other`), LD7 (no tag), LD9 (line twice), LD13c (only a failed `bootdev` ignored; killed only by the new run where just `bootdev` fails), LD14 (`-t ozo-guard-x`). LD1 survives (equivalent). LA10 (`exec 2>&-` before the line) is killed by the existing log check.
- Hollow-test hunt, none found. Debug copy of kscheck on the real file: full and closed both exit 0 and choose `sda`; with a folder for DISK_FILE the guard exits 1 with `disk.cfg: Is a directory` at the `cat` line, so it fails for the right reason. The once-only and tag checks run only after a chosen-disk line has been found, so they can't pass with no lines. The 8 cases with more context give byte-identical broken files to HEAD's first-match `sub`.
- Notes, Low, Linny's, optional: (1) AlmaLinux has no once-only check, so LA9 (log line twice) survives; nothing claims it should (Linny's "duplicated line" holds for Debian only). (2) The pscheck tag regex `^(?:-\S+ )*-t ozo-guard ` rejects valid `logger --tag ozo-guard`, `-tozo-guard` and `-p user.notice -t ozo-guard` (probes P2-P4). It fails loudly, so it's over-strict rather than hollow; `-i -t ozo-guard` is accepted (P1).
- Driver and logs: `%TEMP%\contesta-ozolab4`. I changed only this entry and STATUS's test line in the repo, and touched no VM.

## 2026-12-12 (Linny: Contesta's disk-log gaps, STATUS step 1)

- Tests and checkers only; neither `.cfg` changed. kscheck: the guard runs with standard error on `/dev/full` and closed (must exit 0, not wait, choose `sda`), and with `/tmp/ozo-disk.cfg` unwritable (must stop, log nothing). pscheck: the chosen-disk line logged exactly once and with `-t ozo-guard`; a run where only the `grub-installer/bootdev` `debconf-set` fails (must stop, log nothing); a `logger` that exits 1 (must let the machine through to `/dev/sda`).
- Cases AlmaLinux `g76`-`g78`, Debian `d87`-`d91`. Mutants on the HEAD checkers all exit 0; on the new ones LA1, LA2, LA3, LD2, LD4, LD5 (and a duplicated line) fail, LD1 still passes (equivalent). The real files pass.
- Optional: `sub` in both self-tests now refuses an `<old>` found more than once; 8 cases relied on the first match (AlmaLinux h04, g11, g12, g33; Debian d41, l10, l12, p21) and now carry enough context to be unique, same lines as before.
- KNOWLEDGE-DEBIAN: the log line is Verified; grep `The OS disk` in `/var/log/installer/syslog` (`ozo-guard` also matches `cdebconf/questions.dat`).
- Static 220/220 on 7 and 5.1, exit 0. Linux 319 + 326, exit 0. Not audited by Contesta.

## 2026-12-12 (consultant: session summary and handoff)

- Agents: the consultant, Linny (three copies), Commela, Contesta.
- The human accepted PaulBlart's D24 L2 with a README warning (DECISIONS D24). Linny closed Contesta's Low gaps and added the disk log line; Commela's pass; Contesta's third audit green with gaps (entry below).
- The human rebuilt both Linux ISOs from the final files and reinstalled both lab VMs from them: every check passed (global FIRST-INSTALL.md round 4), the log line landed where KNOWLEDGE predicted; checkpoints deleted and disabled on the human's decision.
- M3 closed without a test: no agent gets build-host access.

## 2026-12-12 (Contesta: third audit, after STATUS steps 1 and 2)

- Static `Invoke-Tests.ps1` 220/220 on 7.6.11 and 5.1.26100 (Pester 6.2.0), exit 0. Linux `Invoke-LinuxTests.ps1` (pwsh 7, WSL AlmaLinux-10 and Debian): self-tests 316/316 and 321/321, both files pass, exit 0. **Green with gaps; no defect in either `.cfg`.** Both disk-log lines can't stop an install: AlmaLinux's is after the `cat ... || exit 1` and is %pre's last command, so `|| :` keeps the exit 0 (probe: `echo x >&2` to a full or closed stderr exits 1 without it, 0 with it); Debian's runs only with an empty `$reason` after both `debconf-set` calls and isn't the command's last.
- Earlier gaps closed: A60-A62, A64, D60-D62 now killed, plus new A65 (`-E/dev/sda` joined), A66 (`{ }`), D64 (`while false`), D66 (subshell). Checker mutants K1-A (`path == branch` dropped) and K1b-A (`path[:1] == branch`) killed by `key32`/`key33`; K6-A not rerun (its definition wasn't kept). A lock in `if true` fails the real checker.
- Log-line mutants. Killed: LA4 (to stdout), LA5 (`; false`), LA6 (in the refusal), LA7 (before the refusal `if`), LD3 (no `test -n "$reason" ||`). Survived: LA1/LD1 (`|| :` dropped), LA2/LD2 (`|| exit 1`): no case runs the guard with a failing stderr (AlmaLinux) or `logger` (Debian), so "never stops an install" is untested; LD1 is equivalent (not the last command). LA3 (logged before the `cat`): no case where writing `/tmp/ozo-disk.cfg` fails. LD4 (logged inside the `debconf-set` loop): no once-only check and no case where only the second `debconf-set` fails. LD5 (tag `other`): pscheck doesn't check the `ozo-guard` tag. LD6 equivalent. All Low, Linny's.
- Commela's substitution note: a `sub` that lands on a comment makes an expect-1 case fail loudly, never pass; only the 19 + 20 expect-0 cases could pass vacuously. Note, not a gap; optional hardening: `sub` refuses an `<old>` found more than once.
- Driver and logs: `%TEMP%\contesta-ozolab3`. Repo files not changed but this entry and STATUS's test line; no VM touched.

## 2026-12-12 (Commela: STATUS step 2, D24 L2 warning, repo renames)

- Comments, help and docs only. Both `.cfg` key sections and guard headers reworded and rewrapped; AlmaLinux's Usage paragraph now says the ISO's boot menu (`ip=`) gives the installer its address and the `network` line the installed system's. Checkers: `is_settle`, `ends_settle_early` and `CHOSEN_LOG` text, and the settle message's tail (its prefix, which the cases match, unchanged). Both `run-tests.sh` and self-test headers list the new checks and are rewrapped.
- D24's accepted-risk sizes were swapped (now 70 GiB AlmaLinux, 36 GiB Debian, from the guards' 146800640 and 75497472 sectors); the README and both headers warn against a data disk at LUN 0. D25 says `usermod -U` exits 0 without unlocking; KNOWLEDGE-ALMALINUX no longer says `usermod -L`. README: test time about 27 minutes; the Linux files are no longer "not yet installed on Hyper-V".
- Renames: OZO-Kickstart-Library, OZO-Preseed-Library (here and in two Customize-ISOs docs, where the archived OZO-AD-Lab-Install-VMs is now noted as archived).
- Lesson: the AlmaLinux self-test's substitutions match some comment lines and adjacent code lines (`key18`, `key25` broke on the first run), so a comment can't go between `usermod` and `chage` or inside the newline `if`.
- Static 220/220 on 7 and 5.1, exit 0. Linux: Debian 321/321 with the final file; AlmaLinux 316/316 on the rerun with the final file; both exit 0. Not audited by Contesta.

## 2026-12-12 (Linny: Contesta's Low gaps, STATUS step 1)

- `is_settle` (both checkers) now needs depth 0, no trailing `&`, and no `-E`/`--exit-if-exists` (or an abbreviation). Cases AlmaLinux `g69`-`g72`, Debian `d80`-`d83` (in an `if true`, `&`, `-E /dev/sda`, `--exit-if-exists=/dev/sda`): all 8 exit 0 on the old checkers (HEAD), exit 1 with the settle message on the new ones. AlmaLinux `key32` (the single un-expiry inside `if grep -qw ozo.unexpire /proc/cmdline; then ...; fi`) and `key33` (`if true`): both caught today; mutant `key_exempt` with `command.path[:1] == branch` (accepts a nested `if`): `key32` loses the policy message, `key33` exits 0, so both kill it.
- Optional item done: both guards log `The OS disk is /dev/<name>, at SCSI LUN 0.` once the disk is named (AlmaLinux `echo "ozo-guard: ..." >&2 || :` after `/tmp/ozo-disk.cfg`; Debian `test -n "$reason" || logger -t ozo-guard ... || :` after both `debconf-set` calls). The checkers require it, with the right name, on every case they let through, and never on a refusal or a failed `debconf-set` (`CHOSEN_LOG`). Cases AlmaLinux `g73`-`g75`, Debian `d84`-`d86` (line removed, `/dev/sda` hard-coded, logged before the checks or before `debconf-set`); the old checkers have no such check. `g09` now appends its unknown command after the new last line. Where the line lands on the installed system is a Hypothesis in both KNOWLEDGE files.
- `KNOWLEDGE-ALMALINUX.md:57` (the `ip=` boot line with the DC off) is now Verified from the 2026-12-12 Hyper-V install.
- Static 220/220 on 7 and 5.1, exit 0. Linux: first run Debian 321/321, AlmaLinux stopped at `g09` (fixed); rerun 316 + 321, exit 0. Not audited by Contesta.

## 2026-12-12 (consultant: handoff; D25, D24 review, second Hyper-V install)

- Agents: consultant, Linny (four jobs), PaulBlart (three reviews), Contesta (two audits), Commela.
- PaulBlart: D24 no Critical/High/Medium (L1 settle built, L2 accepted pending the human); D25 sound, L1 `-p '!'` and L2 `chage -d -1` built and confirmed closed.
- Contesta's second run: 220/220 (7 and 5.1), 307 + 314, green with gaps. Killed: A1-A9/D1-D9, A13/D13 variants, D15, G1-G7, G9-G12, A20-A26/D20-D26 (L1/L2), A30-A36/D30-D36 (newline), A37-A39, A70/D70 (`tail -c`), A40-A54/D40-D53 (position), A63/D63; checker mutants K2-K5, K7. Survived: G8 (equivalent), A60/D60, A64, A61/D61, A62/D62 (settle never runs or doesn't wait), K1-A and K6-A (no Alma nested-block case). Driver and logs: `%TEMP%\contesta-ozolab`.
- Second install on Hyper-V: Debian all pass; AlmaLinux needs `ip=` on the boot line when there's no DHCP (Customize-ISOs fix).

## 2026-12-12 (Linny: Contesta's four test gaps in the Linux checkers)

- Tests only; no installer change, no defect found. Both checkers now track each command's block and branch (`path` in kscheck, `parent`/`branch` in pscheck).
- Lock and un-expiry exempt from the policy checks only once each, unconditional, directly in the key `if`'s then-branch, after an unconditional `test "$(tail -c ...)" = "$(cat ...)"` (`key_exempt`). New fault `APPEND` (a `cat` that appends only the first key, exits 0): expect a failure with the password still expired. Cases AlmaLinux `key26`-`key31`, Debian `key27`-`key31` (check replaced by `:`, lock/un-expire before it, `ozo.unexpire` mutants in an `if`, behind `&&`/`||`, after `else`).
- udevadm checked as a parsed command (`udevadm settle --timeout=N`, N > 0, not behind `&&`/`||`), before the listing; the guard is also run with a udevadm that exits 1 and with none. Cases AlmaLinux `g65`-`g68`, Debian `d76`-`d79` (`:`, `#`, `--timeout=0`, `|| exit 1`).
- `Invoke-LinuxTests.ps1` 307 + 314, exit 0, 27 minutes; static 220/220 on 7 and 5.1, exit 0. Not audited by Contesta. Both `run-tests.sh` headers also corrected from the old `usermod -L`/date wording.

## 2026-12-12 (Linny: PaulBlart's L1 and L2 on D25; the key on its own line)

- L1: the key section/block now locks with `chroot ... usermod -p '!' root` (the published hash is gone) instead of `usermod -L`; L2: un-expires with `chroot ... chage -d -1 root` (empty last change) instead of `chage -d "$(date +%F)"`. Same order. Contesta's note: an `authorized_keys` already there without a final newline gets one before the ISO's keys are appended (AlmaLinux `if`; Debian a `test ... || test ... || echo` list, because `pscheck.py` can't read an `if` nested in the key block).
- Checkers: new `KEY_LOCK`/`KEY_UNEXPIRE`; the stubs also emulate the old forms (`-L` keeps the hash; a date); the fake shadow counts a kept hash as not locked and only day 0 as expired (an empty field isn't); a `date` stub reads 1970-01-01; a key-section/block `usermod -p '!' root` is exempt from "sets a password". New case per checker (a key already there with no newline). Self-test: AlmaLinux `key23`-`key25`, Debian `key24`-`key26`, each putting back the old form and failing.
- Nested UEFI guests (WSL Debian, `nest2.sh`, throwaway key), both files as in the working tree but for comment lines: shadow `root:!::0:99999:7:::`, `passwd -S` `L never`, `chage -l` all "never"; `ssh` with no `-t` works (`UsePAM yes`); `usermod -U root` refuses but **exits 0** on both (shadow-utils 4.15.0-13.el10 and 4.17.4-2+deb13u1), field unchanged; `passwd -u root` exits 3; `sudo`, `su`, `runuser`, root cron work; console refuses `password`; `passwd` over SSH sets one (`P`) and the console accepts it (con.py needed a second try after the first session's leftover prompt). AlmaLinux `/etc/shadow` keeps `shadow_t`.


- D25 built in both installer files: last in the key section/block, after `authorized_keys` is written, checked (it must end with the ISO's keys) and logged, `chroot ... usermod -L root` then `chroot ... chage -d "$(date +%F)" root`. Early expiry unchanged. `kscheck.py`/`pscheck.py` allow only those two commands after the expiry, only in the key section/block, and run it on a fake shadow file (10 cases AlmaLinux, 12 Debian). New self-test cases: AlmaLinux `key16`-`key22`, Debian `key17`-`key23`; Debian `key15` moved after the new log line.
- PaulBlart's L1 (D24 review; approved by the human): `udevadm settle --timeout=30 2>/dev/null || :` before both guards list the disks; AlmaLinux `g63`-`g64`, Debian `d74`-`d75`. `udevadm` is in both installers: `/usr/sbin/udevadm` (systemd 257) in Anaconda, `usr/bin/udevadm` in the d-i initrd. D18's pass-through wording now says SCSI LUN 0.
- Nested UEFI guests in the WSL distro Debian (harness `%TEMP%\ozo-lun`, `nest2.sh`; a throwaway key, never in the repo). With a key, both distros: `ssh` with no `-t` works at once; `passwd -S root` gives `L`, last change today, never expires; `sudo`, `su -c true root`, `su` to nobody, `runuser` and a root cron job all work; the console (serial getty, PAM `login`) refuses `password`; `passwd` over SSH sets a new one (`P`), which the console then accepts. AlmaLinux: `/etc/shadow` keeps `shadow_t` (`restorecon -n` silent). Without a key, both: key login refused (no `authorized_keys`), the VGA console asks for a new password at once, as before. Final keyed installs of both files byte for byte as in the working tree (with the udevadm line) installed and showed `L`; data disks stayed at 0 bytes.
- Harness note: `ssh -tt passwd` fed from a pipe hangs; `pw.py` answers the prompts through a pty.

## 2026-12-10 (handoff: first install on Hyper-V)

- Agents: the consultant, Linny, Commela.
- First install of both customized ISOs on Hyper-V. AlmaLinux: every check passes, 8 of 8 restarts, with the OS disk not `sda` on 5. Debian: installed; its root checks wait for a password. Debian's installer had LUN 0 as `sdc` on 3 of 11 starts.
- The human approved locking root's password when a key is installed (not started), accepted four published risks (D23) and replaced `Media/Hyper-V-Manager-04.png`.

## 2026-12-10 (Linny: the OS disk is found by its SCSI address)

- The first AlmaLinux install on Hyper-V was refused on 1 of 2 starts: LUN 0 was `sdc`. Both guards now choose the one disk at LUN 0 (D24). New self-test cases: AlmaLinux `n17`-`n20`, `g51`-`g62`; Debian `d63`-`d73`; `d20`, `d21` and `p14` (a guard that reads `sdb` by name) removed.
- Nested guests in the WSL distro Debian (which now has QEMU and OVMF), the OS disk at LUN 0 of a second controller and two data disks on the first, so it came up as `sdc` at `1:0:0:0`: both installs chose `sdc`; the data disks' images stayed at 0 bytes, and each installed system booted and answered on SSH. Refused as meant, with all images at 0 bytes: two disks at LUN 0 (AlmaLinux); a 10 GiB LUN 0 beside a 40 GiB LUN 1 (Debian). One Debian install first stopped at "Select and install software": a package download was reset; a second try passed.
- The checks now stop at the first case that times out, because each would wait 10 seconds.
- Not run by Contesta yet.

## 2026-12-10 (handoff)

- Agents: the consultant, Contesta, Commela, PaulBlart.
- The human's answers built, audited and documented (entries below). PaulBlart also checked SECURITY.md. New questions are in the global STATUS.md.

## 2026-12-10 (Commela: documentation pass)

- Agents: Commela. Comments and prose only.
- README: both labs introduced; "The Linux installer files" rewritten from D16, D18, D19, D22 (start, disks, first login, PaulBlart's F6 sentence); the customizer's current name; exit code 2; the test section split up. With a key, `ssh -t` changes the expired password (D19 and both headers agree; the old README text predated D19).
- Installer headers: the customizer builds the ISOs now; Secure Boot off in both. Both `run-tests.sh` headers: the lab-only checks split into bullets.
- "Installing the VMs" is now "Installing the Windows VMs"; nothing linked to it.
- Static 220/220 on 7 and 5.1; Linux 269 + 285; all exit 0 (not a Contesta run).

## 2026-12-10 (Contesta: the last five cases; green and sound)

- Agents: the consultant (`l17`'s new maximum of 2500), Contesta (run and audit). Static 220/220 on 7 and 5.1; Linux 269 + 285; all exit 0.
- **Mutants killed, `wsl` stand-in (2 tests):** W01 no alias; W02 alias to the real `wsl.exe`; W03 function renamed; W05 `--list` not recognised. W07, the runner calling `wsl`: 33/33 pass without starting the real WSL, as meant.
- **Killed, Share root permissions:** D01 section emptied; D02 other root; D03 second root; D04 other group; D05 second group; D06 no groups; D07 second entry; D08 section renamed; D09, D10 `DFSNRoots`, `Identities` misspelled. D11, an unknown extra property, survived: fine.
- **Killed by `g50` (`kscheck.py`):** G01 (X24) a guard with no loop counts as ended; G02 it's run unchanged; G03 check only if there's a loop; G04 check removed; G05 only a timeout counts. G06, G07 (an `until` loop with an `exit 1` accepted) survived: fine, the check is only stricter than it must be.
- **Killed by `l17` (`pscheck.py`):** P01 (L16) maximum read as none, which the old `l17` passed; P02 growth ignored; P03 priority used; P04 `min` for `max`; P07 growth replaces the rest; P08 left out; P09 added to the minimum; P11 average; P12 never grows; P13 group is its minimums. P05, P06, P10 survived: equivalent for any sensible recipe.

## 2026-12-10 (the whole session: review, fixes, nested installs, audits)

- Agents: the consultant, PaulBlart, Linny, Pshelly, Contesta.
- PaulBlart on D18 and D19: nothing critical or high. F1, F4 and F5 fixed (D22); F6 is a README sentence (STATUS step 2). F2, F3 and I4 concern the mail relay: the Debian hands-off plan in OZO-Lab-Customize-ISOs.
- During Contesta's first audit a mutation script overwrote a file in the installed Pester module; repaired and checked (claude/knowledge/powershell-pitfalls.md).

## 2026-12-10 (Contesta's re-run and audit: green and sound)

- Agents: Contesta (audit), Linny (two cases). No installer file changed. Her run: static 217, Linux 268 + 284, exit 0.
- **Earlier mutants, all killed:** A01-A03, A06-A10, A16, A16b, A23, A32, B01, B02, B04, B05, B07, B08, B08b, B09, B09b, B14, B15, B15b, B23, B24, S08, S08b.
- **New, killed:** A40 `exit 0` after the loop; A41 no `exit 1`; A45 sleep backgrounded; A46 break when tail ends; A50 Python `%pre` first; B42 break when tail ends; B44 other owner name; B46 `include_command`; B47 empty `early_command`; B51-B56 layout values; X01-X03, X05, X06, X21-X23, X25-X29 wait-stub checkers gutted; L01-L03, L06-L15 `check_layout_fits` gutted; R04-R06, R08-R19 runner; S08d, S08g, S08h.
- **Survived, fine:** A42-A44, A47-A49, B40, B41, B45, B50, L04, L05, R01-R03, R07 (waits over 20 good sleeps; contrived or equivalent).
- **Survived, now killed:** L16 (Debian `l17`), X24 (AlmaLinux `g50`); Linux 269 + 285, the new cases run alone. S08i (`ADDFSNRootPermissions` emptied), killed by Pshelly, whose runner stand-in now covers `wsl` too; static 220/220 on 7 and 5.1.

## 2026-12-10 (PS-2: the Debian layout fits its minimum disk)

- Agents: Linny. No installer file changed.
- `pscheck.py` (`check_layout_fits`): the recipe's minimum sizes fit the header's minimum disk, and `guided_size` (or its percentage) fits the volume group on it. Checked against partman-auto 177 and partman-auto-lvm 103's source: a recipe too large for the disk is skipped without a question, so d-i uses one of its own.
- Nine failing cases (`l08`-`l16`; all fail on the old check) and one that must pass (`p21`); Debian 274 to 284. Run: the `l` cases, `p15`-`p21` and the baseline, not the full suite. AlmaLinux already has this check (`g11`).

## 2026-12-10 (small PowerShell items)

- Agents: Pshelly. No build file changed.
- Tests, 165 to 217: permissions go only to groups the configuration defines (S08, S08b); the stray-write check also finds `setx` and the `Session Manager` key; `Invoke-LinuxTests.ps1` has tests (`OZO-Lab.LinuxRunner.Tests.ps1`, no WSL) and needs each suite's last line to be its passing `SUMMARY`, else exit 2.
- Each fails on the old runner (14 of 31) or on mutants of a copy (an undefined group in each of three sections, which the old tests passed; runner without `^`, with 0 files, exit 1, output dropped, `-u nobody`, no `Max`, no NUL strip, first line; a stray `setx` and registry write in each build script).
- Static 217/217 on 7 and 5.1; Linux 268 + 274, exit 0.

## 2026-12-10 (Contesta's audit of D18-D22's tests, second half)

- Agents: Linny. No installer file changed.
- **Mutants that survived, now killed** (22 new cases; run against the old checks in a copy, all 22 fail): the reason line, A08, A09, B05 (`g43`-`g47`, `d57`-`d60`); exact SMBIOS strings, A06, B04 (`g48`, `d61`) and A07 (`g49`, `d62`); Debian's `ssh-keygen` outside `chroot /target`, B15, B15b (Debian `key13`, `key14`); the fingerprint log, A23 (AlmaLinux `key12`-`key15`) and B14 (Debian `key15`, `key16`).
- **The stale `/tmp/tmp*-ks.cfg` files:** `ksvalidator` left one per run (confirmed). The suite now points its `TMPDIR` at the work folder (`x08`), and the AlmaLinux WSL's old ones are deleted, except 22 copies of other projects' kickstarts.
- Linux suites 268 + 274, exit 0; static 165/165 on 7 and 5.1.

## 2026-12-10 (Contesta's audit of D18-D22's tests, first half fixed)

- Agents: Contesta (audit), Linny.
- **Must fix:** the suites' good `sleep` killed the guard at once, so waits that end passed. It now succeeds 20 times first. New `exit 1` after AlmaLinux's wait, checked.
- **Mutants that survived, now killed** (run in copies; baselines pass): wait ends after a good sleep, A01/B01 (`g38`, `d51`), A02/B02 and A03 (same checks); wait of 9 rounds, A32/B24 (`g39`, `d52`); a command before `chage`, A16 and A16b (`t38`, and `t39` for an earlier `%post`); a partman answer not taken back, B07, B08, B08b, B23 (`d53`, `d54`; new list `HARMLESS_PARTMAN`); `preseed/early_command`, B09, B09b (`d55`, `d56`); a second `%pre` or a `%pre-install`, A10 (`g41`, `g42`). `g40`: no `exit 1`.
- Linux suites 256 + 264; static 165/165 on 7 and 5.1. No installs: the AlmaLinux `exit 1` is untried in a guest (reached only if the wait ends).

## 2026-12-10 (nested installs of D22)

- Agents: Linny.
- D22 proved in nested UEFI guests on `ozo-lab-alma10`, both files byte for byte as in the working tree: full installs with a throwaway key, refused guards with their waits killed, and late failures (Debian: a damaged key; AlmaLinux: a copy with `false` in `%post`). No defects; no code changed, so no suite run.
- Corrected in the notes: a seen `device_remove_lvm=false` is never asked again (D22 said it would be); safe.
- Not covered: Hyper-V, Secure Boot, the ISOs' own menus.

## 2026-12-10 (PaulBlart's findings in the Linux installers)

- Agents: PaulBlart (review), Linny.
- D22: F1, F4 and F5 fixed in both installer files, each with tests that fail on the old files. The library's errexit rule copied to the AlmaLinux suite, whose AlmaLinux 10 guest fixture gained the library's `set -euo pipefail`.
- Linux suites 249 + 258; static 165/165 on 7 and 5.1. No installs: nested ones are a separate job.

## 2026-12-10 (pins)

- Agents: the consultant, Pshelly.
- D21: every pin raised; both AD scripts' Gallery packages checked (signatures valid, signer on the allow-list). New static test: each module a pinned script requires is pinned high enough. 165/165 on 7 and 5.1. Mutants, all killed: old OZOAD, missing OZOFiles, script pin raised alone.

## 2026-12-09 (Linux guards and the ISO's SSH key)

- Agents: Linny.
- D18 and D19 built in both installer files, with tests (236 + 247, exit 0) and nested-guest installs and refusals; static suite 154/154 on 7.
- The customizer's side (menus, boot lines, archive) is in OZO-Lab-Customize-ISOs' linux-isos plan, step 3.

## 2026-12-09 (Windows build folders renamed)

- Agents: the consultant.
- The human renamed `Builds/Client` and `Builds/Server` to `Builds/Windows Client` and `Builds/Windows Server`. 154/154 on 7 and 5.1 (run by the consultant).

## 2026-12-09 (Linux installers move here)

- Agents: the consultant, Linny, Pshelly, Commela, PaulBlart, Contesta.
- The lab kickstart, preseed and their suites moved in (D16), with the Debian swap fix. Pshelly fixed `Invoke-LinuxTests.ps1`'s exit codes. PaulBlart: no secrets.
- Contesta: green and sound (206 + 220 Linux, 154 static on 7 and 5.1); nothing applicable lost in the move.

## 2026-12-08 (round finished: green and sound)

- Agents: consultant, Pshelly, Contesta
- Contesta's rerun at 148: green and sound; all of her mutants killed (M1-M30 incl. M13 red, not hung; new N1, N5-N7). Gap: Path-wrapper bodies (N2 User scope, N3 Process scope, N4 empty Set) survived.
- Pshelly added an AST test pinning both wrapper bodies and "no other SetEnvironmentVariable", and mocked `Write-Host` in "Server time source": 154/154. Contesta's quick rerun: green and sound, N2-N4 killed; "no other writes" proven in memory with `Parser::ParseInput` (a file mutant was refused by the auto-mode classifier).
- Harness and mutant files: scratchpad only (`mutate.ps1`, `mutants.psd1`, `mutants2.psd1`, `mutants3.psd1`, `mutants-n2n4.psd1`); not durable.

## 2026-12-08 (Contesta audit D13-D15, gaps filled, docs pass)

- Agents: consultant, Contesta, Pshelly, Commela
- Contesta: 114/114 but partly hollow (9/31 mutants survived, one hang). Pshelly added 34 tests and the `Get-/Set-OZOLabMachinePath` wrappers: 148/148, all 16 mutants killed.
- Commela's docs pass (D13 header, README pins/restart/D12/D14, CHANGELOG, Acknowledgements). The human chose "about three minutes" for the D15 restart message; Pshelly made it (message, `.DESCRIPTION`, test, README quote; 148/148). Contesta's rerun is next.

## 2026-12-08 (build test: DC name, Gallery pins, DFS, client restart)

- Agents: consultant, Pshelly, Linny, Contesta
- Real AD builds: the DC came up misnamed (D12), stage 2 hit DHCP by name (D11), `Install-Script` pulled OZOLogger 1.2.0 and PowerShellGet refused it (D13; OZOLogger pinned to 1.2.0), and `New-DfsnRoot` failed right after promotion (Linny diagnosed, created the root by hand; D14 retry). D15 adds a final client restart. The DC finished: both markers, DFS root Online, NTP source; the client joined at once. 114/114; Contesta audited through D12 (green and sound, gaps filled).

## 2026-12-08 (DFS root wait and client final restart)

- Agents: consultant, Pshelly (from Linny's DFS diagnosis)
- D14: `Wait-OZOLabDfsnRoot` in the DC's stage 2. D15: one-shot final restart on a joined client; README updated.
- Tests: 5 new and 1 case added; 11 fail on the old scripts; 114/114 on PowerShell 7 and 5.1, exit 0. Not yet run in a build.

## 2026-12-08 (OZOLogger pin 1.2.0)

- Agents: consultant, Pshelly
- Human's decision: OZOLogger pinned to 1.2.0 in both oobeSystem scripts and the README. Rechecked: 1.2.0 `.psd1` NotSigned (no signature block), `.psm1` Valid Sectigo. All pins revisited before v2.0.0.

## 2026-12-08 (build test: OZOLogger 1.2.0 broke stage 1)

- Agents: consultant, Pshelly
- `Install-Script` pulled the new OZOLogger 1.2.0 as an unversioned dependency of the pinned OZO scripts; the publisher check refused it. Pinned scripts now installed by `Install-OZOLabGalleryScript` without dependency resolution (D13). 10 new or changed tests fail on the old scripts; 108/108 on 7 and 5.1.

## 2026-12-07 (Contesta's audit gaps)

- Agents: Pshelly
- Tests only: behavioural `Wait-OZOLabDhcpServer` deadline test (stubbed clock passes the deadline; asserts the throw); D12 guard test now requires the guard as the third statement, right after Step-OZOLabAttempt and Register-OZOLabTask, before Set-ItemProperty, reg add and Set-ExecutionPolicy. Guard was already there; no script change. Each test kills its mutant. 99/99 on 7 and 5.1.

## 2026-12-07 (build test: DC misnamed)

- Agents: consultant, Pshelly
- Real cause of the stage 2 failure: DC named `WIN-8K4D8B9QU4A` (offlineServicing `ComputerName` ignored by build 26100.1742 media). `ComputerName` moved to specialize, stage 1 refuses a wrong name, DHCP cmdlets run locally (D12, D11 corrected). 3 tests; 98/98 on 7 and 5.1.

## 2026-12-07 (build test: DHCP wait fix)

- Agents: consultant, Pshelly
- The first build test failed on the DC in stage 2: `Set-DhcpServerv4DnsSetting` couldn't reach the DHCP server (RPC unavailable). Added `Wait-OZOLabDhcpServer` and a restart after authorization (D11); 3 static tests, 95/95 on 7 and 5.1.
- Added `.gitattributes` (`* text=auto eol=crlf`) and renormalized, in its own commit. KNOWLEDGE M2 item (3) verified in the build.

## 2026-12-05 (OZO Lab rework, phase 2 step 4: Contesta's audit)

- Agents: consultant, Contesta, Pshelly, Commela
- Contesta audited the static suite: the `.clg` test passed vacuously outside git, and one test pinned a comment. Pshelly fixed both (skip unless the repo root is its own git top level; a comma-decimal behaviour test), added count > 0 guards and a skip warning in the runner.
- Commela: exit-code, `-Output Detailed`, skip-warning and Pester `-Force` lines in the README. Contesta's final official run: green and sound, 92/92 on 7 and 5.1.
- The human chose a build test from the local `development` branches before any release, with `C:\ozo-lab` hand-filled from a local `git archive` of OZO-Lab (global OVERVIEW.md, "Build test before release").

## 2026-12-05 (OZO Lab rework, phase 2 step 4)

- Agents: consultant, Pshelly, Commela, Dinny, Lawra, PaulBlart
- Pshelly: the time-source write only warns; a non-numeric attempt counter stops the retries. PaulBlart closed L8 and reviewed SECURITY.md. Static suite 92/92 on both editions.
- Commela wrote the README, CHANGELOG and comments; Lawra the licence and terms wording and SECURITY.md; the sample contact is now Avery Example (D10).
- Dinny redrew the architecture diagram as `ozo-lab-architecture` (D9). The onboarding plan was marked superseded and renamed. Write-up links now use the renamed `ozo-lab-part-*` posts.

## 2026-12-05 (OZO Lab rework, phase 2 step 3b and reviews)

- Agents: consultant, Pshelly, Dinny, Linny, PaulBlart
- Pshelly: client gate, fallback join, restart message, first-logon policies, DC time source, `Remove-OZOLabUnpinnedModule`, Linny's six M2 items; then fixes from the Dinny, Linny and PaulBlart reviews. Static suite 86/86 on both editions.
- The human reverted the fixed client name so any number of clients can be built (D7) and turned on GitHub immutable releases (D8).

## 2026-12-05 (OZO Lab rework, phase 2 step 2)

- Agents: consultant, Linny
- Linny made the server build fixes, M2 pins and signature gate, the `.clg` removal and `cpi:offlineImage` paths, the README security warning (M3), and a static suite (45/45 on 7.6.10 and 5.1; 23 failures against the old code).
- The consultant pinned OZO 1.8.0 in both VM builds once the human published it. The human accepted 3 retries per stage and the server/client signature behaviour (D2, D3), and chose v2.0.0 for the next release (D6).
- Nothing has run in a VM; the AD lab will be rebuilt from scratch once every repo is ready.

## 2026-12-05 (OZO Lab rework, phase 1)

- Agents: consultant, Linny, Dinny, Commela, Lawra, Contesta
- The human decided the OZO Lab rework (merges, "OZO Lab" naming, frozen old Gallery names, OZO-AD-Lab renamed OZO-Lab at release); see `~/Git/Orchestrator/claude/global-projects/ozo-lab/OVERVIEW.md`.
- Read-only phase 1 reviews of this repo; findings in `~/Git/Orchestrator/claude/global-projects/ozo-lab/REWORK-PHASE1-REVIEW.md`. Nothing in the repo changed.
- STATUS.md rewritten for the rework.

## 2026-12-04

- Agents: consultant, Pshelly
- Onboarded the repo: read the README, CHANGELOG, answer files (secrets redacted), build scripts and configuration JSON; ran PSScriptAnalyzer and parser baselines (3 Errors in the server first-boot script).
- Created `agents-documentation/` and the onboarding plan; recorded the build flow and early findings (plain-text lab credentials, no error handling, DHCP race fix pending) in KNOWLEDGE.md.
- No code, answer files or project docs changed; lab VMs not touched. No test suite exists (critical).
