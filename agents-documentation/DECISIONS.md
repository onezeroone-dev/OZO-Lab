# Decisions

Append-only. Newest at the bottom. To change a decision, add a new entry that
supersedes the old one, and note that in the old entry.

## D1: Work on branch development for onboarding (2026-12-04)

- **Decision:** Onboarding work (agent documentation, the onboarding plan, and the follow-up review, documentation and test work) happens on the `development` branch.
- **Alternatives:** A dedicated onboarding branch; working on `main`.
- **Why:** Decided by the human 2026-12-04. The human squash-merges feature branches into `main`.
- **Revisit if:** The human asks for separate branches per milestone.

## D2: Server second boot uses stage markers and retries a failed stage up to 3 times (2026-12-05)

- **Decision:** The oobeSystem script picks its stage from marker files and the domain role. A failed stage doesn't restart; the at-logon task stays registered and the stage is retried at the next logon, at most 3 times per stage, then the task is removed. The task isn't unregistered in `finally`. PaulBlart's L8 asked for that, but it would stop the retries; the attempt limit covers the endless-loop risk instead.
- **Alternatives:** unregister in `finally` (L8 as written); no retry limit; restrict the logon trigger to one user (rejected because promotion turns the local Administrator into `CONTOSO\Administrator`, which could stop the trigger firing).
- **Why:** Linny's design; the human accepted 3 retries on 2026-12-05. PaulBlart accepted the deviation on 2026-12-05 and L8 is closed: the folder ACL stops non-admins changing the script, counters or markers, and the attempt limit replaces the unregister in `finally`. His optional Low robustness item: a non-numeric counter file made the retry loop endless (assigned to Pshelly 2026-12-05).
- **Revisit if:** PaulBlart objects, or the rebuild shows a stage that needs more attempts.

## D3: A bad signature stops the server stage but not the client build (2026-12-05)

- **Decision:** On the server, a failed Authenticode check on `ozo-windows-event-log-provider-setup.ps1` throws, so the stage fails and is retried (D2). On the client, which has no retry mechanism, it logs an error, skips the script and the build continues.
- **Why:** Linny's design. The human accepted it on 2026-12-05 as the best available without a client retry mechanism.
- **Revisit if:** the client gains stage markers and retries.

## D4: Exact Gallery pins inside the VMs, with OZO 1.8.0 (2026-12-05)

*The versions are superseded by D21; the method stands.*

- **Decision:** Every Gallery install in the VMs uses `-RequiredVersion` and `-Repository PSGallery` (the NuGet provider by version only). NTFSSecurity stays at 4.2.6, because 5.0.0 (published 2026-11-12) hasn't been reviewed. OZO is pinned to 1.8.0.
- **Why:** PaulBlart M2: unpinned installs run as admin at build time. The human published and signed OZO 1.8.0 on 2026-12-05.
- **Revisit if:** an OZO module is released (bump the tables and rebuild the ISOs), or someone reviews NTFSSecurity 5.x.

## D5: Windows SIM catalogs are no longer shipped (2026-12-05)

- **Decision:** The two `.clg` files are removed from the index and `WIM/*/*.clg` is ignored. History isn't rewritten.
- **Why:** Lawra's phase 1 finding: the catalogs are generated from Microsoft media. Windows SIM regenerates them on demand.
- **Revisit if:** Lawra advises a history rewrite.

## D6: The next release is v2.0.0 (2026-12-05)

- **Decision:** The OZO-Lab release that ships the rework is tagged `v2.0.0`, and the new and changed lab scripts were briefly to be 2.0.0 too. Later the same evening the human settled on new scripts at 1.0.0 and updated ones at a minor bump, with only this release at v2.0.0 (global OVERVIEW.md, "Versions, final").
- **Alternatives:** v1.1.0 (Pshelly's placeholder).
- **Why:** Decided by the human. The rework changes so much that a major version tells an operator of a 1.x lab (for example one with an `OZO AD Lab NAT` switch) that they may need to start from the beginning.
- **Revisit if:** never; the tag is pinned by `ozo-lab-implement-prerequisites`.

## D7: Client host name left to Windows Setup (2026-12-05)

- **Decision:** `Builds/Client/Autounattend.xml` keeps an empty `ComputerName`, so Windows Setup picks the name. Step 3b briefly set a fixed `client` (from Dinny's phase 1 suggestion). It was reverted the same day.
- **Alternatives:** a fixed `client` name, which gives predictable rebuilds but lets only one client exist; a second client's domain join would take over the first one's computer object.
- **Why:** The human's intent: an operator can install any number of clients from the same ISO. The fixed name had been planned as if it were decided, but the human was never asked. That was the consultant's error.
- **Revisit if:** the human wants a naming scheme, for example a name prefix with a number.

## D8: GitHub immutable releases on OZO-Lab (2026-12-05)

- **Decision:** The human turned on immutable releases for the OZO-Lab repo before tagging v2.0.0. A published release, and its tag, can't be changed afterwards.
- **Why:** PaulBlart L3: `ozo-lab-implement-prerequisites` pins the release tag, so the tag must not move. The script also checks the expected commit.

## D9: Architecture diagram renamed and redrawn (2026-12-05)

- **Decision:** `Media/ozo-ad-lab-architecture.odg` becomes `Media/ozo-lab-architecture.odg`, redrawn by Dinny to show both labs (the AD VMs and the two Linux VMs), the `OZO Lab NAT` switch and the client's DHCP range. The JPG is a new 1200x675 export, `ozo-lab-architecture.jpg`; the old JPG is deleted. `ozo-ad-lab-files.jpg` stays until the human takes a real screenshot of `C:\ozo-lab` (Dinny declined to fake one).
- **Alternatives:** edit the old drawing (dated clip art, the stale switch name); a 2400x1350 export (sharper, but slower to load in the write-up).
- **Why:** The human's request: the lab is now "OZO Lab", and the switch name in the old diagram was wrong. The rename was committed in two steps (a plain rename, then the new drawing) so `git log --follow` keeps the history.
- **Revisit if:** the lab's VMs, switch or address plan change.

## D10: Fictional sample contact (2026-12-05)

- **Decision:** The configuration JSON's sample contact is "Avery Example", `aexample@contoso.com`, `+1-206-555-0100`, replacing "William Gates".
- **Why:** Lawra (low risk): a famous real person's name at Microsoft's example domain reads as a reference to him, and `555-0100` to `555-0199` is the range reserved for fiction. The human agreed. The same contact in `OZO-AD-Manage-Directory-Objects`' example JSON is left for that repo's next session.

## D11: Wait for the DHCP server in stage 2 (2026-12-07)

- **Decision:** Stage 2 starts the DHCP Server service if it is stopped and waits (bounded, 10 minutes) for `Get-DhcpServerSetting` to succeed before any DHCP call, and restarts the service after authorizing it, then waits again. The delayed-auto start type stays for later boots.
- **Why:** The first build test (2026-12-07) failed at `Set-DhcpServerv4DnsSetting` because the service's RPC endpoint wasn't up, the same way the AD cmdlets need `Wait-OZOLabADWS`. The restart makes the authorization check run now instead of at the next boot. Delayed-auto still protects later cold starts from the authorization race.
- **Revisit if:** a build still fails on DHCP after the wait, or the 10-minute limit proves too short.
- **Correction (2026-12-07, later):** the stage 2 failure was caused by the DC being misnamed (D12), not by timing; the 1722 errors came from calls to `dc.contoso.com`, which didn't exist. The wait stays as cheap, bounded insurance, unproven either way.

## D12: Name the DC in specialize and refuse to promote a misnamed one (2026-12-07)

- **Decision:** `ComputerName` `dc` lives in specialize Shell-Setup only (offlineServicing entry removed). Stage 1 throws before any change unless `$Env:COMPUTERNAME` is `dc`. DHCP cmdlets run locally (no `-ComputerName`).
- **Why:** build 26100.1742 media ignored the offlineServicing name and produced `WIN-8K4D8B9QU4A`, so `dc.contoso.com` never existed. Specialize is the documented, widely used pass; one entry avoids two sources of truth. A forest promoted under a wrong name is expensive to undo, so refusing early is cheaper than repairing. Local DHCP calls don't depend on DNS at all. `Add-DhcpServerInDC -DnsName` and the DFS target keep `dc.contoso.com`, which the guard now guarantees.
- **Revisit if:** a build still comes up misnamed with the specialize setting.

## D13: Install the pinned Gallery scripts without dependency resolution (2026-12-08)

- **Decision:** Both oobeSystem scripts install the pinned Gallery scripts with `Install-OZOLabGalleryScript` (download the exact package version, check id, version and signer, copy the `.ps1`), never `Install-Script` or `Save-Script`. The pinned modules are installed by `Install-Module -RequiredVersion` as before. OZOLogger stays pinned at 1.1.0; `-SkipPublisherCheck` isn't used.
- **Why:** `Install-Script` installs a script's unversioned dependencies at their latest Gallery version even when a pinned version is installed, so OZOLogger 1.2.0 (published 2026-12-08) broke stage 1 of the DC build through the publisher check. Pins must make the build reproducible regardless of new releases (D4, PaulBlart M2).
- **Alternatives:** install the pinned modules first (already done; doesn't help); `Save-Script` then copy (also resolves the latest dependencies); bump OZOLogger to 1.2.0 (fixes today only, and 1.2.0 isn't catalog-signed); `-SkipPublisherCheck` (hides a real signer change).
- **Update 2026-12-08:** the human raised the OZOLogger pin to 1.2.0 in both builds. On a fresh VM there's no earlier version, so the publisher check doesn't apply; the D13 install method stays. Every pin is revisited before the v2.0.0 release.
- **Revisit if:** the scripts' PSScriptInfo pins its dependencies with versions, or the build moves to PSResourceGet.

## D14: Wait for the DFS Namespace service to accept the domain root (2026-12-08)

- **Decision:** Stage 2 adds `\\contoso.com\Share` through `Wait-OZOLabDfsnRoot`: returns at once if the root exists; waits up to 10 minutes for `\\contoso.com\SYSVOL` (carries on regardless); `Restart-Service Dfs` once; then every 30 s for up to 20 minutes re-checks `Get-DfsnRoot` and tries `New-DfsnRoot -ErrorAction Stop`, logging `Waiting for DFS Namespace: <message>`; logs the number of tries on success; throws after the deadline, so `Step-OZOLabAttempt` counts the stage.
- **Why:** the 2026-12-08 fresh build failed ~6 minutes after the promotion boot with `One or more parameter values passed to the method were invalid` (MI RESULT 4); Linny ruled out share, ACL, ABE, functional level and stale config, and the same command succeeded ~15 minutes later unchanged. **Inferred** cause: Dfs started before AD DS/SYSVOL were ready. The exact trigger is unknown, so the fix is a bounded wait, not a single precondition check; the try count measures the real delay at the next rebuild.
- **Alternatives:** one retry after a fixed sleep (guesses the delay); a stage retry at the next logon only (needs a manual logon and costs one of 3 attempts).
- **Revisit if:** the logged try count shows the restart alone fixes it (tries = 1), or 20 minutes isn't enough.

## D15: One more client restart after a clean join (2026-12-08)

- **Decision:** when the client is in the domain, `Register-OZOLabFinalRestart` registers `OZO AD Lab Final Restart`: an at-startup task, 2-minute delay, run as SYSTEM, that unregisters itself and then runs `shutdown /r /t 60` with a message. Marker `C:\ProgramData\OZO AD Lab\final-restart-registered.done` stops a rerun registering it again. The restart message mentions the second restart only when registration succeeded; a registration failure is logged and sets "finished with errors". A client that didn't join gets no extra restart.
- **Why:** the human wants the join and Group Policy to settle before first use (did it by hand on 2026-12-08). At startup, not at logon, because `AutoLogon` `LogonCount` is 1, so a later boot may not log on; SYSTEM needs no password. Removing itself before `shutdown` means it can't loop. The not-joined path is fixed by hand with `Add-Computer -Restart`, which already restarts; an extra restart there would only cut into the 10-minute window to read the message.
- **Alternatives:** RunOnce (needs a logon, and runs as the logged-on user); a longer single delay (doesn't give a second boot for computer policy).
- **Revisit if:** the human wants the extra restart on the not-joined path too.
- **Note (2026-12-08):** the restart message first said "once more two minutes after that startup"; the human changed it to "about three minutes", because the 2-minute task delay plus the 60-second `shutdown` countdown puts the restart about 3 minutes after startup.

## D16: The Linux lab's kickstart and preseed live here (2026-12-09)

- **Decision (the human):** `Builds/AlmaLinux` and `Builds/Debian` hold the lab kickstart and preseed, moved from OZO-Kickstart-Library and OZO-Preseed-Library with their tests (`Tests/Linux/`). OZO-Lab-Customize-ISOs will bake them into ISOs. Everything in the lab may be public **except the agents' public SSH key**. Debian's swap is 4 GB (`guided_size string 36 GB`); its security updates stay on Debian's default (HTTP).
- **Why:** one repo for everything the lab installs from; the web server has no part in the lab any more.
- **Detail:** OZO Lab's OVERVIEW.md, "Linux installers move into the lab".

## D17: Windows build folders renamed (2026-12-09)

- **Decision (the human):** `Builds/Windows Client` and `Builds/Windows Server` replace `Builds/Client` and `Builds/Server`, to sit clearly beside `AlmaLinux` and `Debian`. Older entries use the old names.

## D18: The Linux installers refuse anything but a Hyper-V VM (2026-12-09)

- **Decision:** before anything is written, the kickstart's `%pre` and the preseed's `partman/early_command` require the SMBIOS strings `Microsoft Corporation` and `Virtual Machine`, exactly, beside the size check on `sda` they already had. There's **no override**: nested test guests get Hyper-V's strings from QEMU. A refused install shows a plain message on console 9, brings that console to the front, and waits for good. For a wrong disk, the message adds "or try again" (the human), because disks may be detected in another order.
- **Not built, by the human's decision:** checking the VM's whole set of disks. So a guard can't tell one Hyper-V VM from another; started from the wrong ISO and left for 60 seconds, a VM is erased. Accepted. That includes a Hyper-V VM with a pass-through physical disk at SCSI LUN 0: it meets the guard, so the real disk would be erased. The lab's VMs never have one (PaulBlart, 2026-12-10).
- **Why:** PaulBlart's P1: the size check alone passes on an ordinary PC, and the ISOs will start by themselves after 60 seconds. (D22 makes the wait endless, and Debian's hands-off answers are taken back first.) The message has its own console because Anaconda shows a failed `%pre` as a traceback and Debian's installer shows nothing; waiting, not exiting, keeps both from restarting or carrying on.
- **Revisit if:** a lab VM moves to another hypervisor, or Hyper-V's SMBIOS strings change.

## D19: The ISO may carry an SSH public key for root (2026-12-09)

- **Decision:** if the installer's RAM disk holds `/ozo-root-keys.cfg`, both installers append it to root's `authorized_keys` and log its fingerprints to `/root/ozo-root-key.log`. With `ozo.rootkey=1` on the boot line and no such file, or an empty one, they refuse before anything is written. A damaged key (D22: with or without a newline at the end) stops the install: AlmaLinux checks in `%pre`, Debian in `late_command` (its installer has no `ssh-keygen` before that). Root's password still expires first; D25 (2026-12-12) then locks it and lifts the expiry once a key is installed, so `ssh -t` is no longer needed. On Debian it's expired before the key is added, so a damaged key can't leave the published password in use (the human, 2026-12-09); D22 moves it to the first step, and does the same on AlmaLinux.
- **Not shown or asked, by the human's decision:** the key isn't shown on the boot menu or login screen, and nobody is asked to compare a fingerprint on the console.
- **Why:** the plan `ozo-lab-customize-isos-linux-isos-plan-1.md` (OZO-Lab-Customize-ISOs), step 3a. No key is in this repository, and the suites fail if one is put in either file. The flag is there because AlmaLinux copies the file out of its initrd with a stock hook that a later release could drop, and the install would then silently have no key.
- **Revisit if:** an AlmaLinux release drops that hook (`pre-pivot/50-anaconda-copy-ks.sh`).

## D20: Lab configuration: default domain policies, passwords and delegations (2026-12-10)

- **Decision (the human):** `All GPO Delegates` no longer controls the two default domain policies, because that amounts to control of the domain. The lab users' passwords never expire, because the lab is disposable (needs `ozo-ad-manage-directory-objects` 1.0.0; 0.0.1 ignores the setting). 13 copy-and-paste slips in the OU delegations are fixed.
- **Built** by the OZO Systems Automation session: 163/163 static tests on 7 and 5.1. Contesta hasn't audited the 9 new ones.
- **Also decided:** every OZO Lab repo uses the newest Gallery versions of the OZO modules and scripts (the global `PINS.md`). Not built yet. (Built in D21.)

## D21: Newest OZO modules and AD scripts pinned (2026-12-10)

- **Decision (the human):** OZO 1.9.1, OZOAD 1.1.1, OZOFiles 1.2.0, OZOLogger 1.2.1, and both AD scripts 1.0.0. NTFSSecurity stays at 4.2.6 until 5.0.0 is reviewed. Supersedes D4's versions and D13's OZOLogger update.
- **Why:** D20's non-expiring passwords need `ozo-ad-manage-directory-objects` 1.0.0, and the 1.0.0 scripts refuse older OZO modules, so modules and scripts go up together.
- **Effects:** both scripts run only in Windows PowerShell 5.1 and exit 1 on any failure; users' Title, Division and EmployeeID are now written to AD.
- **D20's 13 delegation slips, in detail:** all 7 "Service Accounts" entries named the department's People group and OU; 6 of the 7 "Servers" entries named `Administration Servers Delegates`, giving it control of every department's servers. All fixed in 2431ce9.
- **Guard:** a static test lists the Gallery modules each pinned script release requires, and fails if one isn't pinned high enough or a script pin is raised without updating the list.
- **Revisit if:** any OZO module or AD script is released; bump and rebuild the ISOs.
- **Update 2026-12-26:** the versions above are the ones decided on 2026-12-10; later releases raised some of them (CHANGELOG, 2.1.0 and 2.1.1). The current pins are the `$GalleryModules` and `$GalleryScripts` tables in the two `oobesystem-synchronous.ps1` scripts; README's "Pinned software" table lists them too, and a static test keeps it in step.

## D22: PaulBlart's F1, F4 and F5 fixed in the Linux installers (2026-12-10)

- **Found (PaulBlart, reviewing D18 and D19):** nothing critical or high. All three are Low.
  - **F1:** if something stopped the guard's wait, Debian's installer offered Continue and then erased `sda` unasked. It never runs `early_command` again.
  - **F4:** a failed post-install step could leave root's published password unexpired.
  - **F5:** a damaged key with no newline at the end passed the check, because `wc -l` doesn't count such a line; on AlmaLinux the install then failed after the disk was erased. The same fault refused a good key with no newline.
- **Fixed:**
  - **F1:** both guards wait in an endless loop, `while :; do sleep 3600 || tail -f /dev/null; done`, so a stopped or failing `sleep` neither ends it nor spins. AlmaLinux's is followed by `exit 1`, so a wait that ends all the same still stops the install. On a refusal, Debian's also takes back seven answers with `debconf-set`, ignoring any failure: `partman-auto/method` becomes empty; `confirm` and `confirm_nooverwrite` (both `partman` and `partman-lvm`), `partman-lvm/device_remove_lvm` and `partman-md/device_remove_md` become false.
  - **F4:** expiring the password is the first step after `set -e` in both files. On AlmaLinux the SSH drop-in comes next, and the key section moved after `%post`, so its failure can't come before the expiry either.
  - **F5:** lines are counted with `grep -c ''`, and at least one good key is required.
- **Why those answers stick (d-i source, 2026-12-10):** the preseed is loaded at startup, long before `partman/early_command`, and nothing loads it again. With an empty method, partman asks "Partitioning method" at critical priority; nothing preseeds that question. `debconf-set` leaves the `seen` flag on, which is safe: a seen confirmation that says false counts as "no". (Nested guest: `device_remove_lvm` isn't asked the next time either; guided LVM over an old LVM just returns to "Partitioning method".) The two `device_remove` answers matter because, when seen and true, they wipe old LVM or RAID at once.
- **An expired root password breaks** `sudo` on both systems, and `su` to root on Debian; `runuser`, and `su` to another account, still work. **Verified** in WSL. No post-install step uses either of the first two.
- **Proved by nested installs (Linny, 2026-12-10; LOG.md):** all that D22 left open: that Debian's Continue reaches that question; that `tail -f` waits in both installers; that no package script needs `sudo` or `su` to root after the early expiry; and that AlmaLinux's key file is still there when its section runs last.
- **Revisit if:** a post-install step needs `sudo`, or the preseed gains another answer that lets partitioning run unasked.

## D23: The lab's published risks accepted (2026-12-10)

- **Decision (the human):** accepted, as SECURITY.md publishes them unless noted:
  - **The AD VMs' Windows Firewall is off and Remote Desktop is on.** The Windows builds here set both.
  - **Lab VMs reach the local network through NAT.** The switch is OZO-Lab-Implement-Prerequisites'.
  - **The ISOs erase the first disk without asking.** The answer files, kickstart and preseed here do it.
  - **Secure Boot is off on the Linux VMs,** because the distributions don't sign the OpenZFS modules. OZO-Lab-Create-VMs sets it, and its SECURITY.md says so; this repo's doesn't. (Update 2026-12-26: now it does.)
- **Why:** the OZO Lab `OVERVIEW.md`, "Security against friction": these are possible but unlikely attacks on a disposable lab, and the fixes cost the operator more.

## D24: The Linux installers find the OS disk by its SCSI address (2026-12-10)

- **Found:** in the AlmaLinux installer on Hyper-V, the OS disk (LUN 0) was `sdc` on one start and `sda` on the next. The guard refused the first. The old files could also have erased a big data disk that came up as `sda`.
- **Decision (Linny):** both guards look for disks whose SCSI address ends in `:0:0:0` (channel, target and LUN 0), and refuse unless there's exactly one and it's big enough. Then they name it: AlmaLinux's `%pre` writes `ignoredisk`, `clearpart` and the `part` lines to `/tmp/ozo-disk.cfg`, which the kickstart includes (if it's missing, Anaconda stops); Debian's `early_command` sets `partman-auto/disk` and `grub-installer/bootdev`, and refuses if it can't. No other line in either file names a disk.
- **The SCSI host number isn't checked:** it isn't always 0 (in a nested guest it was 1), so two controllers with a disk at LUN 0 each are refused rather than guessed at.
- **The refusal says** "The first disk (SCSI LUN 0) is missing or smaller than ..." or "More than one disk is a first disk (SCSI LUN 0)."
- **Revisit if:** the VMs get a second SCSI controller with a disk at LUN 0, or OZO-Lab-Create-VMs stops putting the OS disk there (`New-VM -NewVHDPath` does; its data disks follow).
- **udevadm settle (PaulBlart's L1 from his D24 review; the human approved it, 2026-12-12):** both guards run `udevadm settle --timeout=30 2>/dev/null || :` before they list the disks, because they only see disks that exist when they run, so a second LUN-0 disk detected late could be chosen instead of refused. Very low likelihood; it costs operators nothing. Its failure, or a missing `udevadm`, is ignored: the guard then behaves as before. The suites fail if the line is missing or comes after the listing (AlmaLinux `g63`-`g64`, Debian `d74`-`d75`).
- **Accepted risk (PaulBlart's L2 from his D24 review, Low; the human accepted it, 2026-12-12, with a doc warning):** a data disk big enough for the OS (70 GiB or more for AlmaLinux, 36 GiB or more for Debian) that someone attaches by hand at SCSI location 0, in place of the OS disk, would be erased. The lab's own scripts never put a data disk there. The README (under "Disks") and both file headers warn: never attach a data disk at SCSI location 0. (The sizes were corrected on 2026-12-12; this bullet first had them the wrong way round.)

## D25: With the ISO's key installed, root's password is locked and not expired (2026-12-12)

- **Decision (the human, 2026-12-10; built by Linny, 2026-12-12):** the early expiry (D22's F4) stays the first step. Last in the key section or block, once `authorized_keys` is written, checked to end with the ISO's keys, and logged, both files lock root's password (`usermod -p '!' root`, which replaces the published hash with `!`) and then lift the expiry (`chage -d -1 root`, which empties the last-change field), each through `chroot` into the new system. Before the key is appended, an `authorized_keys` that already ends without a newline gets one, so the ISO's first key doesn't join its last line. With no key, a damaged key or a failed write, root's password stays expired, exactly as before.
- **Why both:** pam_unix's account check refuses an expired password even for a key login, and doesn't look at the lock; the lock is what keeps the published password out of use once the expiry is lifted. **Verified** in nested guests (LOG.md, 2026-12-12).
- **Why in that order:** a failure between the two leaves the password locked and expired, never usable, and stops the install (`--erroronfail`, `set -e`). Unlocking first and failing would have left the published password in use.
- **What changes for the operator:** with a key, `ssh root@<address>` works at once (no `ssh -t` password change); the console refuses every password until `passwd` is run over SSH; `sudo`, `su` to root and root's cron jobs work, which D22 noted an expired password breaks.
- **Tests:** `kscheck.py` and `pscheck.py` allow exactly those two commands after the expiry, and only inside the key section or block; they run the section on a fake shadow file: locked and not expired with a key; still expired with none, an empty or damaged key, an `authorized_keys` that can't be written, or a lock that fails; locked and expired if the un-expiry fails. A hash kept behind a `!` counts as not locked, the fake installer clock reads 1970-01-01, and an `authorized_keys` already there without a final newline must keep its last line whole.
- **Why `-p '!'` and `-d -1` (PaulBlart's L1 and L2, built 2026-12-12):** `usermod -L` keeps the published hash behind the `!`, so a later `passwd -u` or `usermod -U` would bring back `password`, unexpired; with only `!`, `usermod -U` refuses (it prints a warning but exits 0 and leaves the field unchanged, so never treat its exit code as an unlock), `passwd -u` fails and `passwd` still sets a new one. `chage -d "$(date +%F)"` took the installer's clock, and a clock at 1970-01-01 gives day 0, expired: locked out with no error; an empty last change doesn't depend on the clock, and pam_unix doesn't treat it as expired. **Verified** in nested guests on both distros (LOG.md, 2026-12-12).
- **Revisit if:** root gets a password-ageing policy (a maximum age), a release's `usermod`/`chage` changes how a locked password or an empty last change is written, or sshd's `UsePAM` is turned off.

## D26: The README's CDDL and trademark wording (2026-12-13)

- **Decision (Lawra's pre-release pass; Commela's wording; the human's choices on naming and the sign):** the License section says the repo and the ISOs contain no OpenZFS; each Linux VM downloads it while it installs (AlmaLinux: prebuilt kernel module packages from zfsonlinux.org; Debian: compiled with DKMS from contrib). CDDL and GPLv2 are "widely considered" incompatible and distributing the compiled module with the kernel is "disputed"; check both licences before sharing a disk image or VM export. Trademarks add AlmaLinux, Debian, Linux and MariaDB in each owner's own wording.
- **Alternatives rejected:** the earlier sentence ("generally considered incompatible within one binary, so the installed VM builds or installs the ZFS module separately") implied a design choice made for the licence and stated a contested question as settled. A registered-trademark sign on the Linux line (the Linux Foundation's exact form) would make the README non-ASCII, which Windows PowerShell 5.1 and older editors misread (the human: only if it reads correctly everywhere). Renaming "OZO Linux Lab" or taking the Linux Foundation's free sublicence: the human judged the name a description, not a product name.
- **Not added:** an OpenZFS trademark line; Lawra couldn't verify the owner. The generic non-affiliation sentence covers it.
- **Revisit if:** the builds start shipping OpenZFS in the ISOs or the repo, the lab publishes VM images, or the OpenZFS mark's owner is confirmed.

## D27: v2.1.0 is released before a real build runs it (2026-12-19)

- **Decision (the human):** release v2.1.0 and Implement-Prerequisites 1.0.2
  first, then the human rebuilds the AD lab once by the public path (Gallery
  scripts, the write-up). That build tests the new pins and the public path
  together. Replaces build-pins plan step 2's `git archive` build.
- **Why:** the human's 2026-12-19 rebuild by the public path correctly built
  v2.0.0 (the only release), so it couldn't test the development pins; a
  second, developer-only build adds a step the public never takes.
- **Accepted cost:** the tag is immutable before a real build. Safeguards:
  static suite 220/220 on 7 and 5.1; every pin is a published, verified
  Gallery version. A fault found by the rebuild means v2.1.1.
- **Revisit if:** a release ever changes build logic beyond pins (then a dev
  build first is worth its cost).

## D28: ABE is turned back on after the DFS root, and a failure only warns (2026-12-19)

- **Decision (the human chose the release and the non-fatal rule; Pshelly
  built it):** stage 2 of the DC build calls
  `Enable-OZOLabShareAccessBasedEnumeration` right after
  `Wait-OZOLabDfsnRoot`, including when the root already existed:
  `Set-DfsnRoot -EnableAccessBasedEnumeration $true` on
  `\\contoso.com\Share`, then `Set-SmbShare -FolderEnumerationMode
  AccessBased -Force` on `Share`. Each is in its own `Try`; a failure writes
  a warning and the stage carries on, so the worst case is ABE off, as in
  v2.0.0, and `Step-OZOLabAttempt` doesn't count a failed stage. Both calls
  are idempotent on a rerun.
- **Why:** Linny found ABE off on both the share and the namespace after the
  2026-12-19 build (KNOWLEDGE.md), though the share is created with ABE.
  Microsoft Learn documents the namespace setting (`Set-DfsnRoot`,
  `dfsutil property abe`) for namespaces and share ABE for the files in a
  shared folder; it doesn't say whether the DFS Namespace service rewrites
  the root share's setting (that it does is **Inferred**). Setting the share
  second leaves both on either way.
- **Release:** goes into v2.1.0 before a real build runs it, per D27; this
  non-fatal rule is the mitigation the human asked for.
- **Revisit if:** the rebuild shows a warning, either setting off, or the
  share flipping back after a Dfs restart or reboot (then drop the share
  step, or set it after each start).

## D29: The member threat model, agreed (2026-12-26, the human)

- **Decision:** [THREAT-MODEL.md](THREAT-MODEL.md) is agreed; tier **Published**. Drafted by PaulBlart with the code open; the consultant checked its claims against the code; the human decided each choice.
- **Last review line:** "2026-12-12 (Linux installers only; Windows builds 2026-12-05)". The v2.1.0 and v2.1.1 pin raises have had no security review.
- **The pass-through disk (D18):** accepted by the human on 2026-12-26 as its own risk (a real disk at SCSI LUN 0 of a Hyper-V VM would be erased). Reopening condition: D18's.
- **D3 isn't a risk row:** the unverified script is never run; it is described with the security controls.
- **Debian security updates over HTTP (D16):** Low. Reopen when the preseed's package sources next change, or anything weakens apt's signature check for that source. **Verified** 2026-12-26 on the Debian lab VM: `security.debian.org` is `http://`, the rest `https://`.
- **Rule for old accepted findings (all four OZO Lab repos):** one whose attacker is out of scope since 2026-12-26 stays an accepted-risk row only if the record already has its own reopening condition; otherwise it is under "Noted, no change". Here: L8/D2 and D19.
- **The lab domain's contents** (`ozo-ad-lab-configuration.json`) aren't security findings. A mistake there is a bug; changes to that file get an AD review (Linny or Dinny), not a security one.
- **Why:** `~/Git/Orchestrator/claude/knowledge/security-reviews.md`; the choices and reasons are in `~/Git/Orchestrator/claude/reviews/2026-12-26-paulblart-ozo-lab-member-model.md`.
- **Revisit if:** the shared model's scope changes.

## D30: `C:\Share` grants Domain Users the root folder only, on purpose (2026-12-26, the human)

- **Decision:** the permissions stay as built: Domain Users can read
  `C:\Share` itself, and nothing created under it (no `(OI)(CI)`).
- **Why:** a new folder is closed to domain users by default. They gain
  access only after an administrator grants it.
- **Background:** Linny found it on 2026-12-19 (KNOWLEDGE.md) and asked
  whether it was intended. The lab DC's permissions match (checked
  2026-12-26, KNOWLEDGE.md).
- **Revisit if:** the human wants new folders readable by default.
