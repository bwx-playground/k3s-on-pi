#!/usr/bin/env bash
set -euo pipefail

# Makes the Pi upload an encrypted backup every night. See docs/BACKUP.md for what to prepare.
#
#   ./scripts/backup/enable-nightly-backup.sh --check --diff   # dry run
#   ./scripts/backup/enable-nightly-backup.sh                  # for real. Does not restart k3s
#
# After a new install, restore the old backup BEFORE you run this. Otherwise an empty cluster replaces it.

cd "$(dirname "${BASH_SOURCE[0]}")/../.."

export ANSIBLE_CONFIG="${PWD}/ansible/ansible.cfg"
exec ansible-playbook "$@" ansible/backup.yml
