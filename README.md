# OZO Lab

## Description
This repository holds the build files for the One Zero One (OZO) Lab: disposable Hyper-V virtual machines (VMs) to learn on and test against. There are two labs, and you can build either or both:

- **The Active Directory lab** has a domain controller (`dc.contoso.com`) and a Windows 11 client. Its files are Windows Setup answer files and PowerShell scripts.
- **The Linux lab** has an AlmaLinux VM and a Debian VM. Its files are the answer files for their installers; see [The Linux installer files](#the-linux-installer-files).

The files are copied onto custom installer ISOs (disc images), which then build each VM without anyone at the keyboard, apart from one key press to start each Windows VM.

The lab is for anyone who wants a real Active Directory domain, or Linux servers, on a single Windows computer with Hyper-V. The [OZO Lab series](https://onezeroone.dev/ozo-lab-part-i-introduction/) explains it step by step.

You don't usually download this repository yourself: `ozo-lab-implement-prerequisites -Customization` downloads the release it was tested with and checks it. This README describes what the release contains, what the builds do, and what to expect while the VMs install.

This repository was named `OZO-AD-Lab` until December 2026. Version 2.0.0 is the first release under the new name; if you have a lab built from a 1.x release, see [Upgrading from a 1.x lab](#upgrading-from-a-1x-lab).

## Security warning
The lab's passwords are published on purpose. Keep the lab on its own disposable network: never connect its switch to your local network (LAN) or expose it with port forwarding, and never reuse these passwords or the lab VMs for anything real.

Expect lab VMs to be able to reach your LAN through network address translation (NAT). Windows NAT (WinNAT) is designed to forward their traffic to any address the host can reach, including other machines on your LAN, and to send it with the host's IP address. This follows from how NAT works; it hasn't been measured in this lab. A machine on your LAN then can't tell lab traffic from the host's own, so firewall rules or Secure Shell (SSH) `from=` restrictions that allow the host also allow every lab VM. Treat the lab VMs as untrusted, and don't rely on the host's address to protect anything on your LAN.

Some settings make the lab easy to use and are unsafe anywhere else:

- **Windows Firewall is off and Remote Desktop is on** in both Windows VMs. The firewall is off for every network profile.
- **The custom ISOs erase the first disk without asking.** Boot the ISOs only in the lab VMs, never on a physical computer. The Linux installers refuse any computer that isn't a Hyper-V VM; Windows Setup doesn't.
- **Windows Setup's licence page is skipped** by the answer files, which accept Microsoft's licence terms for you; see [License](#license).

The Active Directory lab's accounts and passwords are listed on the series' [Architecture page](https://onezeroone.dev/ozo-lab-part-i-architecture/).

To report a security problem, see [SECURITY.md](SECURITY.md).

## Where this release fits
Building a lab takes these steps. Each one has its own tool and its own page in the series.

|Step|Tool|Series page|
|----|----|-----------|
|1. Prepare a host to build the ISOs; this downloads this release to `C:\ozo-lab`|`ozo-lab-implement-prerequisites -Customization`|[Part II: Customization Prerequisites](https://onezeroone.dev/ozo-lab-part-ii-customization-prerequisites/)|
|2. Build the custom ISOs from this release and the original installer ISOs|`ozo-lab-customize-isos`|[Part II: Customize the Installer ISOs](https://onezeroone.dev/ozo-lab-part-ii-customize-the-installer-isos/)|
|3. Prepare a host to run the lab|`ozo-lab-implement-prerequisites -Installation`|[Part III: Installation Prerequisites](https://onezeroone.dev/ozo-lab-part-iii-installation-prerequisites/)|
|4. Create the VMs|`ozo-lab-create-vms`|[Part III: Create the Virtual Machines](https://onezeroone.dev/ozo-lab-part-iii-create-the-virtual-machines/)|
|5. Start the VMs and let them install|This release, on the ISOs|[Part III: Install the VMs](https://onezeroone.dev/ozo-lab-part-iii-install-the-vms/)|

Steps 1 and 2 can be done once, by one person, who then hands the custom ISOs to whoever does steps 3 to 5 in the same organisation. For steps 2 and 4, add `-AD` for only the Active Directory lab, or `-Linux` for only the Linux lab. The series pages cover the Active Directory lab.

## Release contents
|Path|What it is|
|----|----------|
|`Builds/Windows Server/Autounattend.xml`|The domain controller's Windows Setup answer file.|
|`Builds/Windows Server/OZO AD Lab/specialize-synchronous.ps1`|Runs once during Windows Setup: sets the domain controller's address and installs its Windows roles.|
|`Builds/Windows Server/OZO AD Lab/oobesystem-synchronous.ps1`|Runs at logon: creates the forest, then configures DNS, DHCP, organizational units, the file share and the time source.|
|`Builds/Windows Server/OZO AD Lab/ozo-ad-lab-configuration.json`|The lab's users, groups, organizational units, delegations and Group Policy settings, read by `ozo-ad-manage-directory-objects` and `ozo-ad-manage-delegations`.|
|`Builds/Windows Client/Autounattend.xml`|The client's Windows Setup answer file. It joins the client to `contoso.com`.|
|`Builds/Windows Client/OZO AD Lab/specialize-synchronous.ps1`|Runs once during Windows Setup: installs the pinned NuGet package provider, sets the execution policy and enables the local Administrator account.|
|`Builds/Windows Client/OZO AD Lab/oobesystem-synchronous.ps1`|Runs at the first logon: sets the first-logon policies, waits for the domain controller, joins the domain if Setup didn't, installs the OZO modules and restarts, then once more after that startup if it joined.|
|`Builds/AlmaLinux/ozo-linux-lab-almalinux-10-vm.cfg`|The kickstart (installer answer file) for the Linux lab's AlmaLinux 10 VM.|
|`Builds/Debian/ozo-linux-lab-debian-13-vm.cfg`|The preseed (installer answer file) for the Linux lab's Debian 13 VM.|
|`ISO`, `WIM`|Working folders, empty in the release. `ozo-lab-implement-prerequisites` downloads the original installer ISOs to `ISO`, and adds a `Mount` folder; `ozo-lab-customize-isos` uses all three to build the custom ISOs.|
|`Media`|Diagrams and screenshots of the lab.|
|`Tests`|Static tests for the build files, with the Linux ones in `Tests/Linux`; see [Running the tests](#running-the-tests). The release archive leaves this folder out.|
|`SECURITY.md`|How to report a security problem, and the risks the lab accepts by design.|

On each Windows ISO, the build files are in the `OZO AD Lab` folder. Windows Setup copies that folder to `C:\ProgramData\OZO AD Lab` in the VM, and each script writes its log (a PowerShell transcript) there. The answer files expect the ISO in the VM's first DVD drive, `D:`, which is what `ozo-lab-create-vms` sets up.

## The lab network
|Item|Value|
|----|-----|
|Hyper-V switch|`OZO Lab NAT` (or `OZO AD Lab NAT` on a host prepared for a 1.x lab)|
|Host address (the lab's gateway)|`172.16.1.1/24`|
|Domain controller|`dc.contoso.com`, `172.16.1.2`, static|
|Linux lab's AlmaLinux VM|`ozo-lab-alma10`, `172.16.1.3`, static|
|Linux lab's Debian VM|`ozo-lab-debian13`, `172.16.1.4`, static|
|DHCP pool, served by the domain controller|`172.16.1.101` to `172.16.1.254`; `.1` to `.100` are left for static addresses|
|Domain|`contoso.com` (NetBIOS name `CONTOSO`)|
|Time zone, language and keyboard|UTC, English (United States), US keyboard|

The client gets its address from the domain controller's DHCP server, so it has no network until the domain controller is running.

## What the domain controller build does
During Windows Setup, the specialize script sets the static address, installs Active Directory Domain Services, DHCP, DFS Namespaces, DFS Replication, File Server Resource Manager and the management tools, and installs the pinned NuGet package provider.

At logon, the oobeSystem script runs in two stages, with a restart after each:

1. **First stage:** checks that the computer is named `dc` (if it isn't, the stage stops before creating anything, and is retried at the next logon), enables Remote Desktop, sets the execution policy to `RemoteSigned`, installs the pinned PowerShell Gallery modules and scripts, runs the OZO Windows Event Log Provider setup (only if its signature checks out), and creates the `contoso.com` forest.
2. **Second stage:** adds the reverse lookup zone, authorizes and configures DHCP, creates the `Domain Groups` and `Domain Users` organizational units and moves the default groups and users into them, creates the `C:\Share` folder and SMB share, adds the `\\contoso.com\Share` DFS namespace, and sets the time source. Just after promotion, the DFS Namespace service can refuse the namespace for several minutes, so the stage keeps trying for up to 20 minutes (after waiting up to 10 minutes for `\\contoso.com\SYSVOL`); a slow second stage is normal.

Every step checks first, so a stage can safely run again. A stage that fails doesn't restart the domain controller; it runs again at the next logon, up to three times. After the third failure it stops retrying. To finish by hand, read the logs in `C:\ProgramData\OZO AD Lab`, fix the cause, delete that stage's `stage-<n>-attempts.txt` file there, and run `C:\ProgramData\OZO AD Lab\oobesystem-synchronous.ps1` as Administrator.

### The domain controller's time source
The domain controller is the time source for the whole domain. The second stage points it at public Network Time Protocol (NTP) servers (`time.windows.com`, `0.pool.ntp.org` and `1.pool.ntp.org`), so the domain doesn't follow the host's clock, and turns off the Hyper-V time provider.

It first checks that NTP gets out through the host's NAT. If it doesn't, the domain controller keeps the Hyper-V host as its time source. If the change fails part-way, the script turns the Hyper-V provider back on. Either way, the stage never fails over the time source: problems are logged as warnings.

### Pinned software
Everything the builds keep from the PowerShell Gallery is pinned to an exact version. There's one brief exception on the domain controller: OZOFiles accepts any OZOLogger from 1.1.0 up, so installing it can bring in a newer OZOLogger than the pinned one. The build then shows a warning and removes the newer version before it runs the OZO Windows Event Log Provider setup script.

Modules are pinned by version only: the build scripts don't check a module's hash or signer. At the pinned versions, DSACL, ImportExcel and NTFSSecurity aren't signed by their publishers.

Scripts are checked further. Each pinned script is downloaded as its exact Gallery package and installed without its dependencies, which are pinned separately in the table below, and only if it has a valid signature from the maintainer's code-signing certificates. The OZO Windows Event Log Provider setup script's signature is checked again before it runs. On the domain controller, a bad signature fails the stage, which is then retried; on the client, it's logged and the build carries on.

|Item|Version|Installed on|
|----|-------|------------|
|NuGet package provider|2.8.5.208|Both|
|DSACL|1.0.0|Domain controller|
|ImportExcel|7.8.10|Domain controller|
|NTFSSecurity|4.2.6|Domain controller|
|OZO|1.10.0|Both|
|OZOAD|1.1.1|Domain controller|
|OZOFiles|1.4.0|Domain controller|
|OZOLogger|1.2.1|Both|
|OZOStrings|1.5.0|Domain controller|
|ozo-ad-manage-delegations|1.0.1|Domain controller|
|ozo-ad-manage-directory-objects|1.0.1|Domain controller|
|ozo-windows-event-log-provider-setup|1.1.0|Both|

## What the client build does
Windows Setup joins the client to `contoso.com` and lets Setup choose the computer name, so you can install any number of clients from the same ISO. At the first logon, the oobeSystem script:

1. enables Remote Desktop and sets the first-logon policies (see the next section);
2. waits up to 45 minutes for the domain controller, renewing its DHCP lease while it has no address;
3. joins the domain, if Windows Setup's join didn't work (it fails without a message when the domain controller isn't ready yet);
4. installs the pinned NuGet provider, the OZO and OZOLogger modules and the event log provider setup script, and runs that script only if its signature checks out;
5. shows a restart message and restarts;
6. if it joined the domain, restarts once more after it starts again, so the domain join and Group Policy settle before first use. A one-shot scheduled task (`OZO AD Lab Final Restart`, run as SYSTEM) starts two minutes after startup, removes itself, and restarts the client one minute later, so this happens only once.

The client has no retry: a failed step is logged, and the build carries on.

### First-logon policies
The client sets three policies for every account that signs in later, so a new lab user goes straight to the desktop:

- no privacy settings page at first sign-in;
- no first sign-in animation;
- no Microsoft Edge first-run pages.

## The Linux installer files
`Builds/AlmaLinux` and `Builds/Debian` each hold an installer answer file for one VM of the OZO Linux Lab: AlmaLinux 10 and Debian 13, as Hyper-V Generation 2 VMs on the lab network. `ozo-lab-customize-isos` builds each file into a custom ISO, and `ozo-lab-create-vms -Linux` creates the VMs. The files have been tested in nested VMs and installed on Hyper-V VMs from the custom ISOs.

Each VM gets a static address, so it doesn't need the domain controller. It also gets automatic updates that never restart it, and test tools that include MariaDB (listening on the VM itself only) and OpenZFS. The header of each file lists what it installs, the VM it expects, and known pitfalls.

### Starting the install
Each ISO shows a menu with one entry, and starts the install after 60 seconds, or at once if you press Enter. The install then runs by itself.

### Disks
Each install erases the VM's first disk, without asking, and leaves the VM's other disks alone. The first disk is the one at SCSI address (LUN) 0, whatever Linux names it. Before it writes anything, it stops if:

- the computer isn't a Hyper-V VM;
- the first disk is missing or too small (under 70 GiB for AlmaLinux, or 36 GiB for Debian), or there's more than one;
- the ISO should hold an SSH public key, but the key is missing or, on AlmaLinux, damaged.

It then shows the reason and waits until you turn the VM off. On Debian, a damaged key stops the install near its end instead, with an error message.

The install can't tell one Hyper-V VM from another, so attach each ISO only to the VM it's for.

**Warning:** never attach a data disk at SCSI location (LUN) 0. The install takes whatever disk is there for the OS disk, so a data disk there in place of the OS disk is erased if it's big enough (70 GiB for AlmaLinux, 36 GiB for Debian). `ozo-lab-create-vms -Linux` always puts the OS disk at location 0 and the data disks after it.

If you suspect that someone has broken into a Linux VM, delete the VM **and all its disks**. Reinstalling isn't enough, because it keeps the data disks.

### First login
The `root` account has the published password `password`. SSH (Secure Shell) accepts `root` by key only, never by password. How you log in first depends on the ISO:

- **The ISO was built with your SSH public key** (`ozo-lab-customize-isos -PublicKeyPath`). The install adds your key and locks root's password, so nobody can use the published one. Connect with SSH straight away; nothing asks for a password.

  ```powershell
  # The AlmaLinux VM
  ssh root@172.16.1.3

  # The Debian VM
  ssh root@172.16.1.4
  ```

  The VM's console in Hyper-V refuses every password while it's locked. To use the console too, run `passwd` over SSH and choose a password.

- **The ISO was built without a key.** The password expires during the install, so you must choose a new one the first time you log in. Log in at the VM's console in Hyper-V and change the password. Then, still at the console, add your public key to `/root/.ssh/authorized_keys`.

Don't hand out an ISO built with your key, because the key controls every VM installed from it. [Add an SSH key to the Linux ISOs](https://github.com/onezeroone-dev/OZO-Lab-Customize-ISOs#add-an-ssh-key-to-the-linux-isos) says more.

## Installing the Windows VMs
### Start order
Start the domain controller first, or start both VMs together. The client waits up to 45 minutes for the domain controller to answer, so it doesn't matter which one finishes installing first.

The first time each VM starts from its ISO, Windows Setup shows "Press any key to boot from CD or DVD"; press a key in the VM's console window within a few seconds, or the VM won't start the installation.

### The client's restart message
When its build finishes, the client shows one of two messages before it restarts:

- **"... this computer joined contoso.com. Restarting in 60 seconds, and once more about three minutes after that startup, ..."** The client restarts in one minute; about two minutes after it starts again, it shows "OZO AD Lab: one last restart ..." and restarts a minute later. Wait for that second restart before you sign in. If the client couldn't schedule the second restart, the message leaves out "and once more ...", says "finished with errors", and the client restarts only once.
- **"... this computer did NOT join contoso.com. ..."** The client restarts in ten minutes, which gives you time to read the message. To stop the restart, run `shutdown /a`. The log, `C:\ProgramData\OZO AD Lab\oobesystem-synchronous.log`, says what went wrong.

If either message says "finished with errors", a later step failed; the log says which.

If the client didn't join, start the domain controller and wait until its setup finishes. Then, on the client, run this in an elevated PowerShell session:

```powershell
Add-Computer -DomainName contoso.com -Credential CONTOSO\Administrator -Restart
```

### Signing in to the client
After the client restarts, the sign-in screen offers the local Administrator account, which Windows Setup used to build it. Choose **Other user** instead, and sign in as `CONTOSO\Administrator` or as one of the lab users.

### Adding the lab's users, groups and delegations
The builds create the domain, but not the lab's users, groups and delegations. To add them, sign in to the domain controller as `CONTOSO\Administrator` and run, in an elevated Windows PowerShell 5.1 session (`powershell.exe`):

```powershell
ozo-ad-manage-directory-objects.ps1 -Configuration "C:\ProgramData\OZO AD Lab\ozo-ad-lab-configuration.json"
ozo-ad-manage-delegations.ps1 -Configuration "C:\ProgramData\OZO AD Lab\ozo-ad-lab-configuration.json"
```

Neither script runs in PowerShell 7. Each one exits with code `1` if anything fails.

Each lab user's title, division and employee ID in the configuration are written to Active Directory, where other accounts in the domain may be able to read them. If you edit the configuration, leave out anything you don't want there.

[Part III: Install the VMs](https://onezeroone.dev/ozo-lab-part-iii-install-the-vms/) describes this step.

### Optional: management tools on the client
To manage Active Directory from the client, you can add the Remote Server Administration Tools (RSAT) for Active Directory. In an elevated PowerShell session on the client, run:

```powershell
Get-WindowsCapability -Online -Name Rsat.ActiveDirectory* | Add-WindowsCapability -Online
```

This command hasn't been tested in the lab yet.

## Windows System Image Manager catalogs
Releases before 2.0.0 included two Windows System Image Manager (Windows SIM) catalog files (`.clg`) in the `WIM` folders. They were generated from Microsoft's installation images, so they're no longer shipped. If you edit the answer files with Windows SIM, it offers to create the catalog the first time you open each Windows image; let it.

## Upgrading from a 1.x lab
Version 2.0.0 changes so much that a lab built from a 1.x release may need to start from the beginning. In particular:

- The tools that use this release have new names: `ozo-lab-implement-prerequisites` replaces both earlier prerequisites scripts, `ozo-lab-customize-isos` replaces `ozo-ad-lab-customize-isos`, and `ozo-lab-create-vms -AD` replaces `ozo-ad-lab-create-vms`.
- The release is extracted to `C:\ozo-lab`, not `C:\ozo-ad-lab`.
- The lab switch is named `OZO Lab NAT`. A host with the earlier `OZO AD Lab NAT` switch keeps working, because the new scripts find and use it.
- The custom ISOs must be rebuilt from this release to get its fixes. VMs built from 1.x ISOs don't change; rebuild them to get the new behaviour.

## Running the tests
There are two sets of tests, for the Windows and the Linux build files. Both are static: they check the files without installing anything, and don't need Hyper-V, a lab VM or a network.

### The Windows build files' tests
These tests read the answer files, the build scripts and the configuration file. They use [Pester](https://pester.dev) 5.5 or later and [PSScriptAnalyzer](https://learn.microsoft.com/powershell/utility-modules/psscriptanalyzer/overview). From the repository root, run them in both PowerShell 7 and Windows PowerShell 5.1:

```powershell
pwsh -NoProfile -File .\Tests\Invoke-Tests.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-Tests.ps1
```

Add `-Output Detailed` to list every test. The test script exits with `0` only when the whole run passed. Otherwise it exits with the number of failed tests, test files and setup blocks (at least `1`), so a test file that fails to load also fails the run. Skipped tests don't change the exit code, but the script writes a warning for each one, with the reason when there is one.

If Pester 5.5 or later or PSScriptAnalyzer isn't installed, the run fails. To install them, run the commands below; `-Force` installs Pester beside the Pester 3.4.0 that ships with Windows.

```powershell
Install-Module -Name Pester -Scope CurrentUser -Force -SkipPublisherCheck
Install-Module -Name PSScriptAnalyzer -Scope CurrentUser
```

### The Linux installer files' tests
These tests check the kickstart and the preseed, then run a self-test that breaks copies of them and confirms that the checks notice. They run in two Windows Subsystem for Linux (WSL) distributions, `AlmaLinux-10` and `Debian`. Install each with `wsl --install <name>`, and then, as root, the packages its tests need.

In `AlmaLinux-10`:

```sh
dnf install python3 pykickstart epel-release
dnf install ShellCheck
```

In `Debian`:

```sh
apt install shellcheck python3
```

Then, from the repository root, run:

```powershell
pwsh -NoProfile -File .\Tests\Invoke-LinuxTests.ps1
```

In Windows PowerShell 5.1, use `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-LinuxTests.ps1`. To run only one suite, add `-Suite AlmaLinux` or `-Suite Debian`. A run of both takes about 27 minutes. The script exits with one of these codes:

|Exit code|Meaning|
|---------|-------|
|0|Every suite passed.|
|1|A suite failed.|
|2|A suite couldn't run, for example because WSL, a distribution or a package it needs is missing, or a suite ended before saying that its checks passed.|

### What the tests can't show
The tests can't show how the builds behave in a real VM; only building the lab does that.

## Changelog
See [the OZO Lab change log](CHANGELOG.md).

## License
Copyright (C) 2025-2026 Andy Lievertz.

The files in this repository are free software, released under the [GNU General Public License, version 3 only (GPL-3.0-only)](LICENSE). They come with no warranty, to the extent permitted by law; see sections 15 and 16 of the licence. Releases before 2.1.1 were released under the GNU General Public License, version 2 only (GPL-2.0-only), and keep it.

The Windows installation media and evaluation software that the lab is built from aren't part of this repository. They come from Microsoft, under Microsoft's own licence terms, which this licence doesn't change. Among other things, those terms say that you may not use evaluation software in a production environment or after its evaluation period ends: 180 days for Windows Server 2025 and 90 days for Windows 11 Enterprise. Rebuild the lab for testing as often as you need, but not just to keep using the evaluation software past its evaluation period.

The answer files accept Microsoft's licence terms during Windows Setup (`AcceptEula` and `HideEULAPage`), so Setup doesn't show them. By installing the lab VMs, you accept those terms. To read them in an installed VM, run `winver` and select *Microsoft Software License Terms*.

The custom Windows ISOs contain Microsoft's evaluation software, so the same terms apply to them. Hand them only to people building the lab for the same organisation as you; anyone else should download the evaluation ISOs and build their own. Don't publish them, and see [Hand over the custom ISOs](https://github.com/onezeroone-dev/OZO-Lab-Customize-ISOs#hand-over-the-custom-isos) in the `ozo-lab-customize-isos` README before you hand them to anyone.

The files in this repository and the custom Linux ISOs don't contain OpenZFS; each Linux VM downloads it while it installs. The AlmaLinux VM installs prebuilt ZFS kernel module packages from the OpenZFS project's repository at zfsonlinux.org. The Debian VM compiles the module itself, from the source in Debian's contrib archive area, using Dynamic Kernel Module Support (DKMS). OpenZFS is licensed under the Common Development and Distribution License (CDDL), and the Linux kernel under the GNU General Public License, version 2. The two licences are widely considered incompatible, and whether a compiled ZFS module may be distributed together with the kernel is disputed. An installed VM's disks hold both, so before you share a disk image or an export of an installed VM, check what both licences require.

## Trademarks
AlmaLinux is a trademark of the AlmaLinux OS Foundation. Debian is a registered trademark owned by Software in the Public Interest, Inc. Linux is the registered trademark of Linus Torvalds in the U.S. and other countries. MariaDB is a registered trademark of MariaDB plc. Active Directory, Hyper-V, Microsoft Edge, PowerShell, Windows and Windows Server are trademarks of the Microsoft group of companies. GitHub is a trademark of GitHub, Inc. Claude and Claude Code are trademarks of Anthropic. This project isn't affiliated with, sponsored by or endorsed by any of these organisations; their names are used only to identify the software that the lab works with or was built with.

Contoso is a fictitious company that Microsoft uses in its documentation. The lab uses `contoso.com` only as the name of its disposable test domain.

## Acknowledgements
Special thanks to my employer, [Sonic Healthcare USA](https://sonichealthcareusa.com), who supports the growth of my PowerShell skillset and enables me to contribute portions of my work product to the PowerShell community.

The maintainer wrote versions 0.0.1 to 1.0.0 of this project. Version 2.0.0 and later were developed with Claude (Anthropic) through Claude Code. The maintainer directed and reviewed that work and remains responsible for the whole project.
