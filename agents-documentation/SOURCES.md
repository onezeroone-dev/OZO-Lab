# Sources

| Source | Accessed | What it established | Status |
|---|---|---|---|
| [../README.md](../README.md), [../CHANGELOG.md](../CHANGELOG.md), [../LICENSE](../LICENSE), [../.gitignore](../.gitignore) | 2026-12-04 | Purpose (points to the write-up), version 1.0.0, GPL-2.0, what the build writes into the tree | Current |
| `../Builds/Windows Server/Autounattend.xml`, `../Builds/Windows Client/Autounattend.xml` | 2026-12-04 | Setup passes, static IP, autologon counts, firewall, domain join (read with secret values redacted) | Current |
| `../Builds/{Server,Client}/OZO AD Lab/*.ps1` | 2026-12-04 | What each boot phase configures; basis of KNOWLEDGE.md findings | Current |
| `../Builds/Windows Server/OZO AD Lab/ozo-ad-lab-configuration.json` | 2026-12-04 | Directory design (counts in KNOWLEDGE.md); contains plain-text user passwords | Current |
| `~/Git/Orchestrator/claude/labs/ozo-ad-lab.md` | 2026-12-04 | The lab as built 2026-09-28, credentials policy, DHCP race | Current |
| [OZO AD Lab Part I: Introduction](https://onezeroone.dev/active-directory-lab-part-i-introduction/) and the Architecture page | not yet read | The write-up this repo supports; read in M1 | To read |
| PSScriptAnalyzer 1.25.0 run (default rules) | 2026-12-04 | Baseline: 3 Errors in the server oobeSystem script, others clean | Current |
- **OZO Lab write-up, renamed** (https://onezeroone.dev/ozo-lab-part-i-introduction/ onwards; checked by the consultant with curl, 2026-12-05). All eight posts have new `ozo-lab-part-*` URLs and titles; the old `active-directory-lab-part-*` URLs give 301.
- **Windows Server 2025 Retail licence terms** and the Evaluation Center pages (read by Lawra 2026-12-05): no production use and no use after the evaluation period (180 days for Server, 90 for Windows 11 Enterprise); no publishing or transferring except as permitted. Basis of the README's licence paragraphs.
- **Microsoft Learn, `HideEULAPage`** (read by Lawra 2026-12-05): a supported unattend setting.
- **Microsoft Learn, Microsoft-Windows-Shell-Setup `ComputerName`** (https://learn.microsoft.com/windows-hardware/customize/desktop/unattend/microsoft-windows-shell-setup-computername, read 2026-12-07 by Pshelly): valid passes offlineServicing and specialize; max 15 bytes; omitted gives a random name. **Verified** (page). That this setup engine ignores the offlineServicing entry is **inferred** from the 2026-12-07 build, not documented.
- **Trademark policies, read by Lawra 2026-12-13:** debian.org/trademark (the sentence "Debian is a registered trademark owned by Software in the Public Interest, Inc."; no implied endorsement); almalinux.org/p/the-almalinux-os-trademark-usage-policy/ ("trademarks of AlmaLinux OS Foundation", not stated as registered; marks only on bit-for-bit official copies); linuxfoundation.org/legal/the-linux-mark (the required Linux sentence; product names with "Linux" need its free sublicence); mariadb.com/trademarks/ (registered trademark of MariaDB plc). Basis of D26.
- **OpenZFS docs, License page** (openzfs.github.io/openzfs-docs/License.html, read by Lawra 2026-12-13): OpenZFS is under the CDDL. openzfs.org blocks automated fetches; the mark's owner is unverified.
- **GNU GPL FAQ, "Is use within one organization or company distribution?"** (gnu.org/licenses/gpl-faq.html#InternalDistribution, read by Lawra and Commela 2026-12-13): copies within one organisation aren't distribution, in the FSF's reading.
