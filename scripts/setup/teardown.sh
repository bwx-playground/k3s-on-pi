#!/usr/bin/env bash
set -euo pipefail

# DESTRUCTIVE: uninstalls k3s from the Pi and deletes the whole cluster, including the data in its volumes.
# Never call this from another script.

source "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
load_pi

echo "This uninstalls k3s on ${PI_TARGET}. It deletes every workload and all data stored in the cluster."
echo "It cannot be undone."
read -r -p "Type 'teardown' to continue: " answer
if [[ "${answer}" != "teardown" ]]; then
  echo "Nothing was changed."
  exit 1
fi

"${SSH[@]}" "${PI_TARGET}" 'sudo -n /usr/local/bin/k3s-uninstall.sh'
echo "k3s is gone from ${PI_HOST}. The settings for cgroups, swap and DNS are still there."
