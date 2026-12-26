# Troubleshooting

## The memory cgroup is still off

**You see:** the playbook stops with this message, or `journalctl -u k3s` says `failed to find memory cgroup`.

**Check on the Pi:**

```bash
cat /sys/fs/cgroup/cgroup.controllers   # should include memory
cat /proc/cmdline                       # should include cgroup_enable=memory
cat /boot/firmware/cmdline.txt          # one line, with the same settings
```

**Fix:**

- The setting is in `cmdline.txt` but not in `/proc/cmdline`: the Pi has not rebooted since the change. Reboot it.
- The file does not exist: Raspberry Pi OS 11 and earlier use `/boot/cmdline.txt`. Set `pi_os_cmdline_path` in the
  inventory.
- The setting is on a second line: the firmware reads only the first one. Move it to the end of the first line, then
  reboot.

## Swap is back after a reboot

**Check on the Pi:**

```bash
swapon --show                                   # no output means that swap is off
cat /etc/rpi/swap.conf.d/90-disable-swap.conf   # Raspberry Pi OS 13
```

**Fix:** run the playbook again. If swap still comes back, something other than `rpi-swap`, `dphys-swapfile` or
`/etc/fstab` turns it on. `systemctl list-units --type swap` shows what.

## Services cannot be reached, and the logs mention iptables

**Cause:** the k3s documentation lists [a known problem](https://docs.k3s.io/known-issues) with some versions of
iptables in `nftables` mode.

**Check on the Pi:** `iptables --version`

**Fix:** only change this if the version is on that list. Follow the steps on that page.

## Images cannot be pulled from a private registry

**You see:** `ImagePullBackOff` with `no such host`, while the name works inside the cluster.

**Cause:** the container runtime uses the Pi's own resolver, not the cluster's.

**Fix:** set `pi_os_local_domain` and `pi_os_local_address` in the inventory, and run the playbook again.
