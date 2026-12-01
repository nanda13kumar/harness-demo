---
name: k8s-delegate-least-privilege
description: Install, scope, troubleshoot or tighten a Harness delegate on Kubernetes (minikube here) with least privilege - delegate token scope, namespace-only RBAC, impersonation tests with kubectl auth can-i / --as, and delegate crash loops. Use when touching delegate/, scripts/install-delegate.sh, scripts/demo-env.sh, k8s/ manifests, or when a deploy fails with "forbidden".
---

# Kubernetes delegate with least privilege

A delegate has **two independent permission layers**. Least privilege needs both:

| Layer | Decides | Controlled by |
|---|---|---|
| Harness scope (account, org or project) | *Who* can send it work | The token's scope at install time. It can't be changed later; reinstall with a new token. |
| Kubernetes RBAC | *What* it can do in the cluster | Its ServiceAccount's Role, RoleBinding, ClusterRole and ClusterRoleBinding |

Harness's generated manifest binds the delegate to `cluster-admin`. **Never ship that.** If anyone can trigger a deploy, they effectively control the whole cluster.

## Pattern in this repo

- The delegate `demo-dev-delegate` runs in namespace `harness-delegate-dev` as service account `demo-dev-delegate`, with **no ClusterRoleBinding of its own**.
- `scripts/demo-env.sh create` gives it a Role `harness-deployer` in `demo` covering:
  - deployments and their scale: full access
  - replicasets, pods, pod logs and events: read-only
  - services, configmaps and secrets: full access (Harness stores release history in them)
- It also gets a ClusterRole with `get` on **only** the `demo` namespace, using `resourceNames`.
- The namespace and the delegate's permissions are created and deleted together, so `delete` can't leave orphaned permissions behind.
- The token never touches disk. `install-delegate.sh` reads it with hidden input and pipes it into `kubectl create secret ... --dry-run=client -o yaml | kubectl apply -f -`.

## Extending permissions (when a deploy fails with `forbidden`)

1. Read the exact verb, resource and API group from the error.
2. Add **only that** rule to the Role in `scripts/demo-env.sh`, then run `create` again (it's idempotent).
3. Re-run the verification below. Never fall back to `cluster-admin` or wildcard (`*`) rules.

## Verification (do this; don't reason about it)

No token is needed. Create just the service account and impersonate it:

```bash
AS=system:serviceaccount:harness-delegate-dev:demo-dev-delegate
kubectl create ns harness-delegate-dev --dry-run=client -o yaml | kubectl apply -f -
kubectl create sa demo-dev-delegate -n harness-delegate-dev --dry-run=client -o yaml | kubectl apply -f -
scripts/demo-env.sh create && scripts/demo-env.sh status      # prints the yes/no permission check
kubectl apply --as=$AS -f <rendered manifests>                 # must succeed in demo
kubectl rollout status deploy/demo-service -n demo --as=$AS
kubectl rollout undo  deploy/demo-service -n demo --as=$AS     # rollback path
kubectl create ns sneaky --as=$AS                              # must be Forbidden
```

Expected permission check: `create deployments -n demo` yes, `get namespace/demo` yes, everything else no.

Clean up the test service account's namespace afterwards, unless the real delegate is installed there.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| Crash loop, `lookup app.harness.io: i/o timeout` | The delegate started before CoreDNS was ready after a minikube restart. Delete the pod. |
| Delegate missing from the expected Delegates page | The token was created at the wrong scope. Look at the account, org and project pages. |
| Connector test: *no eligible delegate* | The selector doesn't match the delegate's tags (`HARNESS_DELEGATE_TAGS`, `dev` here). |
| Deploy: namespace not found | Run `scripts/demo-env.sh create`. The delegate can't create namespaces by design. |

## Lessons learned

- 2026-11-30: After `minikube start` on a 3-node cluster, CoreDNS restarts last. Pods that resolve DNS at startup, such as the delegate, can crash-loop until it's back. Check from each node with a busybox `nslookup` before blaming the delegate.
- 2026-12-01: `kubectl auth can-i --as` plus a real apply, rollout and undo while impersonating proves the Role before any Harness setup exists. It caught nothing missing for a plain Deployment + Service rolling deploy.
- 2026-12-01: A server-side dry run (`--dry-run=server`) of a manifest whose namespace doesn't exist yet fails with NotFound for the objects inside it. That's expected. Use a client dry run for render checks.
