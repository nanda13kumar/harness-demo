# One-time Harness setup

How the demo is split across Harness scopes:

| Scope | Holds | Owned by |
|---|---|---|
| **Account** | Identity (users), authentication settings | You (account admin) |
| **Org `demo`** (tag `env:dev`) | Delegate `demo-dev-delegate`, secrets, connectors, step templates, user groups, service account | DevOps (`demo_devops`) |
| **Project `harness-demo`** (identifier `harness_demo`) | Pipeline, service, environment, infrastructure | Developers use it; DevOps maintains it |

In YAML, a project resource refers to an org resource with an `org.` prefix, for example `org.github_connector`.

Do the steps in order. Access control (users, groups, roles) is in [RBAC.md](RBAC.md) and comes after step 7.

## 0. Prerequisites

- minikube is running: `minikube status`
- **Docker Hub access token:** hub.docker.com → Account settings → Personal access tokens, with **Read & Write** scope.
- **GitHub PAT:** a classic token with `repo` scope, or a fine-grained token with Contents read on `harness-demo`.

## 1. Org and project

1. **Account Settings → Organizations → + New Organization**
   - Name: `demo`. Check that the identifier is also `demo`.
   - Tags: `env:dev`
2. Open org **demo → Projects → + New Project**
   - Name: `harness-demo`
   - **Edit the identifier to `harness_demo`.** Identifiers can't contain `-`, and the YAML uses `harness_demo`.
   - Modules: CI and CD

## 2. Org-level delegate (access to the `demo` namespace only)

1. **Org Settings (demo) → Delegates → Tokens → + New Token**
   - Name: `demo-dev-delegate-token`
   - Copy the token value. Creating the token at **org** scope is what makes the delegate an org-level delegate.
2. Install it. Your account ID is in the Harness URL after `/account/`:
   ```bash
   HARNESS_ACCOUNT_ID=<your-account-id> ./scripts/install-delegate.sh install
   # it prompts for the token (input hidden; the token is stored only as a Kubernetes Secret)
   ```
3. Grant it access to the `demo` namespace:
   ```bash
   ./scripts/demo-env.sh create
   ./scripts/demo-env.sh status    # the permission check at the end should show:
   #   create deployments -n demo      yes
   #   get namespace/demo              yes
   #   create deployments -n default   no
   #   get secrets -n kube-system      no
   #   create namespaces               no
   #   list nodes                      no
   ```
4. Check **Org Settings (demo) → Delegates**: `demo-dev-delegate` should show **Connected**, with tag `dev`.

How the delegate is restricted:
- The delegate runs in namespace `harness-delegate-dev` as service account `demo-dev-delegate`.
- That service account has no cluster-wide role. It has a Role in `demo` (deployments, services, config maps and secrets, plus read-only pods and events), and permission to read the `demo` namespace object itself.
- `demo-env.sh delete` removes the namespace and the grant together.

**Retire the old account-level delegate** once the new one is Connected. Its token has `cluster-admin` on the whole cluster:
```bash
kubectl delete -f ../harness-delegate.yaml    # the manifest you originally installed from
```
Then delete `harness-delegate` under **Account Settings → Delegates**.

## 3. Org secrets

**Org Settings (demo) → Secrets → + New Secret → Text**

| Name / Identifier | Value |
|---|---|
| `github_pat` | GitHub PAT |
| `dockerhub_pat` | Docker Hub access token |

## 4. Org connectors

**Org Settings (demo) → Connectors → + New Connector.** Use these exact identifiers. The full YAML is in `.harness/connectors/`.

### `github_connector` (GitHub)

| Field | Value |
|---|---|
| URL type | Account |
| URL | `https://github.com/nanda13kumar` |
| Test repository | `harness-demo` |
| Username | `nanda13kumar` |
| Token | `github_pat` |
| API access | Enabled, token `github_pat` |
| Connectivity mode | **Connect through Harness Platform** (Harness Cloud builds require this) |

### `dockerhub_connector` (Docker Registry)

| Field | Value |
|---|---|
| Provider type | DockerHub |
| URL | `https://index.docker.io/v2/` |
| Username | `nanda13kumar` |
| Password | `dockerhub_pat` |
| Connectivity mode | **Connect through Harness Platform** |

### `minikube_k8s` (Kubernetes cluster)

| Field | Value |
|---|---|
| Details | **Use the credentials of a specific Harness Delegate** |
| Delegate selector | `dev` (the tag on `demo-dev-delegate`) |

Click **Test** on each connector. All three should pass.

## 5. Org templates (bonus exercise)

**Org Settings (demo) → Templates → + New Template → Import From Git.** Import both:

| Template | Git connector | Repo | Branch | YAML path |
|---|---|---|---|---|
| Multi-Arch Docker Build and Push (`v1`) | `github_connector` | `harness-demo` | `main` | `.harness/templates/multiarch_docker_build_push_v1.yaml` |
| HTTP Smoke Test (`v1`) | `github_connector` | `harness-demo` | `main` | `.harness/templates/http_smoke_test_v1.yaml` |

They live at org level, so any project in `demo` can use them. The pipeline refers to them as `org.multiarch_docker_build_push` and `org.http_smoke_test`.

## 6. Project service, environment, infrastructure

All inside **project harness-demo**. Create each entity, switch to the **YAML** view, and paste the file:

1. **Services → + New Service:** paste `.harness/services/demo_service.yaml`.
2. **Environments → + New Environment:** paste `.harness/environments/dev.yaml`. Its type is **PreProduction**; access control depends on this.
3. Open environment **dev → Infrastructure Definitions → + Infrastructure Definition:** paste `.harness/infrastructures/minikube.yaml`.

## 7. Project pipeline

**Project harness-demo → Pipelines → + Create a Pipeline → Import From Git**

| Field | Value |
|---|---|
| Name | `demo-service-ci-cd` |
| Git connector | `org.github_connector` |
| Repository | `harness-demo` |
| Branch | `main` |
| YAML path | `.harness/pipelines/demo-service-ci-cd.yaml` |

**Before the first run, do [RBAC.md](RBAC.md).** The *Approve Deployment* stage waits for a member of `demo_tech_leads`, and the person who started the run can't approve it. You'll need the tech lead user, logged in separately, to approve.

## 8. First run

Run as a developer (or yourself) and set:

| Input | Value |
|---|---|
| Git branch | `main` |
| `os_variant` | `ubuntu` |
| `app_version` | `v1` |

Then approve as the tech lead. The first run takes about 8–10 minutes plus the approval: QEMU builds the arm64 layers and the buildx cache is cold.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| CI stage won't start: *Harness Cloud not available / verify account* | Free accounts must be verified before using Harness Cloud. Follow the prompt in the UI. |
| Delegate not shown under Org Settings → Delegates | The token was created at account or project scope. Create it under **Org Settings (demo)** and run `install-delegate.sh install` again. |
| Delegate crash-loops with `lookup app.harness.io: i/o timeout` | CoreDNS wasn't ready after a minikube restart. Run `kubectl delete pod -n harness-delegate-dev -l harness.io/name=demo-dev-delegate`. |
| Connector test: *no eligible delegate* | The selector doesn't match the delegate's tags (`dev`), or the delegate isn't Connected. |
| Deploy fails with `forbidden: ... cannot <verb> <resource>` | The delegate's Role doesn't cover something the manifests now include, for example an Ingress or HPA. Add that resource to the Role in `scripts/demo-env.sh`, then run `create` again. Never fall back to `cluster-admin`. |
| Deploy fails: namespace `demo` not found | Run `./scripts/demo-env.sh create`. The delegate isn't allowed to create namespaces. |
| `Unit Tests` can't pull the maven image | `dockerhub_connector` isn't set to "Connect through Harness Platform", or `dockerhub_pat` is wrong. |
| Pipeline stuck at *Approve Deployment* | Log in as the tech lead (not the user who ran it) and approve. |
| Rolling Deployment times out with `ImagePullBackOff` | The tag `<build #>-<os_variant>` doesn't exist. Usually only the Deploy stage was run (this is the rollback demo). |
| Smoke Test fails | `kubectl logs -n demo deploy/demo-service`. The step output shows the last response. |
