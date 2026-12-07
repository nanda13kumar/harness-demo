# harness-demo

One Java (Spring Boot) microservice, delivered by **two Harness CI/CD pipelines** to a local **minikube** cluster. The pipelines differ in which **delegate scope** performs the deployment:

| App | Harness location | Delegate | What it shows |
|---|---|---|---|
| **`account-delegate-demo`** | org `default` / `default_project` | `harness-delegate` (**account**-level, `cluster-admin`) | One delegate shared by every org and project: simple, but broad |
| **`project-delegate-demo`** | org `Org_A` / project `demo-java-build` | `harness-demo-project-delegate` (**project**-level, one namespace only) | Isolation: only this project can use it, and it can only touch its own namespace |

Both pipelines:
- build **multi-arch** images (`linux/amd64` and `linux/arm64`) with **Ubuntu** and **CentOS** bases on **Harness Cloud**
- push them to **Docker Hub**
- do a **rolling deploy** with a smoke test and **automatic rollback**

The project pipeline also has an **approval** gate. The deployed app reports which delegate deployed it.

## Architecture

```mermaid
flowchart LR
    subgraph H["Harness SaaS"]
      direction TB
      ACC["Account: GitHub + Docker Hub connectors,<br/>secrets, step templates,<br/>k8s connector → account delegate"]
      P1["default_project<br/>pipeline account-delegate-demo"]
      P2["org Org_A / demo_java_build<br/>pipeline project-delegate-demo<br/>+ k8s connector → project delegate"]
      ACC -.shared.-> P1 & P2
    end
    CI["Harness Cloud CI<br/>tests + buildx (amd64/arm64,<br/>Ubuntu/CentOS)"] --> DH[(Docker Hub<br/>nanda13kumar/demo-service)]
    P1 & P2 --> CI
    subgraph MK["minikube on laptop (3 nodes, arm64)"]
      AD["harness-delegate<br/>ns harness<br/>account scope, cluster-admin"] --> A1["account-delegate-demo<br/>ns account-delegate-demo"]
      PD["harness-demo-project-delegate<br/>ns harness-delegate-project<br/>project scope, 1-namespace Role"] --> A2["project-delegate-demo<br/>ns project-delegate-demo"]
    end
    P1 <-->|outbound HTTPS| AD
    P2 <-->|outbound HTTPS| PD
    DH --> A1 & A2
```

Delegates only make **outbound** connections to Harness, so the laptop needs no inbound ports.

## What the app returns

`GET /`:

```json
{"message":"Hello from project-delegate-demo, deployed by the project-level Harness delegate 'harness-demo-project-delegate'",
 "app":"project-delegate-demo","version":"v2","hostname":"project-delegate-demo-75d89d8db-tqs49",
 "os":"CentOS Stream 9","arch":"aarch64","startedAt":"2026-12-01T17:46:51.412Z",
 "delegate":{"scope":"project","name":"harness-demo-project-delegate"},
 "deployment":{"harnessOrg":"Org_A","harnessProject":"demo_java_build","pipeline":"project_delegate_demo","executionId":"…","buildNumber":"1"}}
```

| Field | Source |
|---|---|
| `app`, `version` | Pipeline variables `app_name` and `app_version` (bump the version to watch a rollout) |
| `delegate.scope`, `delegate.name` | Fixed pipeline variables that match the delegate behind that pipeline's Kubernetes connector |
| `deployment.*` | Harness expressions: `<+org.identifier>`, `<+project.identifier>`, `<+pipeline.identifier>`, `<+pipeline.executionId>`, `<+pipeline.sequenceId>` |
| `hostname`, `os`, `arch`, `startedAt` | The container itself: pod name, `/etc/os-release`, JVM architecture, JVM start time |

In the browser: **http://account-app.nandakumar.com/** and **http://project-app.nandakumar.com/**. These resolve locally through `/etc/hosts`, `minikube tunnel` and the NGINX ingress (see [SETUP.md §4](docs/SETUP.md)). Each pipeline's last step prints its URL.

Outside Harness (for example `docker run`), the delegate fields are `none` and the message says *not deployed by Harness*. `/actuator/health/liveness` and `/actuator/health/readiness` back the Kubernetes probes.

## Repository layout

| Path | Contents |
|---|---|
| [`app/`](app/) | Spring Boot 3.5 / Java 21 service (`config/`, `runtime/`, `api/`, `controller/`), tests, multi-arch Dockerfile (`ubuntu` and `centos` targets), `build.sh` |
| [`k8s/`](k8s/) | Deployment, Service and Ingress (`<app>.nandakumar.com`), templated with one `values.yaml` shared by both pipelines |
| [`.harness/account/`](.harness/account/) | Shared: GitHub, Docker Hub and account-delegate Kubernetes connectors; step templates |
| [`.harness/projects/default_project/`](.harness/projects/default_project/) | `account-delegate-demo` pipeline, service, environment, infrastructure |
| [`.harness/projects/demo_java_build/`](.harness/projects/demo_java_build/) | `project-delegate-demo` pipeline, service, environment, infrastructure, project-delegate Kubernetes connector |
| [`delegate/`](delegate/) and [`scripts/install-delegate.sh`](scripts/install-delegate.sh) | Project-level delegate with no cluster-wide permissions |
| [`scripts/local-dns.sh`](scripts/local-dns.sh) | `add`, `remove` or `check` for the local `*.nandakumar.com` names (`/etc/hosts` → `minikube tunnel`) |
| [`scripts/demo-env.sh`](scripts/demo-env.sh) | `create`, `delete` or `status` for the `account` or `project` app namespace, plus the delegate's namespace grant and a permission check |
| [`docs/SETUP.md`](docs/SETUP.md) | One-time Harness setup for both pipelines |
| [`docs/DEMO.md`](docs/DEMO.md) | Demo script |
| [`docs/RBAC.md`](docs/RBAC.md) | Least-privilege users, groups and roles: phase 2, once licensed |
| [`golden/`](golden/README.md) | Golden Pipeline v2 plan (multi-team tiers, queueing, auto-abort), Rego policies, reference artifacts. Plan only; see `golden/PLAN.md` |
| [`docs/LAB-NOTES.md`](docs/LAB-NOTES.md) | Lab write-up: decisions, issues, screenshot checklist |
| [`.claude/skills/`](.claude/skills/) | Claude skills used and improved while building this |

## Getting started

```bash
minikube start                                  # or ../minikube-cluster.sh start
./scripts/demo-env.sh create account            # ns account-delegate-demo
./scripts/demo-env.sh create project            # ns project-delegate-demo (+ namespace-only grant)
```

Then follow [docs/SETUP.md](docs/SETUP.md), and [docs/DEMO.md](docs/DEMO.md) for the walkthrough.
