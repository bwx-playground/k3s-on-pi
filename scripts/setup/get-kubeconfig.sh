#!/usr/bin/env bash
set -euo pipefail

# Copies the admin kubeconfig from the Pi to this computer. It gives full control of the cluster.
#
#   ./scripts/setup/get-kubeconfig.sh [file]      # default: ~/.kube/config-k3s-on-pi

source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
load_pi

dest="${1:-${HOME}/.kube/config-k3s-on-pi}"
if [[ "${dest}" == "${HOME}/.kube/config" ]]; then
  echo "error: this would replace your default kubeconfig. Choose another file." >&2
  exit 1
fi

umask 077
mkdir -p "$(dirname "${dest}")"
temp="$(mktemp "${dest}.XXXXXX")"
trap 'rm -f "${temp}"' EXIT

# The file on the Pi is readable by root only, and points to the Pi itself.
"${SSH[@]}" "${PI_TARGET}" 'sudo -n cat /etc/rancher/k3s/k3s.yaml' \
  | sed "s/127\.0\.0\.1/${PI_HOST}/" > "${temp}"
mv "${temp}" "${dest}"

echo "Saved ${dest}. Use it with:"
echo "  export KUBECONFIG=${dest}"
