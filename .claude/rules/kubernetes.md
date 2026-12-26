---
paths:
  - "**/k8s*/**/*.{yaml,yml}"
  - "**/kubernetes/**/*.{yaml,yml}"
---

# Kubernetes manifests

- Set `metadata.namespace` on every namespaced object, so the target never depends on the current context.
- Bind the narrowest role that works. Never bind `cluster-admin`, and avoid wildcard verbs or resources.
- Put a reference to a Secret in the manifest, never the value, even as base64.
