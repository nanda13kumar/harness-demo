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

## 6. Delegate scopes and least privilege (free plan)

- **Two pipelines for the same app,** to contrast delegate scopes:
  - `account-delegate-demo` runs in `default_project` through the **account-level** `harness-delegate`.
  - `project-delegate-demo` runs in org `Org_A` / project `demo_java_build` through the **project-level** `harness-demo-project-delegate`.
- **Shared at account scope:** GitHub and Docker Hub connectors, their secrets, and both step templates. Projects refer to them as `account.<id>`. The Kubernetes connector for the account delegate is account-scoped. The one for the project delegate is project-scoped, so other projects can't see or select it.
- **Lesson: two independent layers.**
  - A delegate's *Harness scope* (set by the token it was installed with) controls **who can send it work**.
  - Its *Kubernetes service account* controls **what it can do**.
  - The account delegate still has the Harness-generated `cluster-admin` binding; `demo-env.sh status account` flags it.
  - The project delegate has no ClusterRoleBinding: just a Role in `project-delegate-demo` and `get` on that one namespace.
- **Verified before any Harness setup** by impersonating each delegate's service account:
  - Both apps deployed and rolled out.
  - The project delegate was **Forbidden** from scaling the account app.
  - Each app's `GET /` reports its delegate scope and name, Harness org and project, pipeline, build and start time.
- **Image tags are prefixed with the app name** (`<app>-<build #>-<os>`). Both pipelines' build numbers start at 1, so the tags would otherwise collide in the same Docker Hub repo.
- **The custom-role and access design is ready** in [RBAC.md](RBAC.md), pending a license.
- **Screenshots:**
  - [ ] Account Settings → Delegates
  - [ ] Project → Delegates
  - [ ] `demo-env.sh status account` vs `status project`
  - [ ] Both apps' JSON side by side
  - [ ] Forbidden cross-namespace attempt

## 7. Build performance and security scanning

- **Build speed:** 376 s → 160 s (warm cache) by building the two OS images in parallel, adding a registry layer cache, and preparing buildx once. The delegate is not in the build path (CI runs on Harness Cloud).
- **Security gate:** Trivy (built-in STO step) failed the build on real CRITICAL CVEs in Tomcat and Spring. Patched what had a fix, recorded the rest as a time-boxed exception.
- Details and measurements: [PERFORMANCE-AND-SECURITY.md](PERFORMANCE-AND-SECURITY.md).
- **Screenshots:**
  - [ ] Execution graph with the parallel build and scan steps
  - [ ] Security Tests tab (the failed run 8 shows the findings)
  - [ ] Build-time table (before / after)

## Other issues and observations

- *(add anything else you run into while setting up in the Harness UI)*
