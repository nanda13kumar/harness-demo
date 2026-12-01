# Lab notes: Implementation Engineering Lab

These are the working notes the lab brief asks for. Each exercise lists the decisions made, the issues hit, and the screenshots to capture (paste them under `docs/screenshots/` and link them here).

## 1. Kubernetes cluster setup

- **Setup:** a 3-node minikube cluster (1 control plane and 2 workers) on an Apple Silicon Mac (arm64). It's started with `minikube-cluster.sh`, which also labels the worker nodes and opens the dashboard.
- **Why multi-node:** it makes the rolling update visible, because pods move between nodes. It's also closer to a real cluster.
- **Screenshots:**
  - [ ] `kubectl get nodes -o wide`
  - [ ] minikube dashboard

## 2. Harness trial and delegate install

- **Setup:** a Kubernetes delegate (manifest install) in namespace `harness`, with cluster-admin through a ClusterRoleBinding. It has an upgrader CronJob for automatic updates.
- **Issue hit:** after restarting minikube, the delegate crash-looped with:
  ```
  could not register the runner: ... dial tcp: lookup app.harness.io: i/o timeout
  ```
  - **Diagnosis:** the delegate container started before CoreDNS was ready again after the node restart. Running `nslookup` from a test pod on each node a minute later resolved fine.
  - **Fix:** `kubectl delete pod -n harness -l harness.io/name=harness-delegate`.
  - **Lesson:** the delegate needs outbound DNS and HTTPS to `app.harness.io`. Check those first when it won't register.
- **Screenshots:**
  - [ ] Delegates page showing Connected
  - [ ] `kubectl get pods -n harness`

## 3. Harness CI

- **Setup:** a CI stage on **Harness Cloud** (linux/amd64).
  - **Unit Tests:** a Run step with the `maven:3.9.11-eclipse-temurin-21` image, publishing JUnit reports.
  - **Build and push:** `docker buildx` with QEMU builds multi-arch images (amd64 and arm64) for two OS bases (Ubuntu 24.04 and CentOS Stream 9), and pushes them to Docker Hub.
- **Why buildx in a Run step instead of the built-in Build and Push step:** buildx gives explicit control over multi-platform builds and Dockerfile targets, and shows the multi-arch manifest in the log.
- **Dockerfile design:** the Maven build stage runs on `$BUILDPLATFORM`, so it compiles once at native speed. Only the runtime OS layer is built per architecture.
- **Connectors:** connect through the Harness Platform, which Harness Cloud builds require.
- **Screenshots:**
  - [ ] Pipeline studio, Build stage
  - [ ] Tests tab
  - [ ] Build log showing `imagetools inspect` with both platforms
  - [ ] Docker Hub tags

## 4. Harness CD

- **Setup:** a Deployment stage.
  - **Service:** Kubernetes manifests from GitHub (`k8s/`), plus `values.yaml` with Harness expressions, and a Docker Hub artifact tagged `<+pipeline.sequenceId>-<+pipeline.variables.os_variant>`.
  - **Environment and infrastructure:** environment `dev`, infrastructure `minikube` (KubernetesDirect through the delegate, namespace `demo`).
  - **Execution:** a rolling deployment, then a smoke test, with stage rollback on any failure.
- **Screenshots:**
  - [ ] Service definition
  - [ ] Execution graph
  - [ ] Rolling deployment logs
  - [ ] `kubectl get pods -n demo -o wide`
  - [ ] curl output

## 5. Bonus: templates

- **`multiarch_docker_build_push` (step template, CI, v1):** parameterized by image, tag, target, platforms, build context and registry credentials. The pipeline uses it **twice**, once per OS.
- **`http_smoke_test` (step template, CD, v1):** a Shell Script step that runs on the delegate. It polls a URL until the response contains an expected string, and its failure triggers rollback.
- **Both are stored in Git** and imported into Harness, so changes to them are reviewed like code.
- **Screenshots:**
  - [ ] Templates list
  - [ ] Template studio
  - [ ] Pipeline step showing "Using template v1"

## 6. Separation and least-privilege access

- **Scopes:**
  - Org `demo` (tag `env:dev`) holds the shared platform: org-level delegate, connectors, secrets and step templates. DevOps owns it.
  - Project `harness-demo` holds the application: pipeline, service, environment and infrastructure.
  - Project resources refer to org resources with the `org.` prefix.
- **Delegate:**
  - The original install was an *account-level* delegate (installed with an account token) bound to `cluster-admin`.
  - It was replaced with `demo-dev-delegate`, installed with an **org-scoped token** and tagged `dev`. Its service account has **no ClusterRoleBinding**: only a Role in namespace `demo`, plus read access to that one namespace object.
  - **Lesson:** a delegate's Harness scope controls *who can send it work*. Its Kubernetes service account controls *what it can do*. Least privilege needs both.
- **Consequence:**
  - The delegate can no longer create namespaces, so `k8s/namespace.yaml` was removed.
  - `scripts/demo-env.sh` now creates the namespace and the delegate's permissions together (the platform owns the namespace; the pipeline owns the app).
  - This was verified with `kubectl auth can-i --as=system:serviceaccount:harness-delegate-dev:demo-dev-delegate`, and with a full apply, rollout and rollback while impersonating that service account.
- **Access control:**
  - Groups `demo_developers` (10), `demo_tech_leads` (1) and `demo_devops` (1), plus service account `demo_automation`, all created at org scope.
  - Custom roles: `org_shared_consumer` (connectors and templates View and Access; secrets **Access only**), `project_developer` (pipelines View and Execute; no Edit), and `org_platform_engineer` (platform resources, but no user or role management).
  - Resource group `rg_project_preprod` limits environments to **Pre-Production**.
  - The pipeline's Approval stage uses `disallowPipelineExecutor`, so nobody can approve their own deployment.
  - Details are in [RBAC.md](RBAC.md).
- **Screenshots:**
  - [ ] Org overview with its tag
  - [ ] Org Delegates page showing `demo-dev-delegate`
  - [ ] `demo-env.sh status` permission check
  - [ ] Roles and resource groups
  - [ ] Developer's view (no Edit, no Approve)
  - [ ] Tech lead approving

## Other issues and observations

- *(add anything else you run into while setting up in the Harness UI)*
