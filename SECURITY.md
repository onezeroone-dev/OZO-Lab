# Security policy

## Supported versions
Only the latest release of OZO Lab gets security fixes. Releases before 2.0.0, published as `OZO-AD-Lab`, aren't maintained.

## Reporting a vulnerability
Please report security problems privately, not in a public issue:

- **Preferred:** use GitHub's private vulnerability reporting: on this repository's **Security** tab, select **Report a vulnerability**.
- **Or by email:** alievertz@onezeroone.dev.

Say which release you used, what you found and how to reproduce it. This is a one-person project maintained in spare time: reports are read and answered as soon as possible, but there's no guaranteed response time, and fixes come with no warranty (see [License](README.md#license)).

## Risks accepted by design
OZO Lab is a disposable test lab. Some of its settings would be unsafe anywhere else, and they're deliberate. Reports about these alone aren't treated as vulnerabilities:

- **The lab's passwords are published on purpose.** Keep the lab on its own disposable network: never connect its switch to your local network (LAN) or expose it with port forwarding, and never reuse these passwords or the lab VMs for anything real.
- **The lab network isn't fully isolated: lab VMs can reach your LAN** through network address translation (NAT), with the host's IP address. So treat them as untrusted, and don't rely on the host's address to protect anything on your LAN.
- **Windows Firewall is off and Remote Desktop is on** in both Active Directory lab VMs.
- **The custom ISOs erase the first disk without asking,** and can't tell one VM from another. The Windows ones will erase a physical computer too. Boot each one only in the lab VM it's made for.

A way around one of these safeguards is still worth reporting: for example, a lab VM that can be reached from outside the host, a build that installs a module or script at a version it didn't pin, or a way to make a build run the event-log setup script without a valid signature from an allowed signer.
