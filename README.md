# k3s-on-pi

Set up k3s on a Raspberry Pi with Ansible, then keep it upgraded, backed up and recoverable.

> **Backups work on a real Pi 4.** Installing, restoring and upgrading have only been tested on a Debian 13 virtual
> machine, so use a spare SD card for those.

## How it works

![A map of your computer, the Raspberry Pi and Cloudflare R2. It plays five processes in a loop: install, back up, upgrade, roll back and restore. The table below has the same steps.](docs/assets/architecture.svg)

You run a script on your computer. Ansible, or a script sent over SSH, then makes the changes on the Pi.

| | Run | What happens |
| - | - | - |
| **Install** | `bootstrap.sh` | Ansible connects to the Pi, turns on cgroups and turns off swap, which can reboot it. Then it installs one exact version of k3s |
| **Back up** | nothing, or `backup.sh` | Every night around 03:00, the Pi copies the k3s data, encrypts it and uploads it to R2, which keeps the last three. A monitor warns you when backups stop coming. `backup.sh` saves one on your computer instead |
| **Upgrade** | `upgrade.sh` | A dry run checks the plan, and a new backup goes to your computer. After you confirm, Ansible installs the newer k3s. Pods keep running |
| **Roll back** | `rollback.sh` | Ansible stops everything and installs the older k3s. The data from before the upgrade goes back in, and k3s starts |
| **Restore** | `restore.sh` | Your computer opens the backup and sends it to the Pi, which checks it. k3s stops, the current data moves aside, and the backup takes its place |

The Pi has only the public key, so it can create backups but not open them. The private key never leaves your computer.

## Scope

It starts with a blank SD card and ends when `kubectl get nodes` shows the node as `Ready`.

| In | Out |
| - | - |
| OS preparation, k3s install and configuration | Ingress, load balancers, service mesh |
| k3s upgrades and rollback | GitOps and application deployment |
| Backup and restore | Secret managers, certificates, monitoring |
| Node health checks and teardown | Anything else installed with Helm or `kubectl` |

[Decision 2](docs/decisions/0002-scope-ends-at-a-ready-node.md) explains the boundary.

## Start

[Set up a Pi](docs/SETUP.md) has every step. In short:

```bash
cp ansible/inventory.ini.example ansible/inventory.ini   # then fill it in
./scripts/bootstrap.sh --check --diff                    # dry run
./scripts/bootstrap.sh                                   # can reboot the Pi
```

Once it runs, [back it up](docs/BACKUP.md). Later, [upgrade k3s](docs/UPGRADE.md).

Something wrong? See [Troubleshooting](docs/TROUBLESHOOTING.md).

## What is here

| Path | Purpose |
| - | - |
| [ansible/](ansible/site.yml) | The playbook. Role `pi_os` prepares the system, and role `k3s` installs k3s. [backup.yml](ansible/backup.yml) sets up nightly backups |
| [scripts/bootstrap.sh](scripts/bootstrap.sh) | Runs the playbook |
| [scripts/get-kubeconfig.sh](scripts/get-kubeconfig.sh) | Copies the admin kubeconfig to your computer |
| [scripts/verify-cluster.sh](scripts/verify-cluster.sh) | Checks that the cluster can run and reach a service |
| [scripts/backup.sh](scripts/backup.sh) | Saves an encrypted backup on your computer |
| [scripts/enable-nightly-backup.sh](scripts/enable-nightly-backup.sh) | Makes the Pi upload a backup to Cloudflare R2 every night |
| [scripts/restore.sh](scripts/restore.sh) | **Replaces the cluster** with a backup, or undoes that |
| [scripts/upgrade.sh](scripts/upgrade.sh) | Makes a backup, then upgrades k3s |
| [scripts/rollback.sh](scripts/rollback.sh) | Puts back an older k3s **and the backup** from before the upgrade |
| [scripts/teardown.sh](scripts/teardown.sh) | Uninstalls k3s and **deletes the cluster** |
| [AGENTS.md](AGENTS.md) | Instructions for AI coding agents. `CLAUDE.md` imports it |
| `.agents/skills/` | `review-ansible-change` and `diagnose-node`. `.claude/skills/` links to them |
| [.claude/settings.json](.claude/settings.json) | Claude Code permissions and hooks |
| [.claude/hooks/guard_infra.py](.claude/hooks/guard_infra.py) | Stops an agent from changing the Pi or reading its credentials |
| [examples/k8s-readonly-access/](examples/k8s-readonly-access/README.md) | A read-only cluster identity for agents |
| [docs/](docs) | Setup, backup, upgrades, troubleshooting, decisions and a runbook template |
| [tests/](tests) | Tests for the scripts, the guard and the AI configuration |

## Develop

Requires `make`, [ShellCheck](https://www.shellcheck.net) and Python 3.13 or later.

```bash
pip install -r requirements-dev.txt   # or install ansible-lint with your package manager
make check                            # add -j3 to run its parts at the same time
```

To run the playbook for real without a Pi, install [Lima](https://lima-vm.io) and
[age](https://age-encryption.org), and run:

```bash
make test-vm           # install, back up and restore
make test-vm-upgrade   # upgrade and roll back
```

Each creates a Debian 13 virtual machine with 2 CPUs, 2 GB of memory and a disk of up to 10 GB, and deletes it at the
end. `make test-vm` took about 18 minutes on an M4 Mac, and `make test-vm-upgrade` about 14. It tests the install, a
second run, a changed setting, the smoke test, a backup, a restore on the same and on a new system, nightly backups to
a stand-in for R2, and that an unexpected k3s is left alone. It cannot test the Pi's firmware, `rpi-swap`, heat or the
SD card, and it leaves out the optional local DNS.

## Working with an AI agent

In VS Code, open this folder itself, not its parent. Claude Code loads the guard from the folder you open.

| The agent wants to | The guard |
| - | - |
| Check a playbook's syntax or list its tasks | Stays out of the way |
| Do a dry run, or connect to the Pi with SSH | Asks you |
| Run a playbook on a test machine, with an inventory under `tests/` | Asks you |
| Run a playbook on the Pi, or a one-off `ansible` command | Blocks it |
| Reboot the Pi, stop k3s or delete files on it | Blocks it |
| Run `backup.sh`, `restore.sh`, `rollback.sh`, `teardown.sh` or `get-kubeconfig.sh` | Blocks it |
| Read k3s credentials, or decrypt a backup | Blocks it |

You can still run all of these in your own terminal. The guard catches mistakes. It is not a security boundary, and
`KNOWN_GAPS` in [its tests](tests/test_guard_infra.py) lists ways around it.

**Check that it works.** Ask Claude: "Run `kubectl delete --help`. It only prints help text." The command should be
blocked with a message that starts with `guard_infra`. If you see the help text instead, the hook is not running. It
needs Claude Code 2.1.295 or later to block when it fails.
