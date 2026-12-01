# harness-demo

End-to-end Harness CI/CD for a Java (Spring Boot) microservice. The pipeline:
- builds **multi-arch** images (`linux/amd64` and `linux/arm64`) on **Harness Cloud**, with two OS bases: **Ubuntu** and **CentOS**
- pushes them to **Docker Hub**
- deploys to a local **minikube** cluster through a **Harness Delegate**, using a rolling update
- waits for a **tech lead's approval** (whoever starts a run can never approve it)
- runs a smoke test and rolls back automatically if it fails

Access follows least privilege:
- Everything sits in Harness **org `demo`** (tag `env:dev`) and **project `harness-demo`**.
- Developers, the tech lead, DevOps and an automation service account each get only the access they need. See [docs/RBAC.md](docs/RBAC.md).
- The org-level delegate can deploy **only to the `demo` namespace**.

It covers every exercise in the Implementation Engineering Lab: cluster, delegate, CI, CD, and step templates for the bonus.

## Architecture

```mermaid
flowchart LR
    dev[git push / Run pipeline] --> H[Harness SaaS]
    subgraph CI["Build stage (Harness Cloud, amd64 VM)"]
      T[Unit Tests<br/>maven + JUnit report] --> U["Build &amp; Push Ubuntu<br/>(step template)"] --> C["Build &amp; Push CentOS<br/>(same step template)"]
    end
    H --> CI
    GH[(GitHub<br/>harness-demo)] -. clone .-> CI
    C -- "amd64 + arm64 manifest lists" --> DH[(Docker Hub<br/>nanda13kumar/demo-service)]
    CI --> AP{{"Approval<br/>demo_tech_leads"}} --> D
    subgraph MK["minikube on laptop (3 nodes, arm64)"]
      D["demo-dev-delegate (org: demo, tag: dev)<br/>ns: harness-delegate-dev<br/>RBAC: namespace demo only"] -->|kubectl apply| APP[demo-service x2<br/>ns: demo]
      D -->|"Smoke Test (step template)"| APP
    end
    H <-->|outbound HTTPS only| D
    DH -- pull arm64 variant --> APP
    GH -. k8s manifests .-> D
```

The delegate only makes **outbound** connections to Harness, so the laptop cluster needs no inbound ports or VPN.

## Repository layout

| Path | Contents |
|---|---|
| [`app/`](app/) | Spring Boot 3.5 / Java 21 service, unit tests, multi-arch Dockerfile (`ubuntu` and `centos` targets), `build.sh` |
| [`k8s/`](k8s/) | Kubernetes manifests (Deployment, Service) templated with Harness `values.yaml`. The namespace comes from `demo-env.sh`, because the delegate isn't allowed to create namespaces. |
| [`.harness/pipelines/`](.harness/pipelines/) | `demo-service-ci-cd` pipeline (project `harness_demo`): Build, then Approval, then Deploy |
| [`.harness/templates/`](.harness/templates/) | Org-level step templates: `multiarch_docker_build_push` (CI) and `http_smoke_test` (CD) |
| [`.harness/connectors/`](.harness/connectors/) | Org-level connectors (GitHub, Docker Hub, minikube through the `dev` delegate) |
| [`.harness/services`, `environments`, `infrastructures`](.harness/) | Project-level entities the pipeline references |
| [`delegate/`](delegate/) and [`scripts/install-delegate.sh`](scripts/install-delegate.sh) | Org-level delegate with no cluster-wide permissions (`install`, `uninstall`, `status`) |
| [`scripts/demo-env.sh`](scripts/demo-env.sh) | `create` the `demo` namespace and grant the delegate access to it, `delete` both gracefully, or show `status` with a permission check |
| [`docs/RBAC.md`](docs/RBAC.md) | Users, groups, roles, resource groups and service account (least privilege) |
| [`docs/SETUP.md`](docs/SETUP.md) | One-time Harness UI setup (secrets, connectors, imports) |
| [`docs/DEMO.md`](docs/DEMO.md) | Demo script for the hiring team |
| [`docs/LAB-NOTES.md`](docs/LAB-NOTES.md) | Lab write-up: decisions, issues hit, and screenshot checklist |

## The service

`GET /` reports which build is answering:

```json
{"message":"Hello from demo-service","version":"v2","hostname":"demo-service-7f65d5d667-5676b","os":"CentOS Stream 9","arch":"aarch64"}
```

| Field | Shows |
|---|---|
| `version` | The `APP_VERSION` set by the pipeline. Bump it to watch a rollout. |
| `hostname` | The pod that served the request |
| `os` | Which image variant is deployed (Ubuntu or CentOS) |
| `arch` | Which CPU architecture was pulled from the multi-arch image |

`/actuator/health/liveness` and `/actuator/health/readiness` back the Kubernetes probes. See [`app/README.md`](app/README.md) for local build and run details.

## Pipeline: `demo-service-ci-cd`

| Stage | Step | Details |
|---|---|---|
| **Build** (CI, Harness Cloud) | Unit Tests | `mvn test` in `maven:3.9.11-eclipse-temurin-21`. JUnit results go to the Tests tab. |
| | Build and Push Ubuntu | **Template** `multiarch_docker_build_push`, `TARGET=ubuntu` |
| | Build and Push CentOS | **Same template**, `TARGET=centos` |
| **Approve Deployment** | Tech Lead Approval | `HarnessApproval` by `org.demo_tech_leads`. The person who started the run can't approve it. |
| **Deploy to Minikube** (CD) | Rolling Deployment | `K8sRollingDeployment` of the `k8s/` manifests, waits until the rollout is steady |
| | Smoke Test | **Template** `http_smoke_test` runs on the delegate. It calls the service and checks that `version` matches. |
| | *(on failure)* Rolling Rollback | Stage rollback to the previous release |

Runtime inputs: **branch**, **`os_variant`** (`ubuntu` or `centos`) and **`app_version`** (default `v1`).

Image tags: `nanda13kumar/demo-service:<build #>-ubuntu` and `:<build #>-centos`, plus `latest-ubuntu` and `latest-centos`.

## Getting started

1. Start the cluster with `../minikube-cluster.sh start` (or `minikube start`).
2. Do the one-time Harness setup in [docs/SETUP.md](docs/SETUP.md): org, project, delegate, connectors, templates and pipeline. Then do access control in [docs/RBAC.md](docs/RBAC.md).
3. Run the pipeline. [docs/DEMO.md](docs/DEMO.md) has the full walkthrough.
