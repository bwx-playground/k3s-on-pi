#!/usr/bin/env bash
set -euo pipefail

# Makes a backup, checks that it can be opened, then upgrades k3s to k3s_version in ansible/inventory.ini.
# Containers keep running, but the Kubernetes API is away for about a minute.
#
#   ./scripts/upgrade/upgrade.sh --check              # shows what would happen, and changes nothing
#   ./scripts/upgrade/upgrade.sh <private key file>   # for real. The key opens the backup
#
# See docs/UPGRADE.md.

source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
cd "${REPO_ROOT}"
export ANSIBLE_CONFIG="${PWD}/ansible/ansible.cfg"

if [[ "${1:-}" == --check ]]; then
  exec ansible-playbook "$@" ansible/upgrade.yml
fi
if [[ $# -ne 1 || ! -f "$1" ]]; then
  sed -n 's/^#   //p' "${BASH_SOURCE[0]}" >&2
  exit 2
fi
key="$1"
load_pi

# Stops here if the upgrade is not possible.
ansible-playbook --check ansible/upgrade.yml < /dev/null

folder="${HOME}/k3s-backups/before-upgrade-$(date +%Y%m%d-%H%M%S)"
./scripts/backup/backup.sh "${folder}"
backup="$(echo "${folder}"/*.age)"
./scripts/backup/restore.sh --check "${backup}" "${key}"

echo "This upgrades k3s on ${PI_TARGET}, as shown in the plan above."
read -r -p "Type 'upgrade' to continue: " answer || true
if [[ "${answer}" != upgrade ]]; then
  echo "Nothing was changed."
  exit 1
fi

rollback="To go back: ./scripts/upgrade/rollback.sh ${backup} ${key}"
if ! ansible-playbook ansible/upgrade.yml; then
  echo "error: the upgrade did not finish. ${rollback}" >&2
  exit 1
fi
echo "k3s is upgraded. Check your workloads. ${rollback}"
