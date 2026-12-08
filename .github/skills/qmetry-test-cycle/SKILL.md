---
name: qmetry-test-cycle
description: 'Run a QMetry (QTM4J Cloud) test cycle for knife-vsphere: read linked test cases and steps, resolve placeholders, show a masked dry run, run approved knife vsphere commands against vCenter, and report results to QMetry. Use when asked to run a QMetry cycle, run knife-vsphere e2e tests, or sync e2e results into QMetry.'
argument-hint: 'Optional QMetry test cycle key, e.g. CHEF-TR-3802. Optionally which cases to run or skip.'
user-invocable: true
---

# knife-vsphere QMetry Test Cycle Runner

See [setup and usage](README.md) for prerequisites, MCP configuration, example
prompts, and troubleshooting.

Flow: **cycle -> cases -> read steps (ask doubts) -> masked dry run -> explicit approval -> real run -> report to QMetry.**
Run each step's command with the repository's `bundle exec knife`; do not create a
separate runner script.

The real run can create, power on, bootstrap, or delete **real vSphere VMs**. Never
execute a live step without showing the exact commands with secrets masked and
receiving explicit approval for that run. Never write results to QMetry before the
live run finishes.

## Prerequisites

Check all prerequisites before interacting with QMetry or running live commands:

1. `bundle exec knife vsphere vm clone --help` works in the repository.
2. vSphere connection configuration is already set in the active Knife config
   (`~/.chef/knife.rb` or an explicitly selected config path), including
   `vsphere_host`, `vsphere_user`, `vsphere_pass`, and `vsphere_dc`. Never print or
   copy these values into test data or logs. If a custom config is selected,
   include `-c PATH` in every displayed and executed Knife command; do not assume
   an environment variable alone selects Knife's config.
3. Chef license requirements are satisfied. Do not print license values.
4. `test/e2e/config.yml`, if used, is local and git-ignored. Never commit or print
   passwords. `test/e2e/config.template.yml` contains only the VM name, guest
   username, and guest password placeholders; fetch all commands from QMetry.
5. QMetry MCP tools are available. Use only the `qtm4j` tools for QMetry.

If Knife, vCenter access, Chef licensing, or QMetry is unavailable, stop and report
the blocker without changing QMetry.

## Procedure

### 1. Resolve the cycle and linked cases

Require a `CHEF-TR-...` cycle key. A `CHEF-TC-...` key identifies a test case, not a
cycle. Set the project context explicitly, search for the exact cycle key, then list
its linked cases. Stop if the cycle does not exist.

If the user provided a test-case key, verify that it is linked to the requested
cycle. Do not link or unlink cases unless explicitly asked.

### 2. Select cases

Show linked case keys and summaries, then ask which to run (all, selected, or all
except selected) unless the user already specified the selection. Normalize bare
case numbers to the project key format and validate every selection against the
cycle.

### 3. Read steps and resolve doubts

Fetch the latest steps for each selected case. Read every step, its test data, and
expected result. Do not guess or silently repair mismatches. Stop and ask the user
when:

- the test title, command, or expected result describe different operations;
- a step targets a VM different from the one created by the case;
- a placeholder is unknown or required config is absent;
- a command could affect an unrelated VM, cluster, datastore, or Chef node;
- the steps require a Chef version or other behavior not present in the command.

For installation/version tests, check whether the source already contains Chef.
An inherited installation is not evidence that the requested version was installed;
do not uninstall software or change the source VM without separate approval.

Use the current repository CLI syntax; for example, VM cloning uses
`knife vsphere vm clone`, not `knife vsphere server create`. Do not modify QMetry
steps as an implicit fix.

### 4. Resolve placeholders

Commands come from QMetry test data. Resolve only these placeholders from the local
e2e config. Ask the user only for non-secret clarification; missing secrets must be
populated privately in the ignored local configuration, never supplied in chat:

- `{{vm-name-timestamp}}`: replace with one unique VM name per test case.
- `{{connection-username}}`: ask for the SSH/WinRM guest username if it is not
  already available in local, ignored config.
- `{{connection-password}}`: read the guest password from local, ignored config.
  If absent, pause and ask the user to populate `connection-password` privately in
  `test/e2e/config.yml`, then confirm readiness without sharing the value. Never
  request the password in chat, echo it, include it in logs, or save it to a
  tracked file.

vCenter credentials are separate and must come from the active Knife configuration.
Do not invent values for any other placeholders. The case's remaining command
arguments must come from its QMetry test data or be clarified with the user.

### 5. Show a masked dry run

Show each selected case and step, the exact command with passwords masked, the
target VM name, and the intended effect. Execute nothing during this phase. Ask the
user to resolve any remaining uncertainty; then request explicit approval to run
the displayed commands against vSphere.

Include any execution time limit, config-path arguments, and cleanup policy in the
approval. Confirm that each target name is unused before cloning. Retrying a live
case requires a new masked dry run and explicit approval for that attempt.

### 6. Run approved commands

Only after explicit approval, run each command in case and step order. Capture the
exit code and complete stdout and stderr for every executed step, redacting passwords,
tokens, license identifiers (including URL query parameters), and other secrets before
displaying or storing output. Do not truncate or replace the output with a summary.
Redact entire secret values, including echoed license-key arguments and private-key
PEM blocks, not just a recognizable substring.

- Pass: exit code 0, no `ERROR:` line, and the expected result is confirmed by the
  actual output or the case's approved verification steps. An exit code alone is
  not proof that the requested Chef version was used.
- Fail: a command fails or its observed result contradicts the expected result.
  Stop remaining validation steps for that case. An explicit
  teardown step may still run only if it targets the exact VM created by this case,
  the user approved that deletion, and cleanup is safe; mark other remaining steps
  Not Executed. Continue to the next selected case only if it is safe.
- A step without a runnable command is Not Executed; the case cannot Pass.
- Record logs under `test/e2e/results/` only if that path is git-ignored; otherwise
  keep output in the session and do not create tracked result files.

Review actual version banners, such as `Chef Infra Client, version 19.4.46`, before
classifying a version check. If output is inconclusive, report that explicitly;
never invent a version, mark an unverified case Pass, or confuse an observer/parser
error with a product failure. Retain all attempts' logs.

Record the identity of each newly created VM before teardown and verify it still
matches before deletion. A name match alone must not authorize deletion of an
existing or unrelated VM. Verify approved cleanup actually removed the VM.

If interrupted, report which VM or vSphere resource may remain. Do not run a delete
command unless its target exactly matches the VM created by this case and the user
approved that deletion.

### 7. Report results to QMetry

After the live run finishes, start a new execution for each case in the specified
cycle. Require explicit confirmation that creation succeeded for that case before
updating its case result, step results, comments, or actual results.

If creation fails, times out, or has an uncertain outcome, do not perform any
result updates for that case or its steps. The update tools resolve the latest
existing execution by cycle/case keys and could overwrite a previous run. Retain
the case's full redacted logs, report that its results were not synchronized, and
continue only with independent cases. Do not blindly retry an uncertain start.

Only for a confirmed newly created execution, report Pass/Fail/Not Executed and
update every executed test step with its masked command, exit code, and complete
redacted stdout and stderr in the actual result.
Do not submit a summary in place of the complete output. Verify the stored
result is complete; if QMetry cannot store it, retain the full redacted log locally
and report the limitation. If the available tools cannot read back actual results,
say that completeness could not be independently verified; an update acknowledgment
alone is not read-back verification. Comments should explain what was checked and
whether the expected result was met. If a QMetry call errors, report the error and
continue only with updates to confirmed newly created executions.

Explicitly mark skipped steps Not Executed and explain why. Include observer errors,
version mismatches, and any cleanup failures in the relevant execution comments.
Never set the cycle to Done unless the user explicitly asks.

### 8. Final summary

Summarize each case's step counts, VM name, result, and whether QMetry was updated.
Mention any unresolved QMetry updates or VMs that may remain.
