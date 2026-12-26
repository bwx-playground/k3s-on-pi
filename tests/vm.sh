#!/usr/bin/env bash
# Commands in single quotes run inside the virtual machine.
# shellcheck disable=SC2016

set -euo pipefail

# Runs the playbook on a temporary Debian 13 virtual machine, then deletes the machine. Needs Lima.
#
#   make test-vm
#   KEEP_VM=1 make test-vm   # keep the machine afterwards, to look around in it
#
# It cannot test what only a Pi has: the firmware reading cmdline.txt, rpi-swap, heat and the SD card.
# It does not test the optional local DNS either, because the image has no NetworkManager.

cd "$(dirname "${BASH_SOURCE[0]}")/.."

vm=k3s-test
config="${HOME}/.lima/${vm}/ssh.config"
log="$(mktemp)"
created=

step() { printf '\n=== %s\n' "$*"; }
fail() { echo "FAILED: $*" >&2; exit 1; }
# The machine reboots during the test, so do not reuse Lima's own connection to it.
in_vm() { ssh -F "${config}" -o ControlPath=none "lima-${vm}" "$@"; }
playbook() { ./scripts/bootstrap.sh -i tests/vm.ini "$@" 2>&1 | tee "${log}"; }

expect_changed() {
  grep -qE "changed=$1 " "${log}" || fail "expected changed=$1"
}

expect_refusal() {
  local message="$1"
  shift
  if playbook "$@"; then
    fail "the playbook ran, but should have stopped"
  fi
  # Ansible may wrap the message over several lines.
  grep -qF "${message}" <<< "$(tr -s '[:space:]' ' ' < "${log}")" || fail "expected the message: ${message}"
  expect_changed 0
}

cleanup() {
  local status=$?
  trap - EXIT
  rm -f "${log}"
  if [[ -n "${created}" ]]; then
    if [[ ${status} -ne 0 ]]; then
      step "The last k3s log lines"
      in_vm 'systemctl is-active k3s; sudo journalctl -u k3s -n 30 --no-pager' || true
    fi
    if [[ -n "${KEEP_VM:-}" ]]; then
      echo "Kept the virtual machine. Delete it with: limactl delete --force ${vm}"
    else
      limactl delete --force "${vm}"
    fi
  fi
  exit "${status}"
}
trap cleanup EXIT

command -v limactl > /dev/null || fail "install Lima first: https://lima-vm.io"
if grep -qx "${vm}" <<< "$(limactl list --quiet 2> /dev/null)"; then
  fail "a virtual machine named ${vm} already exists. Delete it with: limactl delete --force ${vm}"
fi

step "Create the virtual machine"
created=1
# --plain leaves out the folders shared from this computer.
limactl start --tty=false --name="${vm}" --cpus=2 --memory=2 --disk=10 --plain template:debian-13
in_vm 'set -e
  echo "console=tty1 rootwait" | sudo tee /root/cmdline.txt > /dev/null
  sudo dd if=/dev/zero of=/swapfile bs=1M count=64 status=none
  sudo chmod 600 /swapfile
  sudo mkswap -q /swapfile
  echo "/swapfile none swap sw 0 0" | sudo tee -a /etc/fstab > /dev/null
  sudo swapon /swapfile'

step "A dry run works on a new system, and changes nothing"
playbook --check
in_vm 'test ! -e /etc/rancher && test "$(sudo cat /root/cmdline.txt)" = "console=tty1 rootwait"' \
  || fail "the dry run changed something"

step "Install"
before="$(in_vm cat /proc/sys/kernel/random/boot_id)"
playbook
[[ "$(in_vm cat /proc/sys/kernel/random/boot_id)" != "${before}" ]] || fail "expected a reboot"

step "A second run changes nothing"
playbook
expect_changed 0

step "The system is set up as intended"
in_vm 'set -ex
  test "$(sudo cat /root/cmdline.txt)" = "console=tty1 rootwait cgroup_memory=1 cgroup_enable=memory cgroup_enable=cpuset"
  test -z "$(sudo swapon --show)"
  test "$(sudo stat -c "%a %U" /etc/rancher/k3s/k3s.yaml)" = "600 root"
  if kubectl get nodes 2> /dev/null; then exit 1; fi
  test -z "$(sudo k3s kubectl get pods -A -o name | grep -E "traefik|svclb")"'

step "The cluster runs a workload"
tar -c -C scripts verify-cluster.sh smoke-test.yaml | in_vm 'mkdir -p /tmp/scripts && tar -x -C /tmp/scripts'
in_vm 'sudo KUBECONFIG=/etc/rancher/k3s/k3s.yaml /tmp/scripts/verify-cluster.sh'

step "A changed setting restarts k3s, and the node comes back"
before="$(in_vm systemctl show k3s -p MainPID)"
playbook -e k3s_disable=traefik,servicelb,metrics-server
[[ "$(in_vm systemctl show k3s -p MainPID)" != "${before}" ]] || fail "expected k3s to restart"
playbook > /dev/null

step "Another version is refused"
expect_refusal "does not upgrade k3s" -e k3s_version=v1.36.1+k3s1

step "Command-line flags are refused"
in_vm "sudo sed -i \"s/^    server .*/    server '--disable' 'traefik' \\\\\\\\/\" /etc/systemd/system/k3s.service
  grep -A2 ^ExecStart= /etc/systemd/system/k3s.service"
expect_refusal "installed with command-line flags"

step "All tests passed"
