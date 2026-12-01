# One-time Harness setup

The YAML in `.harness/` uses **org `default`** and **project `default_project`** (shown as "Default Project" in the UI). All of the steps below are done inside that project.

To use a different project, update every file with:

```bash
grep -rl 'projectIdentifier: default_project' .harness | xargs sed -i '' 's/projectIdentifier: default_project/projectIdentifier: <your_project_id>/'
```

## 0. Prerequisites

- **Delegate:** `kubectl get pods -n harness` shows `harness-delegate-…` as `Running`.
  - It was installed with an **account-level** token, so it appears under **Account Settings → Delegates**, not Project Settings → Delegates. An empty project Delegates page is expected.
  - Project-level connectors can still use it through the delegate selector `harness-delegate`.
- **Demo namespace:** `./scripts/demo-env.sh create` (`status` to inspect, `delete` to tear down gracefully).
  - After a minikube restart the delegate can crash-loop on `lookup app.harness.io: i/o timeout`. CoreDNS wasn't ready yet when it started. Fix it with `kubectl delete pod -n harness -l harness.io/name=harness-delegate`.
- **Docker Hub access token:** create one at hub.docker.com → Account settings → Personal access tokens, with **Read & Write** scope.
- **GitHub PAT:** create a classic token with `repo` scope (or a fine-grained token with Contents read on `harness-demo`).

## 1. Secrets

**Project Settings → Secrets → + New Secret → Text**

| Name / Identifier | Value |
|---|---|
| `github_pat` | GitHub PAT |
| `dockerhub_pat` | Docker Hub access token |

## 2. Connectors

**Project Settings → Connectors → + New Connector.**

Use the same identifiers shown below, because the pipeline references them. The full YAML is in `.harness/connectors/` if you'd rather check or paste it.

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
| Delegate selector | `harness-delegate` |

Click **Test** on each connector. All three should pass.

## 3. Templates (bonus exercise)

**Project Settings → Templates → + New Template → Import From Git.** Import both:

| Template | Git connector | Repo | Branch | YAML path |
|---|---|---|---|---|
| Multi-Arch Docker Build and Push (`v1`) | `github_connector` | `harness-demo` | `main` | `.harness/templates/multiarch_docker_build_push_v1.yaml` |
| HTTP Smoke Test (`v1`) | `github_connector` | `harness-demo` | `main` | `.harness/templates/http_smoke_test_v1.yaml` |

If the import dialog asks for a name or identifier, use the ones in the YAML: `multiarch_docker_build_push` and `http_smoke_test`, both version `v1`.

## 4. Service, environment, infrastructure

Create each entity, switch to the **YAML** view, and paste the file:

1. **Services → + New Service:** paste `.harness/services/demo_service.yaml`.
2. **Environments → + New Environment:** paste `.harness/environments/dev.yaml`.
3. Open environment **dev → Infrastructure Definitions → + Infrastructure Definition:** paste `.harness/infrastructures/minikube.yaml`.

These can also be imported as remote entities from Git, the same way as the templates.

## 5. Pipeline

**Pipelines → + Create a Pipeline → Import From Git**

| Field | Value |
|---|---|
| Name | `demo-service-ci-cd` |
| Git connector | `github_connector` |
| Repository | `harness-demo` |
| Branch | `main` |
| YAML path | `.harness/pipelines/demo-service-ci-cd.yaml` |

The pipeline is stored in Git (Harness Git Experience). Edits made in the Harness UI are committed back to the repo.

## 6. First run

**Run** and set:

| Input | Value |
|---|---|
| Git branch | `main` |
| `os_variant` | `ubuntu` |
| `app_version` | `v1` |

The first run takes about 8–10 minutes: QEMU builds the arm64 layers and the buildx cache is cold.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| CI stage won't start: *Harness Cloud not available / verify account* | Free accounts must be verified before using Harness Cloud. Follow the prompt in the UI (Account → Subscriptions). |
| `Unit Tests` can't pull the maven image | `dockerhub_connector` isn't set to "Connect through Harness Platform", or `dockerhub_pat` is wrong. |
| `docker login` fails in a build step | Check `dockerhub_pat` and that the token has **Write** scope. |
| Deploy fails with *Delegate not available* | The delegate pod isn't running. Start minikube and check `kubectl get pods -n harness`. |
| Rolling Deployment times out with `ImagePullBackOff` | The tag `<build #>-<os_variant>` doesn't exist. Usually only the Deploy stage was run (this is the rollback demo). |
| Smoke Test fails | `kubectl logs -n demo deploy/demo-service`. The step output shows the last response. |
