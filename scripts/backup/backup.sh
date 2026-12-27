#!/usr/bin/env bash
set -euo pipefail

# Saves an encrypted backup of the cluster on this computer. k3s keeps running.
#
#   ./scripts/backup/backup.sh            # to ~/k3s-backups
#   ./scripts/backup/backup.sh <folder>
#
# See docs/BACKUP.md for what it contains, and how to create the key.

source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
load_pi

public_key="$(inventory_value backup_public_key)"
if [[ ! "${public_key}" =~ ^age1[0-9a-z]+$ ]]; then
  echo "error: backup_public_key must be the public key, which starts with age1" >&2
  exit 1
fi

umask 077
folder="${1:-${HOME}/k3s-backups}"
mkdir -p "${folder}"
file="${folder}/k3s-$(date +%Y%m%d-%H%M%S).tar.gz.age"
trap 'rm -f "${file}.partial"' EXIT

echo "Backing up ${PI_HOST}..."
"${SSH[@]}" "${PI_TARGET}" "sudo -n bash -s -- ${public_key}" \
  < "${REPO_ROOT}/scripts/backup/on-pi/backup.sh" > "${file}.partial"

header=age-encryption.org/v1
if [[ "$(head -c "${#header}" "${file}.partial" | tr -d '\0')" != "${header}" ]]; then
  echo "error: the Pi did not send an encrypted backup" >&2
  exit 1
fi
mv "${file}.partial" "${file}"

echo "Saved $(du -h "${file}" | cut -f 1) to ${file}"
echo "Check that you can open it: ./scripts/backup/restore.sh --check ${file} <private key file>"
