---
name: review-k8s-manifest
description: Review Kubernetes manifests or Helm output for reliability and security problems. Use when a Deployment, StatefulSet, Service, RBAC or other Kubernetes YAML file is added or changed, or before it is applied.
---

# Review a Kubernetes manifest

1. Find what changed: `git diff` for files, or `helm template <chart>` for a chart.
2. Compare with the live object if a cluster is reachable: `kubectl get <kind> <name> -o yaml`. For an exact
   diff, ask a person to run `kubectl diff -f <file>`, because the read-only identity is not allowed to.
3. Work through the checks below. Report only real problems in this manifest, not the whole list.
4. Do not apply anything.

## Checks

- **Scheduling:** requests are set, there is a memory limit, and the image supports the node's CPU
  architecture. A Raspberry Pi needs `arm64`.
- **Health:** readiness matches when the app can serve. Liveness does not depend on another service,
  because that turns one outage into a restart loop.
- **Rollout:** replicas, strategy and any disruption budget allow an update without downtime. A
  `ReadWriteOnce` volume with a rolling update can deadlock.
- **Security:** runs as non-root, no privilege escalation, no host paths or host network without a reason,
  no secret values in the file, narrow RBAC.
- **Change safety:** immutable fields such as a Deployment's selector are unchanged, and the image is pinned.

## Output

One line first: safe to apply, safe after fixes, or not safe. Then a table with severity, `file:line`,
the failure it would cause, and the fix. End with how to roll back and what you could not verify.
