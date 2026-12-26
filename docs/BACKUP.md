# Back up and restore

A backup is one encrypted file on your computer. Making it does not stop k3s. Restoring it stops every workload for a
few minutes.

> Tested on a Debian 13 virtual machine, not on a real Pi yet.

| In the backup | Not in the backup |
| - | - |
| The k3s database: every Kubernetes object, including Secrets | Container images. The Pi downloads them again |
| The files in `local-path` volumes | Volumes of any other type |
| The server token and the node password. A restore needs both | The operating system and its settings. The playbook sets them up |
| `config.yaml`, `registries.yaml` and the service file, for reference only | Files you added to the Pi by hand |

## 1. Create the key, once

Install [age](https://age-encryption.org) on your computer, then:

```bash
mkdir -p -m 700 ~/.config/k3s-on-pi
age-keygen -o ~/.config/k3s-on-pi/backup-key.txt
```

This prints the public key, which starts with `age1`. Put it in `ansible/inventory.ini`:

```ini
backup_public_key=age1...
```

**Copy the private key file to your password manager now.** Without it, nobody can open the backups. It never goes to
the Pi, so somebody who takes the Pi cannot open them either.

The playbook installs `age` and `sqlite3` on the Pi. If it refuses to run there, because k3s was installed in another
way, install them by hand: `sudo apt install age sqlite3`.

## 2. Back up

```bash
./scripts/backup.sh
```

This saves `~/k3s-backups/k3s-<date>-<time>.tar.gz.age`. Then check that you can open it. This does not connect to the
Pi:

```bash
./scripts/restore.sh --check ~/k3s-backups/<file> ~/.config/k3s-on-pi/backup-key.txt
```

Make a backup before you upgrade k3s or change the Pi. Nothing deletes old backups, so do that yourself.

**Volumes are copied while pods write to them.** The k3s database is always consistent, but a database inside a volume
may not be. If a file changes during the copy, the script tries again, and warns you if it still changes the third time.
For an important database, also use its own backup tool.

## 3. Restore

The Pi needs the same hostname and the same k3s version as the backup. `restore.sh` checks both before it changes
anything, and shows them with `--check`.

```bash
./scripts/restore.sh ~/k3s-backups/<file> ~/.config/k3s-on-pi/backup-key.txt
```

It asks you to type `restore`. Then it stops k3s and every container, moves the current data to
`/var/lib/rancher/k3s-before-restore.<date>-<time>` on the Pi, puts the backup in its place, and waits until the node is
`Ready`.

Afterwards:

1. If the cluster runs Vault, unseal it.
2. Check your workloads.
3. Delete the moved data when you no longer need it. It contains secrets and takes up space on the SD card.

If Tailscale runs on the Pi and advertises routes, set them again. The k3s script that stops the containers clears them.

### On a new SD card

1. Follow [Set up a Pi](SETUP.md), with the **same hostname** as before. If the backup is from an older k3s, first set
   `k3s_version` in the inventory to the version that `--check` shows.
2. Restore the backup.
3. Run `./scripts/get-kubeconfig.sh`, because the certificates in the backup replace the new ones.

## Undo a restore

The last lines of `restore.sh` show the exact command:

```bash
./scripts/restore.sh --undo /var/lib/rancher/k3s-before-restore.<date>-<time>
```

This moves the restored data aside in the same way, so nothing is lost.

## If a restore fails

- **It stops before you type `restore`:** nothing was changed. The message says what does not fit.
- **The node is not `Ready` after 5 minutes:** look at `sudo journalctl -u k3s` on the Pi, or undo the restore.
- **The connection drops:** the Pi finishes on its own. Look at `restore.log` in the folder with the moved data.
