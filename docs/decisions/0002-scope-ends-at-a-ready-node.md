# 2. The scope ends at a ready node

**Date:** 2026-12-26
**Status:** proposed

## Context

The Ansible playbooks that prepare the Pi and install k3s used to live in `k3s-raspi`, next to everything that runs on
the cluster. They were a small part of it: about 8% of the lines outside the documentation. The two parts also change
for different reasons. The platform changes often, through Argo CD. The node changes rarely, and a mistake can take
down everything on it.

Mixing them hid gaps in the node part: no pinned k3s version, no upgrade path, and no backup of the k3s datastore.

## Decisions

1. **This repository ends when the node is `Ready`.** Anything installed with Helm or `kubectl` stays out.
2. **`k3s-raspi` stays where it is and keeps the platform.** Its Argo CD applications read from that repository, so
   moving them would be risky. Nothing in Argo CD reads the Ansible files, so moving those is not.
3. **Nothing here depends on the platform.** Where the node needs to know about it, such as the DNS name of a private
   registry, that is an optional variable, off by default.
4. **The original files stay in `k3s-raspi`** until the ones here have been tested on real hardware.

## Consequences

- Rebuilding the whole cluster takes two repositories, in order: this one, then the platform.
- k3s runs with its built-in ingress and load balancer turned off for that platform. The setting has to be a variable,
  because other users of this repository may want them.

## Revisit when

- A second node joins the cluster.
- The platform needs a change on the node that an optional variable cannot express.
