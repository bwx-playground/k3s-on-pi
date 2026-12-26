# Give an agent read-only cluster access

You run these with your own admin access, from the repository root. The agent never needs it.

```bash
kubectl apply -f examples/k8s-readonly-access/rbac.yaml
examples/k8s-readonly-access/ai-kubeconfig.sh 8h   # writes .kube/ai-reader.yaml, which git ignores
KUBECONFIG=.kube/ai-reader.yaml kubectl auth can-i --list
```

The identity cannot read Secrets or change anything. It can read ConfigMaps and pod logs, and whatever the
agent reads goes to the model provider, so keep credentials out of both.

To remove access: `kubectl delete -f examples/k8s-readonly-access/rbac.yaml`. That also invalidates its tokens.
