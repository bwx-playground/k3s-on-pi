#!/usr/bin/env bash
# Commands in single quotes run inside the virtual machine.
# shellcheck disable=SC2016

set -euo pipefail

# Upgrades a k3s that was installed with command-line flags, then rolls it back, on a temporary Debian 13 virtual
# machine. Needs Lima, and age 1.4 or later.
#
#   make test-vm-upgrade
#   KEEP_VM=1 make test-vm-upgrade   # keep the machine afterwards, to look around in it

cd "$(dirname "${BASH_SOURCE[0]}")/../.."

# shellcheck source=tests/vm/lib.sh
source tests/vm/lib.sh

old=v1.36.2+k3s1
patch=v1.36.8+k3s1
minor=v1.37.4+k3s1

# The checks before an upgrade. Used by expect_refusal.
playbook() { script upgrade/upgrade.sh --check "$@" 2>&1 | tee "${log}"; }
# Backups go to the home folder, so use another one.
upgrade() { HOME="${work}/home" script upgrade/upgrade.sh "${work}/key" <<< "$1"; }
set_version() {
  sed -i.bak '/^k3s_version=/d' "${work}/ansible/inventory.ini"
  echo "k3s_version=$1" >> "${work}/ansible/inventory.ini"
}
expect_version() {
  local found
  found="$(in_vm 'sudo k3s kubectl get nodes -o jsonpath={.items[0].status.nodeInfo.kubeletVersion}')"
  [[ "${found}" == "$1" ]] || fail "expected k3s $1, but found ${found}"
}
container() { kube get pod -l app=app -o 'jsonpath={.items[0].status.containerStatuses[0].containerID}'; }

create_vm
mkdir "${work}/home"

step "Install an older k3s with command-line flags"
in_vm "curl -sfL https://raw.githubusercontent.com/k3s-io/k3s/${old/+/%2B}/install.sh | sudo INSTALL_K3S_VERSION=${old} \
  sh -s - --disable traefik --disable servicelb --write-kubeconfig-mode 644 2>&1 | tail -n 3"
create_project
in_vm "sudo install -d -m 700 /etc/k3s-backup
  echo 'user = \"test-id:test-secret\"' | sudo install -m 600 /dev/stdin /etc/k3s-backup/credentials"
script backup/enable-nightly-backup.sh -e backup_r2_url=http://127.0.0.1:9000/bucket -e backup_ping_url=http://127.0.0.1:9001/ok
create_workload

step "An upgrade that would lose something is refused"
expect_refusal "The inventory says: none" -e "k3s_version=${patch}"
sed -i.bak 's/^#k3s_disable=.*/k3s_disable=servicelb,traefik/' "${work}/ansible/inventory.ini"
expect_refusal "skips a minor version" -e k3s_version=v1.38.0+k3s1
expect_refusal "is the older v1.35.12+k3s1" -e k3s_version=v1.35.12+k3s1
in_vm "sudo cp /etc/systemd/system/k3s.service /root/
  printf \"\\t'--node-label' \\\\\\\\\\n\\t'a=b'\\n\" | sudo tee -a /etc/systemd/system/k3s.service"
expect_refusal "lose them: --node-label a b" -e "k3s_version=${patch}"
in_vm 'sudo cp /root/k3s.service /etc/systemd/system/; echo "node-name: other" | sudo tee /etc/rancher/k3s/config.yaml'
expect_refusal "was not written by this playbook" -e "k3s_version=${patch}"
in_vm 'sudo rm /etc/rancher/k3s/config.yaml; echo K3S_X=1 | sudo tee /etc/systemd/system/k3s.service.env'
expect_refusal "k3s.service.env is not empty" -e "k3s_version=${patch}"
in_vm 'sudo truncate -s 0 /etc/systemd/system/k3s.service.env'

step "Without the exact word, nothing is upgraded"
set_version "${patch}"
if upgrade yes; then fail "upgraded without the exact word"; fi
expect_version "${old}"

step "Upgrade to a newer patch version, and move the flags to the configuration file"
before="$(container)"
upgrade upgrade
expect_version "${patch}"
[[ "$(container)" == "${before}" ]] || fail "the upgrade restarted a container"
expect_state before secret/test-before
in_vm 'set -ex
  if grep -e "--disable" /etc/systemd/system/k3s.service; then exit 1; fi
  test "$(sudo stat -c "%a %U" /etc/rancher/k3s/k3s.yaml)" = "600 root"
  test -z "$(sudo k3s kubectl get pods -A -o name | grep -E "traefik|svclb")"'

step "Upgrade to the next minor version"
set_version "${minor}"
upgrade upgrade
expect_version "${minor}"
playbook
expect_changed 0
change_workload

step "Roll back to the version and the data from before"
backups=("${work}"/home/k3s-backups/before-upgrade-*/*.age)
backup="${backups[${#backups[@]} - 1]}"
script upgrade/rollback.sh "${backup}" "${work}/key" <<< rollback
expect_version "${patch}"
expect_state before secret/test-before
in_vm 'systemctl is-enabled k3s'
aside="$(in_vm 'sudo ls /var/lib/rancher | grep before-restore | tail -n 1')"
if script backup/restore.sh --undo "/var/lib/rancher/${aside}" <<< restore 2> "${log}"; then
  fail "put a newer database under an older k3s"
fi
grep -q "is from k3s ${minor}" "${log}" || fail "expected a message about the version"
expect_version "${patch}"
tar -c -C scripts/setup verify-cluster.sh smoke-test.yaml | in_vm 'mkdir -p /tmp/scripts && tar -x -C /tmp/scripts'
in_vm 'sudo KUBECONFIG=/etc/rancher/k3s/k3s.yaml /tmp/scripts/verify-cluster.sh'

step "The main playbook accepts this k3s now"
set_version "${patch}"
script setup/bootstrap.sh --check -e pi_os_cmdline_path=/proc/cmdline

step "All tests passed"
