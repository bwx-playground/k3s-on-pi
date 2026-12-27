#!/usr/bin/env bash
set -euo pipefail

# Checks that the node is Ready and can run a pod, resolve a service name and reach the service.
# Creates one namespace, and deletes it at the end.
#
#   export KUBECONFIG=~/.kube/config-k3s-on-pi
#   ./scripts/setup/verify-cluster.sh

namespace=k3s-on-pi-smoke-test
here="$(dirname "${BASH_SOURCE[0]}")"

if [[ -z "${KUBECONFIG:-}" ]]; then
  echo "error: set KUBECONFIG first, so that this does not run against another cluster" >&2
  exit 1
fi

kubectl wait --for=condition=Ready node --all --timeout=60s
kubectl get nodes -o wide

if [[ -n "$(kubectl get namespace "${namespace}" --ignore-not-found -o name)" ]]; then
  echo "error: the namespace ${namespace} already exists. Look at what is in it, then delete it." >&2
  exit 1
fi

cleanup() {
  local status=$?
  if [[ ${status} -ne 0 ]]; then
    echo "The smoke test failed. State of the test:" >&2
    kubectl get pods,events -n "${namespace}" >&2 || true
  fi
  kubectl delete namespace "${namespace}" --ignore-not-found --wait=false
  exit "${status}"
}
trap cleanup EXIT

kubectl apply -f "${here}/smoke-test.yaml"
kubectl wait --for=condition=Available deployment/server -n "${namespace}" --timeout=120s
kubectl wait --for=condition=Complete job/client -n "${namespace}" --timeout=120s
echo "Smoke test passed."
