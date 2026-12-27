# Back up and restore

A backup is one encrypted file on your computer. Making it does not stop k3s. Restoring it stops every workload for a
few minutes.

> **Backing up** works on a real Pi 4: a 73 MB database and 8 MB of volumes became a file of 19 MB. **Restoring** has only
> been tested on a Debian 13 virtual machine. Try it on a spare SD card before you depend on it.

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

The playbooks install `sqlite3` and a recent `age` on the Pi. If `bootstrap.sh` refuses to run there, because k3s was
installed in another way, [turn on nightly backups](#3-back-up-every-night) first, which installs both.

**Do not use the `age` package of Debian 13.** It is too old for the post-quantum keys that `age-keygen` creates now,
which start with `age1pq1`. The public key is about 2,000 characters long, on one line.

## 2. Back up now

```bash
./scripts/backup/backup.sh
```

This saves `~/k3s-backups/k3s-<date>-<time>.tar.gz.age`. Then check that you can open it. This does not connect to the
Pi:

```bash
./scripts/backup/restore.sh --check ~/k3s-backups/<file> ~/.config/k3s-on-pi/backup-key.txt
```

Make a backup before you upgrade k3s or change the Pi. Nothing deletes old backups, so do that yourself.

**Volumes are copied while pods write to them.** The k3s database is always consistent, but a database inside a volume
may not be. If a file changes during the copy, the script tries again, and warns you if it still changes the third
time. For an important database, also use its own backup tool.

## 3. Back up every night

The Pi can upload a backup to Cloudflare R2 every night, around 03:00. It keeps **three copies** and replaces the
oldest one each time. If the job stops working, the last three copies stay. You can go back three days at most, so
also make a backup on your computer before a risky change.

> The upload to R2 and the call to the monitor work on a real Pi 4, started by hand. The timer and the bucket lock have
> not been confirmed there yet.

**In the Cloudflare dashboard, under R2:**

1. Create a private bucket with the Standard storage class.
2. In the settings of the bucket, add a **bucket lock rule** for all objects, with a retention of **2 days**. It stops
   a stolen token from deleting the two newest copies. Do not use more than 2 days, because each file is replaced
   after 3.
3. Create an API token with **Object Read & Write**, for this bucket only.

**Get a warning when backups stop.** Create a check at a service such as [Healthchecks.io](https://healthchecks.io),
with a period of 1 day and a grace time of 6 hours. The Pi calls its address after every successful backup, and the
service emails you when that stops. It learns the IP address of your home, and nothing about the backup.

**On the Pi**, save the token where only root can read it. Run this, type the line below with your own values, and
press Ctrl+D:

```bash
sudo install -d -m 700 /etc/k3s-backup
sudo install -m 600 /dev/stdin /etc/k3s-backup/credentials
```

```text
user = "<access key ID>:<secret access key>"
```

**On your computer**, add the two addresses to `ansible/inventory.ini`, then turn it on. This does not restart k3s:

```ini
backup_r2_url=https://<account id>.r2.cloudflarestorage.com/<bucket>
backup_ping_url=https://hc-ping.com/<id>
```

```bash
./scripts/backup/enable-nightly-backup.sh --check --diff   # dry run
./scripts/backup/enable-nightly-backup.sh
```

**Test it once** on the Pi:

```bash
sudo systemctl start k3s-backup
sudo journalctl -u k3s-backup -n 20
```

Then download the file from the Cloudflare dashboard, and open it with `restore.sh --check`.

- **Error 403:** the token is wrong, or today's backup is already there and the bucket lock protects it.
- **To turn it off:** `sudo systemctl disable --now k3s-backup.timer` on the Pi, and pause the check.

## 4. Restore

The Pi needs the same hostname and the same k3s version as the backup. `restore.sh` checks both before it changes
anything, and shows them with `--check`.

```bash
./scripts/backup/restore.sh ~/k3s-backups/<file> ~/.config/k3s-on-pi/backup-key.txt
```

For a nightly backup, first download the file from the Cloudflare dashboard. The dashboard shows when each was made.

It asks you to type `restore`. Then it stops k3s and every container, moves the current data to
`/var/lib/rancher/k3s-before-restore.<date>-<time>` on the Pi, puts the backup in its place, and waits until the node
is `Ready`.

Afterwards:

1. If the cluster runs Vault, unseal it.
2. Check your workloads.
3. Delete the moved data when you no longer need it. It contains secrets and takes up space on the SD card.

If Tailscale runs on the Pi and advertises routes, set them again. The k3s script that stops the containers clears
them.

### On a new SD card

1. Follow [Set up a Pi](SETUP.md), with the **same hostname** as before. If the backup is from an older k3s, first set
   `k3s_version` in the inventory to the version that `--check` shows.
2. Restore the backup.
3. Run `./scripts/setup/get-kubeconfig.sh`, because the certificates in the backup replace the new ones.
4. **Only now** turn on nightly backups again. If you do it before the restore, the empty cluster replaces your
   backups.

## Undo a restore

The last lines of `restore.sh` show the exact command:

```bash
./scripts/backup/restore.sh --undo /var/lib/rancher/k3s-before-restore.<date>-<time>
```

This moves the restored data aside in the same way, so nothing is lost.

## If a restore fails

- **It stops before you type `restore`:** nothing was changed. The message says what does not fit.
- **The node is not `Ready` after 5 minutes:** look at `sudo journalctl -u k3s` on the Pi, or undo the restore.
- **The connection drops:** the Pi finishes on its own. Look at `restore.log` in the folder with the moved data.
