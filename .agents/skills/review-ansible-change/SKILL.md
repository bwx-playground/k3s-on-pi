---
name: review-ansible-change
description: Review a change to the Ansible playbooks, roles, variables or shell scripts that manage the Raspberry Pi and k3s, for safety, repeatability and rollback. Use when one of these files is added or changed, before a playbook is run on the Pi, or when asked whether a playbook is safe to run.
---

# Review an Ansible change

1. Find what changed with `git diff`. Read the whole role, not only the changed lines, because handlers and defaults
   change what a task does.
2. Run `make check` and `ansible-playbook --syntax-check <playbook>`.
3. Work through the checks below. Report only real problems in this change, not the whole list.
4. Do not run the playbook on the Pi. If a dry run would settle a question, ask for one.

## Checks

- **Blast radius:** can it reboot the Pi, restart k3s, or change the network or SSH? There is one node, so each of
  these stops everything, and a network mistake can lock you out.
- **Repeatability:** a second run changes nothing. `command` and `shell` tasks need `creates`, `when` or an honest
  `changed_when`. A `replace` or `lineinfile` must not add the same text twice.
- **Order:** a handler runs at the end of the play unless it is flushed. A reboot that k3s depends on must happen
  before k3s is installed.
- **Dry run:** `--check` skips `command` and `shell`. Find later tasks that use their registered result, because those
  can fail or report a false change.
- **Upgrades:** a task that is skipped when k3s is already installed also ignores a new version or new flags.
- **Versions:** k3s, images and collections are pinned. A k3s upgrade does not skip a minor version.
- **Secrets and private values:** no token, kubeconfig, real address or user name in a file. Tasks that handle a secret
  set `no_log: true`.
- **Scope:** nothing here installs something on the cluster with Helm or `kubectl`.

## Output

One line first: safe to run, safe after fixes, or not safe. Then:

- A table with severity, `file:line`, what would go wrong, and the fix
- **Interruption:** none, k3s restart, or reboot
- **Rollback:** the exact steps, and whether they need a backup taken first
- **Not verified**
