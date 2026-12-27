# Set up a Pi

From a blank SD card to a node that is `Ready`.

> The installation has only been tested on a Debian 13 virtual machine, not on a real Pi yet. Use a spare SD card.

## What you need

- A Raspberry Pi 4 or 5 with 64-bit Raspberry Pi OS 13 (Debian 13). A fan or a heatsink is a good idea.
- On your computer: `ansible`, `ssh` and `kubectl`.
- An SSH key for the Pi.

## 1. Prepare the SD card

Use Raspberry Pi Imager to write the 64-bit Raspberry Pi OS. In its settings, create a user, turn on SSH, and add your
public key.

Start the Pi and log in once, to accept its host key:

```bash
ssh -i ~/.ssh/<key> <user>@192.0.2.10
sudo -n true && echo "sudo works without a password"
```

The playbook needs `sudo` without a password.

## 2. Fill in the inventory

```bash
cp ansible/inventory.ini.example ansible/inventory.ini
```

Set `pi_host`, `pi_user` and `pi_ssh_key`. Git ignores this file. The optional settings are explained in it.

## 3. Do a dry run

```bash
./scripts/setup/bootstrap.sh --check --diff
```

This changes nothing. It shows what the next step would do, except for the packages it would install.

## 4. Install

```bash
./scripts/setup/bootstrap.sh
```

**This can reboot the Pi.** On a new SD card, expect one reboot. The playbook:

1. turns on the memory cgroup, which k3s needs, and turns off swap
2. sets up local DNS, if you asked for it. This restarts NetworkManager
3. installs `age`, `sqlite3`, `curl` and `openssl`, which [backups](BACKUP.md) need
4. writes `/etc/rancher/k3s/config.yaml` and installs the k3s version in
   [the role's defaults](../ansible/roles/k3s/defaults/main.yml)
5. waits until the node is `Ready`

Run it again to check the result. The second run should report `changed=0`.

## 5. Use the cluster

```bash
./scripts/setup/get-kubeconfig.sh
export KUBECONFIG=~/.kube/config-k3s-on-pi
./scripts/setup/verify-cluster.sh
```

The kubeconfig gives full control of the cluster, so treat it like a password. `verify-cluster.sh` starts a small web
server, fetches a page from it by service name, and deletes both.

## 6. Back up

[Create a key and make the first backup](BACKUP.md).

## Change a setting later

Change it in the inventory and run `./scripts/setup/bootstrap.sh` again. A change to the k3s configuration
**restarts k3s**. Running containers keep running, but the Kubernetes API is away for a moment.

## Existing k3s

The playbook stops before it changes anything if it finds a k3s that:

- **has a different version.** `bootstrap.sh` does not upgrade k3s, because an upgrade needs a backup first.
- **was installed with command-line flags**, such as `--disable traefik`. Flags override the configuration file, so the
  two could disagree without any warning.

`./scripts/upgrade/upgrade.sh` handles both. See [Upgrade k3s](UPGRADE.md).

## Undo

- **The last run:** put the old value back in the inventory and run the playbook again.
- **Boot settings:** the playbook saves the previous `/boot/firmware/cmdline.txt` and `/etc/fstab` next to the original,
  with a date in the name. Swap comes back when you delete `/etc/rpi/swap.conf.d/90-disable-swap.conf` and reboot.
- **Everything:** `./scripts/setup/teardown.sh` uninstalls k3s. **It deletes the cluster and all its data**, and asks
  first. [Back up](BACKUP.md) before you run it.
