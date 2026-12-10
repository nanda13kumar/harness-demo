# One-time Harness setup (free plan)

Two pipelines deploy the same app to your local minikube. They differ only in **which delegate scope** does the deploy:

| | `account-delegate-demo` | `project-delegate-demo` |
|---|---|---|
| Harness location | org `default`, project `default_project` | org `Org_A`, project `demo-java-build` (`demo_java_build`) |
| Delegate | `harness-delegate`: account-level, already installed (ns `harness`) | `harness-demo-project-delegate`: project-level (ns `harness-delegate-project`) |
| Kubernetes connector | `account.minikube_account_delegate`, usable from **any** project | `minikube_project_delegate`, visible **only** in `demo_java_build` |
| Delegate's Kubernetes permissions | `cluster-admin` (Harness's default manifest) | Role in `project-delegate-demo` only |
| Namespace / app | `account-delegate-demo` | `project-delegate-demo` |
| Stages | Build → Deploy | Build → **Approval** → Deploy |

Shared by both, at **account** level: GitHub and Docker Hub connectors, their secrets, and the two step templates. Project YAML refers to them with the `account.` prefix.

YAML lives in `.harness/account/` (shared) and `.harness/projects/<project>/`.

## 0. Prerequisites

- minikube running (`minikube status`). **Give each node at least 3–4 GiB:** `minikube-cluster.sh` defaults to 2048 MB per node, which starved the Java delegates (restarts, failed deploys). For an existing cluster: `docker update --memory 3g --memory-swap 3g minikube minikube-m02 minikube-m03`. For a new one: `MEMORY=4096 ./minikube-cluster.sh start`. Then create both namespaces and grant each delegate access to its own:
  ```bash
  ./scripts/demo-env.sh create account
  ./scripts/demo-env.sh create project
  ```
- **Docker Hub access token:** hub.docker.com → Account settings → Personal access tokens, with **Read & Write** scope.
- **GitHub PAT:** a classic token with `repo` scope, or a fine-grained token with Contents read on `harness-demo`.

## 1. Account-level shared resources

### Secrets

**Account Settings → Account Resources → Secrets → + New Secret → Text**

| Identifier (as created) | Value |
|---|---|
| `harness_demo_account_gh` | GitHub PAT |
| `harness_demo_account_dockerhub` | Docker Hub access token |

### Connectors

**Account Settings → Account Resources → Connectors → + New Connector.** Use these exact identifiers. The YAML is in `.harness/account/connectors/`.

**`Github` (GitHub, already created)**

| Field | Value |
|---|---|
| URL type | Account |
| URL | `https://github.com/`. Because of this, repo names include the owner: `nanda13kumar/harness-demo` |
| Username | `nanda13kumar` |
| Token | `harness_demo_account_gh` |
| API access | Enabled, same token |
| Connectivity mode | **Connect through Harness Platform** (Harness Cloud builds require this) |

**`nanda13kumar_dockerhub` (Docker Registry, already created)**

| Field | Value |
|---|---|
| Provider type | DockerHub |
| URL | `https://index.docker.io/v2/` |
| Username | `nanda13kumar` |
| Password | `harness_demo_account_dockerhub` |
| Connectivity mode | **Connect through Harness Platform** |

**`minikube_account_delegate` (Kubernetes cluster)**

| Field | Value |
|---|---|
| Details | **Use the credentials of a specific Harness Delegate** |
| Delegate selector | `harness-delegate` |

Click **Test** on each connector.

### Templates

**Account Settings → Account Resources → Templates.** Created through the API (inline) on 2026-12-01. To recreate them by hand, use Import From Git with connector `Github`, repo `nanda13kumar/harness-demo`, branch `main`:

| Template | YAML path |
|---|---|
| Multi-Arch Docker Build and Push (`v1`) | github.com/nanda13kumar/harness-templates `templates/step/multiarch_docker_build_push/` |
| HTTP Smoke Test (`v1`) | github.com/nanda13kumar/harness-templates `templates/step/http_smoke_test/` |

## 2. Pipeline 1: `account-delegate-demo` (org default / Default Project)

All in **Default Project**. Create each entity, switch to **YAML**, and paste the file from `.harness/projects/default_project/`:

1. **Environments → + New Environment:** paste `environments/dev.yaml`.
2. Environment **dev → Infrastructure Definitions → +:** paste `infrastructures/minikube_account_delegate.yaml`.
3. **Services → + New Service:** paste `services/account_delegate_demo.yaml`.
4. **Pipelines → + Create → Import From Git:** connector `account.Github`, repo `nanda13kumar/harness-demo`, branch `main`, path `.harness/projects/default_project/pipelines/account-delegate-demo.yaml`.

Steps 1–4 and the account `minikube_account_delegate` connector were created through the Harness API on 2026-12-01 (see the `harness-cicd` skill for the calls).

Check that the delegate is Connected under **Account Settings → Delegates** (`harness-delegate`).

> **The delegate image must be the full-featured one.** The Harness-generated manifest had installed `harness/delegate:3.9.0`, which can't run CD artifact tasks (`DOCKER_ARTIFACT_TASK_NG Task type not supported`). It was replaced in place on 2026-12-02 with `delegate/account-delegate.yaml` (`harness/delegate:26.11.90503`, same name and token Secret):
> ```bash
> sed -e "s#__DELEGATE_IMAGE__#harness/delegate:26.11.90503#" -e "s#__HARNESS_ACCOUNT_ID__#<your-account-id>#" \
>   delegate/account-delegate.yaml | kubectl apply -f -
> ```

**Verified 2026-12-02:**
- Run #4 of `account-delegate-demo` succeeded: Build, Rolling Deployment and Smoke Test.
- 2/2 pods run `nanda13kumar/demo-service:account-delegate-demo-4-ubuntu`.
- `GET /` reports `delegate.scope=account` and the run's execution ID.

## 3. Pipeline 2: `project-delegate-demo` (org Org_A / project demo-java-build)

### Org and project

Created in the UI: org **`Org_A`**, project **`demo-java-build`** (identifier `demo_java_build`; identifiers can't contain `-`). Modules: CI, CD and STO.

### Project-level delegate

1. **Project demo-java-build → Project Settings → Delegates → Tokens → + New Token** (name `harness-demo-project-delegate-token`). Creating the token at **project** scope is what makes the delegate project-level. (This can also be done through the API: `POST /ng/api/delegate-token-ng` with the org and project identifiers.)
2. Install it. Your account ID is in the Harness URL after `/account/`:
   ```bash
   HARNESS_ACCOUNT_ID=<your-account-id> ./scripts/install-delegate.sh install   # prompts for the token (hidden)
   ./scripts/demo-env.sh status project   # delegate Ready, and only "yes" for its own namespace
   ```
3. Check **Project Settings → Delegates**: `harness-demo-project-delegate` shows **Connected**.

### Project entities

From `.harness/projects/demo_java_build/`, inside project **demo-java-build**:

1. **Project Settings → Connectors → + New Connector → Kubernetes cluster:** identifier `minikube_project_delegate`, "Use the credentials of a specific Harness Delegate", selector `harness-demo-project-delegate`.
2. **Environments → +:** paste `environments/dev.yaml`. Then **Infrastructure Definitions → +:** paste `infrastructures/minikube_project_delegate.yaml`.
3. **Services → +:** paste `services/project_delegate_demo.yaml`.
4. **Pipelines → + Create → Import From Git:** path `.harness/projects/demo_java_build/pipelines/project-delegate-demo.yaml`.

**Verified 2026-12-07:** run #5 of `project-delegate-demo` (Org_A / demo_java_build) succeeded: Build, Approval, Rolling Deployment, Smoke Test and Publish URLs. `http://project-app.nandakumar.com/` returns `delegate.scope=project`, `delegate.name=harness-demo-project-delegate`, `harnessOrg=Org_A`, `harnessProject=demo_java_build`. Two earlier runs failed or expired for infrastructure/operational reasons (starved delegate node, unattended approval); see the skills for the lessons.

The **Approval** stage uses the built-in group `_project_all_users`, so you can approve your own run for now. Once real users and roles exist (see [RBAC.md](RBAC.md)), switch it to a tech-lead group with `disallowPipelineExecutor: true`.

## 4. Browser access: `http://<app>.nandakumar.com/`

`nandakumar.com` isn't a real domain, so the names resolve **locally**:

```
browser → /etc/hosts (*.nandakumar.com → 127.0.0.1) → minikube tunnel (127.0.0.1:80)
        → NGINX ingress controller → Ingress (matched by Host) → Service → pods
```

With the **Docker driver on macOS** the minikube IP (`192.168.49.2`) isn't reachable from the Mac. `minikube tunnel` exposes the ingress controller on `127.0.0.1` instead.

One-time setup (already done: `minikube addons enable ingress`):

```bash
# Terminal 1: keep it running. It asks for your password to bind ports 80/443.
minikube tunnel

# Terminal 2: add the names to /etc/hosts (asks for sudo; safe to re-run), then check
./scripts/local-dns.sh add
./scripts/local-dns.sh check      # HTTP 200 for each deployed app
```

| App | Browser URL | In-cluster Service URL |
|---|---|---|
| account-delegate-demo | http://account-app.nandakumar.com/ | http://account-delegate-demo.account-delegate-demo.svc.cluster.local/ |
| project-delegate-demo | http://project-app.nandakumar.com/ | http://project-delegate-demo.project-delegate-demo.svc.cluster.local/ |

The last pipeline step, **Publish URLs**, does three things:
- Checks the hostname route from inside the cluster, through the ingress controller with a `Host` header.
- Prints both URLs in its log.
- Exports them as step outputs `APP_URL` and `SERVICE_URL` (the step's **Output** tab).

**Real-world equivalent:** a public DNS **CNAME** (`app.example.com` → the cloud load balancer's hostname) in front of the same Ingress. Locally, `/etc/hosts` can only map names to IPs, so it plays that role with `127.0.0.1`.

To undo: `./scripts/local-dns.sh remove`, then stop the tunnel with Ctrl-C.

## 5. Run both

| Input | Value |
|---|---|
| Git branch | `main` |
| `os_variant` | `ubuntu` or `centos` |
| `app_version` | `v1` |
| `security_scan` | `true` (Trivy image scans, about 75 s extra, fails on un-excepted CRITICAL findings) or `false` |

Then check from inside the cluster:

```bash
kubectl run curl --rm -i --restart=Never -n harness --image=curlimages/curl:8.11.1 -- \
  sh -c 'curl -s account-delegate-demo.account-delegate-demo.svc.cluster.local/; echo; curl -s project-delegate-demo.project-delegate-demo.svc.cluster.local/'
```

Each response names its delegate:

```json
{"message":"Hello from project-delegate-demo, deployed by the project-level Harness delegate 'harness-demo-project-delegate'",
 "app":"project-delegate-demo","version":"v2","hostname":"project-delegate-demo-75d89d8db-tqs49","os":"CentOS Stream 9","arch":"aarch64",
 "startedAt":"2026-12-01T17:46:51.412Z",
 "delegate":{"scope":"project","name":"harness-demo-project-delegate"},
 "deployment":{"harnessOrg":"Org_A","harnessProject":"demo_java_build","pipeline":"project_delegate_demo","executionId":"…","buildNumber":"1"}}
```

Image tags are unique per pipeline: `nanda13kumar/demo-service:<app_name>-<build #>-<os>`. Both pipelines start at build #1, so without the app prefix the tags would collide.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| CI stage won't start: *Harness Cloud not available / verify account* | Free accounts must be verified before using Harness Cloud. Follow the prompt in the UI. |
| Deploy: *no eligible delegates … Task type not supported by delegate(s)* | The delegate runs the lightweight `harness/delegate:3.x` image. Use the full-featured image (see `delegate/*.yaml`). |
| Project delegate isn't listed under Project Settings → Delegates | The token was created at account or org scope. Create it inside the project and run `install-delegate.sh install` again. |
| Delegate crash-loops with `lookup app.harness.io: i/o timeout` | CoreDNS wasn't ready after a minikube restart. Delete the delegate pod. |
| Connector test: *no eligible delegate* | The selector doesn't match the delegate name, or the delegate isn't Connected. |
| Project deploy: `forbidden: ... cannot <verb> <resource>` | The project delegate's Role lacks something the manifests now include. Add only that rule in `scripts/demo-env.sh`, then run `create project`. Never use `cluster-admin`. |
| Deploy: namespace not found | Run `./scripts/demo-env.sh create <account\|project>`. |
| Pipeline can't find `account.…` connector or template | It was created at org or project scope instead of account scope. |
| Rolling Deployment times out with `ImagePullBackOff` | The tag `<app>-<build #>-<os>` doesn't exist. Usually only the Deploy stage was run (this is the rollback demo). |
