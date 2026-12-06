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

## Pattern in this repo (two profiles in `scripts/demo-env.sh`)

| Profile | Delegate (Harness scope) | Its service account | App namespace | Cluster-wide rights |
|---|---|---|---|---|
| `account` | `harness-delegate` (account) | `harness:default` | `account-delegate-demo` | **cluster-admin**: Harness-generated manifest, kept for the contrast |
| `project` | `harness-demo-project-delegate` (project `demo_java_build`) | `harness-delegate-project:harness-demo-project-delegate` | `project-delegate-demo` | none |

- `demo-env.sh status <profile>` prints the permission check, and warns when the service account has `cluster-admin`.
- To tighten the account delegate: delete the `harness-cluster-admin` ClusterRoleBinding. Its namespace Role is already in place.
- `scripts/demo-env.sh create <profile>` gives the delegate a Role `harness-deployer` in that profile's namespace, covering:
  - deployments and their scale: full access
  - replicasets, pods, pod logs and events: read-only
  - services, configmaps and secrets: full access (Harness stores release history in them)
- It also gets a ClusterRole with `get` on **only** that namespace, using `resourceNames`.
- The namespace and the delegate's permissions are created and deleted together, so `delete` can't leave orphaned permissions behind.
- The token never touches disk. `install-delegate.sh` reads it with hidden input and pipes it into `kubectl create secret ... --dry-run=client -o yaml | kubectl apply -f -`.

## Extending permissions (when a deploy fails with `forbidden`)

1. Read the exact verb, resource and API group from the error.
2. Add **only that** rule to the Role in `scripts/demo-env.sh`, then run `create <profile>` again (it's idempotent).
3. Re-run the verification below. Never fall back to `cluster-admin` or wildcard (`*`) rules.

## Verification (do this; don't reason about it)

No token is needed. Create just the service account and impersonate it:

```bash
AS=system:serviceaccount:harness-delegate-project:harness-demo-project-delegate
kubectl create ns harness-delegate-project --dry-run=client -o yaml | kubectl apply -f -
kubectl create sa harness-demo-project-delegate -n harness-delegate-project --dry-run=client -o yaml | kubectl apply -f -
scripts/demo-env.sh create project && scripts/demo-env.sh status project   # yes/no permission check
kubectl apply --as=$AS -f <rendered manifests>                              # must succeed in project-delegate-demo
kubectl rollout status deploy/project-delegate-demo -n project-delegate-demo --as=$AS
kubectl rollout undo  deploy/project-delegate-demo -n project-delegate-demo --as=$AS   # rollback path
kubectl scale deploy/account-delegate-demo -n account-delegate-demo --replicas=3 --as=$AS  # must be Forbidden
kubectl create ns sneaky --as=$AS                                           # must be Forbidden
```

Expected permission check for `project`: yes only for its own namespace, everything else no. For `account`: yes everywhere, plus the cluster-admin warning.

Clean up the test service account's namespace afterwards, unless the real delegate is installed there.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| Crash loop, `lookup app.harness.io: i/o timeout` | The delegate started before CoreDNS was ready after a minikube restart. Delete the pod. |
| Delegate missing from the expected Delegates page | The token was created at the wrong scope. Look at the account, org and project pages. |
| Connector test: *no eligible delegate* | The selector doesn't match the delegate's tags (`HARNESS_DELEGATE_TAGS`, `dev` here). |
| Connector test: `exit status 126`, delegate log `Text file busy` | Two tasks downloaded the same plugin (`kubernetes-connector-validator`) at the same time on first use (the create-time validation plus a manual test). Re-test once the download finishes. |
| Deploy: namespace not found | Run `scripts/demo-env.sh create <profile>`. The project delegate can't create namespaces by design. |

## Lessons learned

- 2026-12-06: **A delegate that restarts or looks "non-active" is usually a starved node, not a Harness problem.** Symptoms seen: the account delegate had 78 restarts in 4 days; a project deploy failed with `Fetch Files … No such file or directory` (a JGit clone dying mid-download) followed by `no eligible delegates … Non active delegates`. Root causes, both fixed:
  - **minikube nodes are Docker containers capped at 2 GiB** (`minikube-cluster.sh` default `MEMORY=2048`) while Kubernetes reports the host's 8 GiB, so two 2 GiB Java delegates were scheduled onto an overcommitted control-plane node (1.94/2 GiB, 88% CPU). Check with `docker stats --no-stream` and `docker inspect <node> --format '{{.HostConfig.Memory}}'`. Raise live with `docker update --memory 3g --memory-swap 3g minikube minikube-m02 minikube-m03`, or start with `--memory 4096`.
  - **The liveness probe had no `timeoutSeconds`** (default 1 s, 3 misses): any 30 s hiccup killed the pod. Manifests now use `timeoutSeconds: 10`, `failureThreshold: 8`, and a preferred nodeAffinity for `node-role.kubernetes.io/worker`.
  - Mac sleep/wake also trips probes; use `caffeinate -d` during demos.
- 2026-12-06: **Scope check that proves a project-level delegate**: create a project-scoped token (`POST /ng/api/delegate-token-ng?…&orgIdentifier=<org>&projectIdentifier=<proj>&tokenName=<n>` returns `resource.value`; pipe it straight into `HARNESS_DELEGATE_TOKEN=… scripts/install-delegate.sh install`, never print it), then `POST /ng/api/delegate-setup/listDelegates` with the project scope lists it, and with `default_project` scope lists nothing. This confirmed that a project-scoped token yields a project-level delegate.
- 2026-12-02: Adding a manifest kind means adding it to the project delegate's Role. `k8s/ingress.yaml` needed `networking.k8s.io/ingresses` in `demo-env.sh`. Check with `kubectl auth can-i create ingresses -n <ns> --as=<delegate SA>`: yes in its own namespace, no in `default`.
- 2026-12-02: minikube with the **Docker driver on macOS**: the node IP isn't reachable from the Mac. Browser access needs `minikube addons enable ingress`, plus `minikube tunnel` (ingress on 127.0.0.1:80/443, needs sudo), plus `/etc/hosts` names → 127.0.0.1 (`scripts/local-dns.sh`). In-cluster checks (on the delegate) use the ingress controller Service with a `Host:` header.
- 2026-12-02: **Use the full-featured delegate image for CD** (`harness/delegate:<version shown as "Latest Delegate" in the UI>`, 26.11.90503 here; it has an arm64 build).
  - The lightweight `harness/delegate:3.x` image registered, passed Kubernetes connector tests and showed Connected. But the CD stage failed with `DOCKER_ARTIFACT_TASK_NG Task type not supported by delegate(s)` / "no eligible delegates".
  - The two images use different settings: 3.x uses `HARNESS_ACCOUNT_ID`, `HARNESS_DELEGATE_TOKEN` and health port 3000; the full image uses `ACCOUNT_ID`, `DELEGATE_TOKEN`, `DELEGATE_NAME` and health `/api/health` on port 3460.
  - To swap in place: back up the deployment, keep the token Secret (map its key with `secretKeyRef`), keep the name so connector selectors still match, and `kubectl apply`. That removes the old settings, because the original was created with `kubectl apply`.
  - Check in Harness: `POST /ng/api/delegate-setup/listDelegates` shows the replica `version` and `connected` status.
- 2026-12-01 (3.x image, since replaced): This delegate binary (3.9.0) has no scope setting of its own; scope comes from the token. It does recognise `HARNESS_ORG_ID` and `HARNESS_PROJECT_ID` (found by searching the binary for strings), so the project manifest sets both. Unconfirmed whether they're required.
- 2026-11-30: After `minikube start` on a 3-node cluster, CoreDNS restarts last. Pods that resolve DNS at startup, such as the delegate, can crash-loop until it's back. Check from each node with a busybox `nslookup` before blaming the delegate.
- 2026-12-01: `kubectl auth can-i --as` plus a real apply, rollout and undo while impersonating proves the Role before any Harness setup exists. It caught nothing missing for a plain Deployment + Service rolling deploy.
- 2026-12-01: A server-side dry run (`--dry-run=server`) of a manifest whose namespace doesn't exist yet fails with NotFound for the objects inside it. That's expected. Use a client dry run for render checks.
