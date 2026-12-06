# One Zero One AD Lab
For instructions on implementing this lab, please see [OZO AD Lab Part I - Introduction](https://onezeroone.dev/active-directory-lab-part-i-introduction/).

## Security warning
The lab's passwords are published on purpose. Use the lab only on an isolated, disposable network: never connect its switch to your LAN or expose it with port forwarding, and never reuse these passwords or the lab VMs for anything real.

Lab VMs can reach your local network through NAT. Windows NAT (WinNAT) forwards their traffic to any address the host can reach, including other machines on your LAN, and that traffic arrives with the host's IP address. A machine on your LAN therefore can't tell lab traffic from the host's own, so firewall rules or SSH `from=` restrictions that allow the host also allow every lab VM. Treat the lab VMs as untrusted, and don't rely on the host's address to protect anything on your LAN.

## Tests
Static checks of the answer files, build scripts and directory configuration (no Hyper-V, lab VM or network needed; requires Pester 5.5 or later and PSScriptAnalyzer):

```powershell
pwsh -NoProfile -File .\Tests\Invoke-Tests.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-Tests.ps1
```
