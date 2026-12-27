#!/usr/bin/env bash
set -euo pipefail

# Prepares the Pi and installs k3s, using ansible/inventory.ini.
#
#   ./scripts/setup/bootstrap.sh --check --diff   # dry run
#   ./scripts/setup/bootstrap.sh                  # for real. Can reboot the Pi
#
# Other options go to ansible-playbook, such as -i for a different inventory.

cd "$(dirname "${BASH_SOURCE[0]}")/../.."

# Ansible looks for its configuration only in the current folder, so name it.
export ANSIBLE_CONFIG="${PWD}/ansible/ansible.cfg"
exec ansible-playbook "$@" ansible/site.yml
