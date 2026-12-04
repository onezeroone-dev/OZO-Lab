# Sources

| Source | Accessed | What it established | Status |
|---|---|---|---|
| [../README.md](../README.md), [../CHANGELOG.md](../CHANGELOG.md), [../LICENSE](../LICENSE), [../.gitignore](../.gitignore) | 2026-12-04 | Purpose (points to the write-up), version 1.0.0, GPL-2.0, what the build writes into the tree | Current |
| `../Builds/Server/Autounattend.xml`, `../Builds/Client/Autounattend.xml` | 2026-12-04 | Setup passes, static IP, autologon counts, firewall, domain join (read with secret values redacted) | Current |
| `../Builds/{Server,Client}/OZO AD Lab/*.ps1` | 2026-12-04 | What each boot phase configures; basis of KNOWLEDGE.md findings | Current |
| `../Builds/Server/OZO AD Lab/ozo-ad-lab-configuration.json` | 2026-12-04 | Directory design (counts in KNOWLEDGE.md); contains plain-text user passwords | Current |
| `~/Git/Orchestrator/claude/labs/ozo-ad-lab.md` | 2026-12-04 | The lab as built 2026-09-28, credentials policy, DHCP race | Current |
| [OZO AD Lab Part I: Introduction](https://onezeroone.dev/active-directory-lab-part-i-introduction/) and the Architecture page | not yet read | The write-up this repo supports; read in M1 | To read |
| PSScriptAnalyzer 1.25.0 run (default rules) | 2026-12-04 | Baseline: 3 Errors in the server oobeSystem script, others clean | Current |
