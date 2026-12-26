#!/usr/bin/env bash
# Write .kube/ai-reader.yaml: a short-lived, read-only kubeconfig for AI agents.
# A person runs this with their own admin access, after applying
# rbac.yaml. Usage: examples/k8s-readonly-access/ai-kubeconfig.sh [duration]
set -euo pipefail

duration="${1:-8h}"
root="$(cd "$(dirname "$0")/../.." && pwd)"
out="$root/.kube/ai-reader.yaml"

server="$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')"
ca="$(kubectl config view --minify --raw --flatten \
  -o jsonpath='{.clusters[0].cluster.certificate-authority-data}')"
token="$(kubectl -n ai-access create token ai-reader --duration="$duration")"

umask 077
mkdir -p "$root/.kube"
cat >"$out" <<YAML
apiVersion: v1
kind: Config
current-context: ai-reader
clusters:
  - name: cluster
    cluster:
      server: $server
      certificate-authority-data: $ca
contexts:
  - name: ai-reader
    context:
      cluster: cluster
      user: ai-reader
users:
  - name: ai-reader
    user:
      token: $token
YAML
echo "Wrote $out (requested lifetime: $duration)"
