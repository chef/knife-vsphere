# QMetry end-to-end testing

This Copilot CLI skill reads test commands from QMetry Test Management for Jira
(QTM4J Cloud), executes approved `bundle exec knife` commands from this repository,
and reports the results to the selected test cycle. It is an interactive workflow,
not a standalone test runner or an unattended CI job.

**These tests operate on real infrastructure.** Depending on the QMetry steps,
they can clone, customize, power on, bootstrap, and delete VMs, and create Chef
Server node/client records. A request to run tests is not approval to execute
the commands: review the masked dry run first.

## Prerequisites

- A repository checkout with its Ruby/Bundler dependencies available. Run
  `bundle install` if dependencies are missing, then confirm
  `bundle exec knife vsphere vm clone --help` displays help.
- Copilot CLI with repository skills enabled and permission to use this checkout.
  The skill is discovered from `.github/skills/qmetry-test-cycle/SKILL.md`; no
  global skill installation is necessary.
- Working [Knife vSphere configuration](../../../README.md#configuration),
  normally in `~/.chef/knife.rb`, with `vsphere_host`, `vsphere_user`,
  `vsphere_pass`, and `vsphere_dc`. Keep these values outside the repository.
  If you use another config file, provide its path when requesting the run so
  every Knife command can include `-c PATH`.
- Any Chef license and Chef Server credentials needed by the selected bootstrap
  commands. The Knife identity must be able to register test nodes/clients.
- Network/VPN access to vCenter **and to the guest's SSH or WinRM port**. Being
  able to open the vCenter console does not prove guest connectivity.
- Access to the QTM4J project and permission to read cycles/cases and create or
  update executions through its API.
- For the example local MCP setup below, Node.js and npm meeting the current
  [SmartBear MCP prerequisites](https://github.com/SmartBear/smartbear-mcp#prerequisites).

For Windows tests, prepare WinRM in the source VM and ensure the customization
specification leaves it reachable. Guest credentials must match the password
**after** Sysprep/customization, which may reset the Administrator password.
For client-installation tests, use an appropriately prepared source: a preinstalled
Chef client can cause bootstrap to skip installation even with a version flag.
The skill does not silently change the template, firewall, or installed software.

## Configure QTM4J MCP access

The skill uses only `qtm4j` tools for QMetry. The
[MCP configuration template](mcp-config.template.json) launches SmartBear's
official `@smartbear/mcp` package locally through `npx`.

1. Follow the [QTM4J integration guide](https://developer.smartbear.com/smartbear-mcp/docs/qtm4j-integration)
   to obtain an API key with access to your project.
2. Merge the template's `mcpServers.qtm4j` entry into your private Copilot CLI
   user configuration, `~/.copilot/mcp-config.json`. Preserve any existing
   servers; do not overwrite the whole file. Replace `<your QTM4J API key>`
   locally, and select the `QTM4J_BASE_URL` for your region.
3. Keep the populated configuration outside the repository and restrict access,
   for example with `chmod 600 ~/.copilot/mcp-config.json`.
4. Run `copilot mcp list` to check configuration discovery. In an interactive
   Copilot session, use `/mcp reload` after configuration changes and
   `/mcp get qtm4j` to inspect the server. Configuration discovery alone is not
   proof that authentication works; the skill checks tool access before a run.

The template uses `@smartbear/mcp@latest`, so the initial server startup may download
the package. Pin an organization-approved package version if required for
reproducibility. Do not put an actual API key in the checked-in template, a prompt,
or a PR. This workflow uses manual execution APIs rather than automation uploads;
it does not require the separate QTM4J automation-upload key.

## Configure guest placeholders locally

From the repository root:

```sh
cp test/e2e/config.template.yml test/e2e/config.yml
chmod 600 test/e2e/config.yml
git check-ignore test/e2e/config.yml test/e2e/results/probe.log
```

Edit `test/e2e/config.yml` locally. Both this file and generated results are
git-ignored. The template intentionally contains no working credentials.
If the guest password is missing, populate it privately in that file and confirm
readiness without sharing the value. Never paste passwords into the conversation;
later command/output redaction cannot remove them from conversation history.

| Key | Local value and meaning |
| --- | --- |
| `vm-name-timestamp` | A VM-name prefix, for example `knife-vsphere-e2e`. The skill resolves `{{vm-name-timestamp}}` to one unique VM name per case and uses it consistently throughout that case. |
| `connection-username` | The SSH/WinRM guest account, used when test data contains `{{connection-username}}`. |
| `connection-password` | The guest password, used when test data contains `{{connection-password}}`; never displayed or uploaded unmasked. |

These are **guest** credentials, not vCenter credentials. Commands, template names,
folders, customization specifications, and version arguments come from QMetry,
not this file. The skill asks about missing or unknown placeholders rather than
inventing values. A username hardcoded in QMetry is not silently overridden by
the local username setting.

## Run the skill

Start Copilot CLI from the repository root. Use `/skills` to confirm that
`qmetry-test-cycle` is available. You can invoke it explicitly:

```text
/qmetry-test-cycle CHEF-TR-3802 only CHEF-TC-23869 and CHEF-TC-23870
```

Or use a natural-language request:

```text
Run the QMetry cycle CHEF-TR-3802, only cases CHEF-TC-23869 and CHEF-TC-23870.
Read the latest steps and show the masked dry run before executing anything.
```

To select interactively, provide just the cycle:

```text
/qmetry-test-cycle CHEF-TR-3802
```

The example keys must exist and be accessible in your project; replace them with
the actual cycle and linked cases you intend to run. Use the complete
`CHEF-TR-...` cycle key, not a `CHEF-TC-...` test-case key. For all cases, or
all except a subset, state that selection in the request. No cases are linked or
unlinked as part of execution.

## Review and approve the run

The skill checks prerequisites, resolves the exact cycle, lists linked cases,
and reads every selected case's latest steps, test data, and expected results.
It asks about inconsistencies before proceeding, such as a Windows command with
a Linux description, malformed placeholders, mismatched VM names, or a requested
client version missing from the command. QMetry definitions are not silently fixed.

The masked dry run shows each case and step, its exact resolved command, target
VM name, intended effect, and any execution limit and cleanup policy. Review the
source VM, destination/folder scope, guest account, Chef version, and deletion
targets carefully. Approve only that displayed run. A retry or changed command
requires another dry run and approval.

After approval, commands run sequentially in case/step order. A successful exit
without `ERROR:` is necessary but not sufficient for a Pass: the expected result
must also be verified. For example, a version-pinned bootstrap that exits 0 but
runs an inherited, different Chef version fails its version expectation.

On failure, subsequent validation steps for the case are Not Executed. An explicit,
approved teardown may still run, but only for the VM positively identified as
created by that case. The skill does not delete the source, unrelated VMs, or
Chef Server records unless separately authorized by the displayed commands.
Deletion without `--purge` can leave Chef Server node/client records.

## Results and cleanup

Only after live execution finishes does the skill create a new execution for
each selected case in the specified cycle. Creation must be explicitly confirmed
for a case before any of its case/step results, comments, or actual results are
updated. If starting an execution fails, times out, or has an uncertain outcome,
the skill retains the logs and does not update that case or its steps: updates
resolve the latest existing execution and could otherwise overwrite a prior run.
Only independent cases may continue, and uncertain starts are not blindly retried.

For confirmed newly created executions, it reports the case and step results,
including reasons for skipped steps, and puts the masked command, exit code,
and **complete redacted stdout/stderr** in each executed step's actual result.
Passwords, tokens, license identifiers, and private-key material must be masked
before output is displayed, saved, or uploaded.

Full redacted logs are retained under the ignored `test/e2e/results/` directory.
All attempts are retained rather than overwriting evidence from a failed run.
The final report identifies the case result, step counts, VM name, cleanup
status, and whether QMetry reporting succeeded. The cycle is not marked Done.

If QMetry rejects the full output, or the available MCP tools cannot read back
the stored actual result, the skill retains the local log and reports that
limitation. An API acknowledgment is not independent proof of log completeness.
If a run is interrupted, cleanup is not assumed: any possible remaining VM and
incomplete QMetry updates must be reported.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Skill is not listed | Run from the checkout, inspect `/skills`, and check whether repository skills are disabled. |
| QTM4J tools unavailable | Check the local MCP server, API key, regional base URL, and project permissions before running live commands. |
| Clone works but bootstrap times out | Verify guest network routing, the SSH/WinRM listener, and the firewall profile and remote-address scope after customization. Do not disable the firewall as a workaround. |
| Guest authentication fails | Check the account and post-customization password in the guest console; do not print passwords in diagnostics. |
| Requested Chef version is not used | Inspect the actual client version banner and any "existing installation" message. Correct the test source or procedure with explicit approval rather than reporting a false Pass. |
| vCenter connectivity is lost mid-run | Stop unsafe follow-on work, retain logs, and report any VM whose cleanup cannot be verified. Do not retry creation or deletion blindly. |
| Starting a QMetry execution fails or is uncertain | Do not update that case or its steps, because the latest existing execution may belong to a prior run. Retain the logs and report that synchronization is blocked. |
| QMetry update fails or output cannot be verified | Keep the complete redacted local log and report the failed or unverified update explicitly. |
