# OZO Lab Change Log

|Date|Version|Comment|
|----|-------|-------|
|2026-Dec-24|2.1.1|Changed: the files are now released under the GNU General Public License, version 3 only (GPL-3.0-only). Earlier releases keep the GNU General Public License, version 2 only (GPL-2.0-only).|
|2026-Dec-24|2.1.1|Changed: the domain controller installs OZOFiles 1.4.0, which no longer pulls in an extra copy of the OZO module.|
|2026-Dec-19|2.1.0|Fixed: the domain controller turns on access-based enumeration (people see only the folders they can open) for the `\\contoso.com\Share` namespace and its share once the namespace exists; a 2.0.0 build had it off on both, although the share is created with it on. If either step fails, the build warns and carries on, leaving that setting as it was.|
|2026-Dec-18|2.1.0|Changed: the domain controller installs OZO 1.10.0, OZOFiles 1.3.0, the new OZOStrings 1.5.0, `ozo-ad-manage-delegations` 1.0.1 and `ozo-ad-manage-directory-objects` 1.0.1; the client installs OZO 1.10.0. The two AD scripts now write report cells that Excel can't run as formulas.|
|2026-Dec-18|2.1.0|Changed: both machines install `ozo-windows-event-log-provider-setup` 1.1.0. The One Zero One log grows to 20 MB, the setup script exits with 1 when it fails (the domain controller's build warns, the client's build reports an error), and it checks OZOLogger 1.2.1's signatures and hashes.|
|2026-Dec-13|2.0.0|Renamed from OZO-AD-Lab. A major release, because a lab built from a 1.x release may need to start from the beginning: the tools that use this release have new names, it's extracted to `C:\ozo-lab`, and the lab switch is now `OZO Lab NAT` (an existing `OZO AD Lab NAT` switch still works). See the README's "Upgrading from a 1.x lab" section.|
|2026-Dec-13|2.0.0|Changed: the domain controller's build runs in stages chosen from marker files and the domain role, and retries a failed stage at the next logon, up to three times.|
|2026-Dec-13|2.0.0|Fixed: a damaged stage attempt-counter file now stops the retries with the usual message, instead of failing at every logon.|
|2026-Dec-13|2.0.0|Changed: every PowerShell Gallery install is pinned to an exact version, and the event log provider setup script runs only after a signature check.|
|2026-Dec-13|2.0.0|Added: the domain controller takes its time from public NTP servers when they can be reached, and otherwise keeps the Hyper-V host as its time source.|
|2026-Dec-13|2.0.0|Added: the client waits up to 45 minutes for the domain controller, joins the domain if Windows Setup didn't, sets first-logon policies, and shows a restart message that says whether it joined.|
|2026-Dec-13|2.0.0|Fixed: DFS Namespaces is installed, so the `\\contoso.com\Share` namespace can be created; the DHCP pool is `172.16.1.101` to `172.16.1.254`; the DHCP server starts after a delay, so Active Directory can confirm its authorization first.|
|2026-Dec-13|2.0.0|Removed: the Windows System Image Manager catalog files (`.clg`); Windows SIM creates them when needed.|
|2026-Dec-13|2.0.0|Fixed: the domain controller's second stage starts the DHCP Server service if needed and waits (up to 10 minutes) until it answers before configuring DHCP, then restarts it after authorizing it; the first build test failed with `Failed to get DNS setting for DHCP server` because the service wasn't answering yet.|
|2026-Dec-13|2.0.0|Fixed: the domain controller is named `dc` in the specialize pass of the answer file; newer Windows Server 2025 evaluation media ignored the old setting and gave it a random name, so DHCP never worked. Its first stage now stops, with a message, if the computer isn't named `dc`, and DHCP is configured on the local server.|
|2026-Dec-13|2.0.0|Fixed: the pinned PowerShell Gallery scripts are installed without their module dependencies (only the pinned modules are installed), so a new Gallery release of a dependency can no longer break or change the build, and each script's signature is checked before it's installed; the domain controller build failed when OZOLogger 1.2.0 was published.|
|2026-Dec-13|2.0.0|Changed: OZOLogger is pinned to 1.2.0 on both machines.|
|2026-Dec-13|2.0.0|Fixed: the domain controller's second stage waits for SYSVOL, restarts the DFS Namespace service once and retries creating `\\contoso.com\Share` every 30 seconds for up to 20 minutes; a fresh build failed with `One or more parameter values passed to the method were invalid` because the service wasn't ready to accept domain roots yet.|
|2026-Dec-13|2.0.0|Changed: a client that joined the domain restarts once more after the restart at the end of its build (about three minutes after it starts again), so the domain join and Group Policy settle before first use.|
|2026-Dec-13|2.0.0|Added: installer files for the OZO Linux Lab, which moved here from the OZO Kickstart Library and the OZO Preseed Library: a kickstart for an AlmaLinux 10 VM in `Builds/AlmaLinux`, and a preseed for a Debian 13 VM in `Builds/Debian`. `ozo-lab-customize-isos` builds them into custom ISOs.|
|2026-Dec-13|2.0.0|Added: tests for the Linux installer files, in `Tests/Linux`; run them with `Tests/Invoke-LinuxTests.ps1`, which needs the Windows Subsystem for Linux (WSL).|
|2026-Dec-13|2.0.0|Changed: the Windows build folders are renamed, from `Builds/Client` to `Builds/Windows Client` and from `Builds/Server` to `Builds/Windows Server`.|
|2026-Dec-13|2.0.0|Changed: the Linux lab's installer files install only on a Hyper-V virtual machine, and can't be told to skip that check. When they refuse a computer or its disk, they show a plain message saying why, that nothing was written and to turn the computer off, and wait.|
|2026-Dec-13|2.0.0|Added: the Linux lab's installer files add an SSH public key for root, if the ISO they're built into holds one, and stop the install if that key is damaged or missing.|
|2026-Dec-13|2.0.0|Fixed: the Linux lab's installer files find the VM's first disk by its SCSI address, not by the name `sda`, which another disk sometimes has. Before, such a start was refused.|
|2026-Dec-13|2.0.0|Changed: the lab's configuration no longer lets the `All GPO Delegates` group control the two default domain policies, because that amounts to control of the domain.|
|2026-Dec-13|2.0.0|Changed: the lab users' passwords never expire.|
|2026-Dec-13|2.0.0|Fixed: 13 of the lab configuration's OU delegations named the wrong group or OU. The seven for service accounts applied to each department's people instead, and six of the seven for servers gave the `Administration Servers Delegates` group control of the other departments' servers.|
|2026-Dec-13|2.0.0|Changed: the pinned versions are raised to OZO 1.9.1 and OZOLogger 1.2.1 on both machines, and to OZOAD 1.1.1, OZOFiles 1.2.0, `ozo-ad-manage-delegations` 1.0.0 and `ozo-ad-manage-directory-objects` 1.0.0 on the domain controller. Both scripts run only in Windows PowerShell 5.1, and exit with code `1` if anything fails.|
|2026-Dec-13|2.0.0|Changed: the lab users' titles, divisions and employee IDs in the configuration, which were ignored, are now written to Active Directory.|
|2026-Dec-13|2.0.0|Changed: when the Linux lab's ISO holds an SSH public key and the install adds it, root's password is locked and no longer expires, so `ssh root@<address>` works at once and the console refuses every password until `passwd` is run over SSH. Without a key, root's password still expires, as before.|
|2026-Dec-13|2.0.0|Added: the Linux lab's installer files log the name of the disk they chose to install on (`ozo-guard: The OS disk is /dev/...`), so each install's logs record it.|
|2026-Sep-21|1.0.0|Initial release.|
|2025-May-11|0.0.5|Updated dnf-automatic configuration to automagically install updates.|
|2025-Mar-02|0.0.4|Bug fixes.|
|2025-Feb-22|0.0.3|Added Linux automation scripts.|
|2025-Feb-16|0.0.2|Removed unused assets.|
|2025-Feb-16|0.0.1|Testing release.|
