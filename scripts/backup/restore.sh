#!/usr/bin/env bash
set -euo pipefail

# Replaces the cluster on the Pi with a backup. Every workload stops for a few minutes.
#
#   ./scripts/backup/restore.sh --check <backup> <private key file>   # opens the backup, does not connect to the Pi
#   ./scripts/backup/restore.sh <backup> <private key file>           # for real
#   ./scripts/backup/restore.sh --undo <folder on the Pi>             # goes back to the data from before a restore
#
# The private key stays on this computer. See docs/BACKUP.md.

source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

usage() { sed -n 's/^#   //p' "${BASH_SOURCE[0]}" >&2; exit 2; }

decrypt() { age --decrypt -i "${key}" "${backup}"; }

on_pi() {
  "${SSH[@]}" "${PI_TARGET}" "sudo -n bash -s -- $*" < "${REPO_ROOT}/scripts/backup/on-pi/restore.sh"
}

check_backup() {
  local names name
  command -v age > /dev/null || { echo "error: install age first: https://age-encryption.org" >&2; exit 1; }
  names="$(decrypt | tar -tzf -)"
  for name in info node-password server/token server/db/state.db; do
    if ! grep -qxF "${name}" <<< "${names}"; then
      echo "error: the backup is incomplete: ${name} is missing" >&2
      exit 1
    fi
  done
  echo "The backup is complete:"
  decrypt | tar -xzOf - info | sed 's/^/  /'
}

confirm() {
  local answer
  read -r -p "Type 'restore' to continue: " answer || true
  if [[ "${answer}" != restore ]]; then
    echo "Nothing was changed."
    exit 1
  fi
}

case "${1:-}" in
  --check)
    [[ $# -eq 3 ]] || usage
    backup="$2" key="$3"
    check_backup
    exit
    ;;
  --undo)
    [[ $# -eq 2 ]] || usage
    if [[ ! "$2" =~ ^/var/lib/rancher/k3s-before-restore\.[0-9]{8}-[0-9]{6}$ ]]; then
      echo "error: expected a folder such as /var/lib/rancher/k3s-before-restore.20270131-120000" >&2
      exit 1
    fi
    load_pi
    on_pi check "$2"
    echo "This replaces the cluster on ${PI_TARGET} with the data in $2."
    confirm
    on_pi apply "$2"
    exit
    ;;
  -*) usage ;;
esac

[[ $# -eq 2 ]] || usage
backup="$1" key="$2"
check_backup
load_pi

echo "Copying it to ${PI_HOST}..."
staging="$("${SSH[@]}" -n "${PI_TARGET}" 'sudo -n mktemp -d /var/lib/rancher/k3s-restore.XXXXXX')"
if [[ ! "${staging}" =~ ^/var/lib/rancher/k3s-restore\.[A-Za-z0-9]{6}$ ]]; then
  echo "error: could not create a folder on the Pi" >&2
  exit 1
fi
remove_staging() { "${SSH[@]}" -n "${PI_TARGET}" "sudo -n rm -rf ${staging}"; }
trap remove_staging EXIT
decrypt | "${SSH[@]}" "${PI_TARGET}" "sudo -n tar -xzpf - --numeric-owner -C ${staging}"
on_pi check "${staging}"

echo "This replaces the cluster on ${PI_TARGET} with this backup. Every workload stops for a few minutes."
echo "The current data is moved aside on the Pi, not deleted."
confirm

# From here the Pi finishes on its own, even if this computer disconnects.
trap - EXIT
on_pi apply "${staging}"
echo "If the cluster runs Vault, unseal it now. Check your workloads before you delete the previous data."
