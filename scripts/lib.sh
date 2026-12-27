# shellcheck shell=bash
# Shared by the scripts in the folders next to it. Source it, do not run it.
# shellcheck disable=SC2034  # The scripts that source this file use its variables.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INVENTORY="${REPO_ROOT}/ansible/inventory.ini"

# Print one value from the inventory, or fail.
inventory_value() {
  local value
  value="$(sed -nE "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*([^[:space:]]+).*/\1/p" "${INVENTORY}" | head -n 1)"
  if [[ -z "${value}" || "${value}" == *CHANGEME* ]]; then
    echo "error: set $1 in ansible/inventory.ini" >&2
    return 1
  fi
  printf '%s\n' "${value}"
}

# Set PI_HOST, PI_TARGET and SSH from the inventory.
load_pi() {
  if [[ ! -f "${INVENTORY}" ]]; then
    echo "error: ansible/inventory.ini is missing. Copy ansible/inventory.ini.example and fill it in." >&2
    return 1
  fi
  local user key
  PI_HOST="$(inventory_value pi_host)" || return 1
  user="$(inventory_value pi_user)" || return 1
  key="$(inventory_value pi_ssh_key)" || return 1
  key="${key/#\~/${HOME}}"
  if [[ ! -f "${key}" ]]; then
    echo "error: pi_ssh_key points to a file that does not exist: ${key}" >&2
    return 1
  fi
  PI_TARGET="${user}@${PI_HOST}"
  SSH=(ssh -i "${key}" -o IdentitiesOnly=yes)
}
