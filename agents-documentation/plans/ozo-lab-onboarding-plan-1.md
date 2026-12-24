# OZO AD Lab: onboarding plan (variant 1)

Status: **Superseded** 2026-12-05. Never approved; the OZO Lab rework took over its work (PLAN.md M5, M7 to M9).

> **Superseded (2026-12-05).** This draft was never approved. The OZO Lab rework took over its work: sections (a) and (b) through the phase 1 reviews and the server and client fixes (PLAN.md M5, M7, M8), (c) through M9 (Commela), and (d) through the static suite in `Tests/` (M7). The opt-in post-build lab test set in (d) wasn't built; the global STATUS.md "Rebuild-day checks" do that job by hand. The repo was renamed from `OZO-AD-Lab` to `OZO-Lab` on 2026-12-05, and this file was renamed to match. The text below is kept as written, for history: it uses the old names and is out of date.

Author: Pshelly, 2026-12-04.

## Context

OZO-AD-Lab (v1.0.0, GPL-2.0) holds the content that becomes the lab: answer files, first-boot scripts and the directory configuration. Its GitHub release is pulled by OZO-AD-Lab-Implement-Customization-Prerequisites (`releases/latest`) and baked into the ISOs by OZO-AD-Lab-Customize-ISOs. It also supports a public write-up. Any change here changes the next lab build and what write-up readers download, so the live lab (used by other projects for integration tests) and the write-up must keep working.

## (a) Read and understand

Order:

1. The write-up from https://onezeroone.dev/active-directory-lab-part-i-introduction/, especially the Architecture page.
2. `~/Git/Orchestrator/claude/labs/ozo-ad-lab.md`.
3. `Builds/Server/Autounattend.xml`, then `specialize-synchronous.ps1`, then `oobesystem-synchronous.ps1` (both boots). Read answer files with secret values redacted; don't paste them into notes.
4. `Builds/Client/` the same way.
5. `ozo-ad-lab-configuration.json`, and the docs for the tools that consume it (`ozo-ad-manage-directory-objects`, `ozo-ad-manage-delegations`).
6. `CHANGELOG.md` and `.gitignore`.

Questions to answer:

- How and when is the configuration JSON applied?
- Are the committed credentials an accepted design choice (human's decision)?
- Where should the DHCP race fix live, and what is it?
- Which Gallery modules must the DC have, and should versions be pinned so a rebuild is reproducible?
- Why is the Domain firewall profile disabled on both machines, and does any test rely on it?

## (b) Initial code review (Pshelly)

Scope: the four build scripts and the two answer files (structure, not secret values). Checks:

- `Invoke-ScriptAnalyzer -Path .\Builds -Recurse` (baseline 2026-12-04: 3 Errors in the server oobeSystem script). Decide with the human which findings are accepted for a lab, and suppress those narrowly with a justification in a `PSScriptAnalyzerSettings.psd1`.
- Error handling: build steps that fail silently; the second-boot script cleaning up and rebooting regardless.
- Idempotency of each boot phase and the transcript-based phase detection.
- Reproducibility: unpinned `Install-Module`/`Install-Script` from the Gallery during the build.
- Filter-left and idiom nits (`Get-ADObject -Filter *` then `Where-Object`).
- Consistency of IPs, names and paths with the sibling scripts and the lab notes.

Early findings to confirm (details in `../KNOWLEDGE.md`):

- **Must fix or accept explicitly:** plain-text credentials committed (DSRM literal, domain-join credential, user passwords); the human decides.
- **Should fix:** no error handling in build scripts; DHCP cold-start race; unpinned module installs.
- **Consider:** firewall Domain profile disabled; phase detection by transcript file; filter left.

Output: one report grouped **must fix / should fix / consider**, each with `path:line`, why, and the fix as code. No changes until the human approves, and every change is validated by a lab rebuild the human runs.

## (c) Comments and documentation pass (Commela)

- House comment style in the four build scripts ("Schedule the run of the this script", "Add DHCP server in DC" with no comment on the registry line after it).
- The root README is a single link; consider a short description of the folder layout and how it fits the five sibling repos, plus a credits section (the consultant and Pshelly, from `agents-documentation/README.md`).
- CHANGELOG: entries mention Linux scripts that no longer exist; dates read oldest at the bottom, which is fine, but say when Linux support was removed.
- Alt text for the `Media/` images if they're used in the README (accessibility).

## (d) Tests

**CRITICAL: there is no automated test suite.** Per the global testing standard this is a critical missing element.

Proposed Pester 5/6 suite in `tests/`:

- `tests/Unit/` (static, any workstation, no lab):
  - Every `.ps1` under `Builds/` parses, and PSScriptAnalyzer reports nothing at Warning or Error beyond the documented suppressions.
  - Both `Autounattend.xml` files are well-formed XML and contain the expected passes and commands (the `robocopy` and the two script paths match the files that exist).
  - `ozo-ad-lab-configuration.json` parses; `SamAccountName`s are unique; every user's `Path` and every delegation's OU is defined in `ADOrganizationalUnits` or created by the build; every group a user joins exists; delegation identities exist.
  - Cross-file consistency: the DC IP, gateway, subnet and domain name agree between the answer files, the build scripts and the sibling scripts' defaults.
- `tests/Lab/` (opt-in, tagged `Lab`): post-build verification run through PowerShell Direct after the human rebuilds the lab: domain and forest mode, DNS zones, DHCP authorised with the expected scope, client joined and has a lease, share and DFS root present, OU, group and user counts match the JSON. Use the lab-runner pattern from the lab notes (child `powershell.exe` process, credentials built in-session, never written to disk).
- Command to document once it exists: `Invoke-Pester -Path .\tests\Unit -Output Detailed`.

## Teammates

- **PaulBlart:** the committed plain-text credentials (and the Base64-only "encrypted" ones), the disabled Domain firewall profile, RDP enabled on both machines, and unpinned Gallery installs on a DC. He should state the risk; the human decides whether to accept it.
- **Linny:** the DHCP cold-start race fix, DC network settings (DNS forwarders, 1.1.1.1 before promotion), DHCP scope starting at .1 with an exclusion, and the DFS and share design.
- **Lawra:** the WSIM catalog files in `WIM/` are generated from Microsoft's install images; check whether redistributing them in a GPL repo is fine. Also the employer acknowledgement pattern in the sibling READMEs.
- **Contesta:** once M4's suite is meant to be complete.
