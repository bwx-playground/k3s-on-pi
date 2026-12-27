#!/usr/bin/env bash
set -euo pipefail

# Puts back an older k3s together with a backup from that version. Every workload stops for a few minutes, and
# everything that changed after the backup is moved aside on the Pi.
#
#   ./scripts/upgrade/rollback.sh <backup> <private key file>
#
# See docs/UPGRADE.md.

source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
if [[ $# -ne 2 ]]; then
  sed -n 's/^#   //p' "${BASH_SOURCE[0]}" >&2
  exit 2
fi
backup="$1" key="$2"

"${REPO_ROOT}/scripts/backup/restore.sh" --check "${backup}" "${key}"
info="$(age --decrypt -i "${key}" "${backup}" | tar -xzOf - info)"
version="$(sed -n 's/^version=//p' <<< "${info}")"
host="$(sed -n 's/^host=//p' <<< "${info}")"
if [[ ! "${version}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+\+k3s[0-9]+$ || ! "${host}" =~ ^[A-Za-z0-9-]+$ ]]; then
  echo "error: the backup does not say which version or host it is from" >&2
  exit 1
fi
load_pi

echo "This puts k3s ${version} and the data from this backup back on ${PI_TARGET}."
echo "Every workload stops for a few minutes. The current data is moved aside on the Pi, not deleted."
read -r -p "Type 'rollback' to continue: " answer || true
if [[ "${answer}" != rollback ]]; then
  echo "Nothing was changed."
  exit 1
fi

(
  cd "${REPO_ROOT}"
  ANSIBLE_CONFIG="${PWD}/ansible/ansible.cfg" ansible-playbook ansible/rollback.yml \
    -e "k3s_version=${version}" -e "k3s_backup_host=${host}"
)
if ! "${REPO_ROOT}/scripts/backup/restore.sh" "${backup}" "${key}" <<< restore; then
  echo "error: k3s ${version} is installed, but the backup was not restored. Run this again to retry." >&2
  exit 1
fi
echo "Now set k3s_version=${version} in ansible/inventory.ini, so that the playbooks expect this version."
