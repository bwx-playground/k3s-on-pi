# Upgrade k3s

An upgrade restarts k3s. Containers keep running, but the Kubernetes API is away for about a minute. Going back stops
every workload for a few minutes.

> Tested on a Debian 13 virtual machine, not on a real Pi yet. Going back depends on a restore, so try that on a spare
> SD card first.

## 1. Before you start

- [Set up backups](BACKUP.md). The upgrade makes one, and needs the private key to check it.
- Choose a version from the [k3s releases](https://github.com/k3s-io/k3s/releases) and read its notes. Take the newest
  patch of your minor version first, such as 1.36.2 to 1.36.8. Then go up **one minor version at a time**.
- Check that what runs on the cluster supports the new Kubernetes version.

## 2. Choose the version

Set it in `ansible/inventory.ini`:

```ini
k3s_version=v1.36.8+k3s1
```

Then look at the plan. This changes nothing:

```bash
./scripts/upgrade/upgrade.sh --check
```

## 3. Upgrade

```bash
./scripts/upgrade/upgrade.sh ~/.config/k3s-on-pi/backup-key.txt
```

The script:

1. checks that the upgrade is possible
2. makes a backup in `~/k3s-backups/before-upgrade-<date>-<time>`, and checks that it opens
3. asks you to type `upgrade`
4. upgrades k3s, then waits until the node is `Ready` with the new version

Afterwards, check your workloads. Keep the backup until you are sure.

## If k3s was installed with command-line flags

`upgrade.sh` moves the flags to `/etc/rancher/k3s/config.yaml`, so that `bootstrap.sh` can manage this k3s from then on.
To do only that, set `k3s_version` to the version that is already installed.

It understands `--disable` and `--write-kubeconfig-mode`. With any other flag it stops, because the upgrade would lose
it. First set the same components in the inventory:

```ini
k3s_disable=traefik,servicelb
```

**The kubeconfig on the Pi becomes readable by root only**, whatever `--write-kubeconfig-mode` was. Anything on the Pi
that reads `/etc/rancher/k3s/k3s.yaml` as another user stops working, such as `kubectl` without `sudo`.

## Go back

A newer k3s changes the database, so going back needs the older k3s **and** the backup from before the upgrade. The last
line of `upgrade.sh` shows the exact command:

```bash
./scripts/upgrade/rollback.sh <backup> ~/.config/k3s-on-pi/backup-key.txt
```

Everything that changed after the backup is moved aside on the Pi, not deleted. Only the newer k3s can read it, so
`restore.sh --undo` refuses it. Afterwards:

1. Set `k3s_version` in the inventory to the older version.
2. If the cluster runs Vault, unseal it.

If it stops halfway, k3s stays off. Run the same command again.
