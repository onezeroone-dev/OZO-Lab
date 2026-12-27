# Threat model

This file says what this repository protects, against whom, and which risks
are accepted. Security findings are rated against it.

Agreed with the human: 2026-12-26. Last security review: 2026-12-26 (Windows builds only; Linux installers 2026-12-12).

**Inherits from:** OZO Lab, the threat model shared by the lab's repositories. It's kept privately; what a reader needs from it is in [SECURITY.md](../SECURITY.md).

**Tier:** Published: other people build VMs from the release, where its files run unattended as SYSTEM, Administrator or root and erase the disk they start on.

"D" numbers are entries in this folder's `DECISIONS.md`.

## Worth protecting

- **What the release runs as.** Every file under `Builds/` runs with nobody
  watching and with the highest rights in each VM built from it: the
  specialize scripts as SYSTEM, the oobeSystem scripts as the built-in
  Administrator (on the domain controller, the domain's Administrator after
  promotion), the kickstart and preseed as root in the installer. The client
  also registers one task that runs as SYSTEM (D15).
- **No SSH public key in this repository.** A key in the kickstart or the
  preseed would give its holder root on every Linux VM that anyone builds
  from the release (D16, D19).

## In scope

- **What the VM builds download, and what each pin is.** Someone who can
  change one of these runs code inside a lab VM without having to reach it
  first, and from there has what the shared model's NAT row gives a lab VM.
  - PowerShell Gallery modules, three of them from other publishers (DSACL,
    ImportExcel, NTFSSecurity): exact version from `PSGallery` only. The
    build scripts check no hash or signer for modules. One exception to the
    exact version: on the domain controller, OZOFiles brings in the newest
    OZOLogger as a dependency, and the build removes it later in the same
    stage (L1 under "Noted, no change").
  - PowerShell Gallery scripts: the exact package, its id and version, and
    a valid signature from a signer on the allow-list (subject and issuer),
    checked before the copy and again before the one script the build runs
    (D13).
  - The NuGet package provider: exact version, from Microsoft's provider
    feed.
  - AlmaLinux: packages over HTTPS with the distribution's signatures;
    `zfs-release` by SHA-256; the `zfs-kmod` repository over plain HTTP
    with its metadata signature checked; three bats helper libraries by
    release tag and commit.
  - Debian: packages over HTTPS with apt's signatures; security updates
    from the installer's default source (see Accepted risks, row 3).
  - After the install, both Linux VMs install every update daily, so these
    pins describe the install, not the VM a week later.
- **The installers doing harm by themselves:** which disk each one erases.
  The Linux installers take the one disk at SCSI LUN 0; the Windows answer
  files take disk 0.

## Out of scope

- **The lab domain's own contents:** the users, groups, delegations, Group
  Policy rights and share permissions in `ozo-ad-lab-configuration.json`. A
  mistake there is a bug, and is fixed because people learn from the lab
  (D20, D21); it isn't a security finding.
- **A hypervisor set up to show Hyper-V's SMBIOS strings.** The Linux guards
  then pass, as they do in the nested test guests (D18).

## Safety mechanisms

- **The Linux guards have no override** (D18). A refused install shows the
  reason, waits for good and, on Debian, first takes back the answers that
  let partitioning run unasked (D22). Both wait for udev before they list
  the disks (D24), and refuse two disks at LUN 0 rather than guess.
- **The Windows answer files have no guard at all:** started on a physical
  computer, they erase it. The README and `SECURITY.md` say so.
- **The domain controller's stages:** marker files, at most three attempts
  for each stage, then the rerun task is removed; a counter that can't be
  read counts as the limit reached (D2).
- **The client's final restart:** the task removes itself before it
  restarts, and a marker stops a second registration (D15).
- **The suites fail if a key is put in the kickstart or the preseed** (D19).

Security controls this repo adds, in the shared model's sense: the signer
allow-list and the package id and version check (on the client, a script
that fails the check isn't run, and the build finishes with errors; D3);
the permissions on the domain controller's `C:\ProgramData\OZO AD Lab`,
which only administrators can change and which holds the rerun script,
markers and counters; and on the Linux VMs, SSH by
key only, with root's published password expired as the first step and
locked once the ISO's key is installed (D22, D25).

## Accepted risks

| # | Risk accepted | Why | Accepted | Reopen when |
|---|---|---|---|---|
| 1 | A Hyper-V VM with a pass-through physical disk at SCSI LUN 0 meets the Linux guard, so that disk would be erased. The guard doesn't look at the VM's whole set of disks. | The lab's VMs never have one; checking every disk wasn't built, by decision (D18). | 2026-12-09; the pass-through case 2026-12-26 | A lab VM moves to another hypervisor, or Hyper-V's SMBIOS strings change. |
| 2 | A data disk attached by hand at SCSI location 0, in place of the OS disk, is erased if it's big enough (70 GiB for AlmaLinux, 36 GiB for Debian). Low. | The lab's own scripts never put a data disk there; the README and both file headers warn (D24, L2). | 2026-12-12 | The VMs get a second SCSI controller with a disk at LUN 0, or `ozo-lab-create-vms` stops putting the OS disk there. |
| 3 | The Debian VM takes its security updates over HTTP, the installer's default. Someone on the network path can see or hold back an update; apt's signature check stops a changed one. Low. | Kept on Debian's default (D16). | 2026-12-09 | The preseed's package sources next change, or anything weakens apt's signature check for that source. |

## Noted, no change

- **NTFSSecurity stays at 4.2.6;** 5.0.0, the first release since 2019,
  hasn't been reviewed (D4, D21). Precondition: someone who can publish as
  that module's author; the pin keeps their release out. Review of
  2026-12-05 (M2).
- **Nothing runs the suites or scans dependencies automatically:** the
  repository has no CI workflow, so the tests run by hand before a release.
  No precondition; informational. Review of 2026-12-05.
- **The README's NAT warning is reasoned, not measured** (M3): no test has
  shown a lab VM's traffic arriving on a LAN with the host's address.
  Precondition: a lab VM that has been taken over. Review of 2026-12-05;
  closed without a test on 2026-12-12.
- **The domain controller's rerun task stays registered,** at logon and with
  full rights, until its stage succeeds or fails three times (L8, D2).
  Precondition: an administrator inside the lab VM. Review of 2026-12-05
  (out of scope since 2026-12-26).
- **The installers add whatever key the ISO carries** without showing it or
  asking anyone to compare a fingerprint; they log the fingerprints in
  `/root/ozo-root-key.log` (D19). Precondition: someone who can change the
  ISO before it's used. Review of 2026-12-10 (out of scope since
  2026-12-26).
- **The domain controller's build downloads the newest OZOLogger** (L1). Low.
  OZOFiles 1.4.0 asks for OZOLogger 1.1.0 or later, so the newest one sits
  beside the pinned one until the build removes it, before the event log
  provider setup runs. No way to make it run in that time was found, though
  the search wasn't exhaustive. Precondition: someone who can publish
  OZOLogger as us. Review of 2026-12-26.
- **Gallery modules are checked by version only,** not by hash or signer
  (I1). Informational. DSACL 1.0.0, ImportExcel 7.8.10 and NTFSSecurity
  4.2.6 aren't signed, so only a hash could cover them. Precondition:
  someone who can make the Gallery serve different content for a version
  already published (a Gallery compromise, out of scope, or a broken TLS
  connection). Review of 2026-12-26.
- **The domain controller tries the pinned NuGet provider only once** (I2),
  in the specialize pass; the client tries again. Informational. If that
  try fails, `Install-Module` would probably fetch the newest provider
  instead (inferred, not run). Precondition: no network during that pass,
  then someone who controls Microsoft's provider feed (out of scope).
  Review of 2026-12-26.
