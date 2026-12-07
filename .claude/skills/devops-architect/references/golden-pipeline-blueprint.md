# Golden Pipeline blueprint: enterprise customer demo brief

The brief below is the user's own specification, kept verbatim so it can be applied consistently. Read it when asked for a "golden pipeline", an enterprise-scale Harness demo, locked templates, OPA policies, delegate RBAC, a Harness RBAC matrix, or a live demo runbook.

Contents: [The brief](#the-brief-verbatim) · [How it maps to this repo](#how-it-maps-to-this-repo) · [Feasibility check before building](#feasibility-check-before-building)

---

## The brief (verbatim)

### Role & Objective
Act as a Principal DevOps & Platform Architect specializing in Harness.io, Kubernetes security, and Policy-as-Code. Your task is to generate a complete, production-grade set of configuration files, YAML pipelines, Rego policies, Kubernetes RBAC manifests, and a live demo runbook to showcase Harness at enterprise scale for a customer demonstration.

### Demo Scenario & Architecture
Build an end-to-end "Golden Pipeline" setup for a sample microservice (`payment-service`) deployed across two Kubernetes clusters (`us-east-prod` and `eu-west-prod`). The setup must prove:
1. **Scale & Speed:** Ephemeral Kubernetes build infrastructure, matrix parallelism, and CI intelligence.
2. **Rigid Governance:** Locked pipeline templates and automated OPA policy enforcement.
3. **Kubernetes & Platform Security:** Outbound-only namespace-scoped Delegates, OIDC/IRSA authentication (no static secrets), external vault integration, and granular Harness RBAC.
4. **Resilient CD:** Multi-cluster Canary rollout with AI-driven Continuous Verification (CV) and automated rollback.

### Required Deliverables
Generate clean, valid, well-commented code and configuration files organized into the following 6 sections:

#### 1. Harness Golden Pipeline YAML (`.harness/pipeline.yaml`)
Create a complete Harness Pipeline YAML (using Harness YAML v1 schema) stored in Git Experience that includes:
- **Stage 1: CI (Build, Intelligence & Security)**
  - Run on Kubernetes cluster build infrastructure (ephemeral pods).
  - Configure a **Matrix Strategy** (`maxConcurrency: 3`) across multiple microservice modules (`auth`, `billing`, `ledger`) or test suites.
  - Enable **Test Intelligence** and **Cache Intelligence**.
  - Include a **Security Testing Orchestration (STO)** step (e.g., Trivy or Semgrep) configured with a failure threshold (`fail_on_severity: CRITICAL`).
  - Build and push a Docker image using OIDC/IRSA (no hardcoded credentials).
- **Stage 2: Staging & Approval Gate**
  - Deploy to `staging` environment using a Rolling strategy.
  - Include a **Harness Approval Step** restricted to a specific RBAC User Group (`Release_Managers`) and reference a **Deployment Freeze Window**.
- **Stage 3: Production Multi-Cluster Canary & Auto-Rollback**
  - Use a **Matrix Strategy** to deploy simultaneously to `us-east-prod` and `eu-west-prod` using specific Delegate Selectors (`delegate-us-east`, `delegate-eu-west`).
  - Configure a **Canary Deployment** (20% traffic -> Verify -> 100% traffic).
  - Include a **Verify Step (Continuous Verification)** connected to Prometheus/Datadog checking error rate and latency, paired with an automated **Rollback Stage/Step** triggered on verification failure.

#### 2. Locked Pipeline Template YAML (`.harness/template.yaml`)
- Provide an Account/Org-level **Pipeline Template** showing how platform engineers lock the STO security scan and Continuous Verification steps while exposing only `<+input>` variables (such as `image_tag` and `environment`) to developers.

#### 3. OPA Policy-as-Code (Rego Rules)
Write 3 practical Open Policy Agent (`.rego`) policies compatible with Harness Policy Sets (`On Run` / `On Save` events):
1. **Enforce Mandatory Security Scan:** Deny pipeline execution if the STO security step is missing or bypassed.
2. **Block Mutable Image Tags:** Deny deployment if any container image uses `:latest` or lacks a semantic version/commit SHA tag.
3. **Enforce Production Approval & Freeze:** Deny production stage execution if a manual approval step is absent.

#### 4. Least-Privilege Kubernetes RBAC for Harness Delegate (`delegate-rbac.yaml`)
- Provide Kubernetes manifests (`Namespace`, `ServiceAccount`, `Role`, and `RoleBinding`) for deploying a **namespace-scoped Harness Delegate** (strictly avoiding `cluster-admin`).
- Include annotations on the `ServiceAccount` for cloud workload identity (e.g., AWS IRSA `https://amazonaws.com` or GCP Workload Identity).
- Explain how this enforces outbound-only TLS communication and isolates blast radius.

#### 5. Harness Platform RBAC Matrix (YAML / Terraform / Configuration Guide)
- Provide the exact permission mapping (Resource Groups + Roles + User Groups) for two distinct demo personas:
  - **Persona A (`Developer`):** Can view/execute pipelines in `Dev`/`QA`, view `Prod` logs, but cannot execute or approve `Prod` deployments or edit OPA policies.
  - **Persona B (`SRE / Release Manager`):** Can approve `Prod` gates, trigger manual rollbacks, and override active Deployment Freeze Windows.

#### 6. Step-by-Step Live Demo Script & Failure Injection Guide
Provide a concise 15-minute walkthrough script explaining:
- Exact commands/actions to trigger **Failure Mode 1** (OPA Policy blocks a `:latest` tag or missing STO step).
- Exact commands/actions to showcase **CI Scale & Secret Masking** in live logs.
- Exact commands/actions to trigger **Failure Mode 2** (injecting synthetic HTTP 500 errors/latency during the Canary phase to trigger Continuous Verification auto-rollback).

### Formatting & Constraints
- Use valid, up-to-date Harness YAML syntax (`pipeline:`, `stages:`, `spec:`, `execution:`, `steps:`).
- Clearly mark placeholder values (e.g., `<YOUR_ORG_ID>`, `<YOUR_CONNECTOR_REF>`) so they are easy to find and replace.
- Keep comments clear and focused on explaining *why* each configuration matters for enterprise security and scale.

---

## How it maps to this repo

The brief describes a target state. This repo has one local minikube cluster and a free Harness plan, so each requirement is either **live** (built and run here) or **reference** (written as a complete, clearly marked artifact that can't run here).

**Working scope (user decision, 2026-12-07):** work on the **account-level pipeline only**: `account-delegate-demo` in `default / default_project`, deployed through the account delegate. Do not change `project-delegate-demo` (`Org_A / demo_java_build`).

| Brief requirement | In this repo |
|---|---|
| Sample microservice `payment-service` | The existing `demo-service`. Keep its name in live files; use `payment-service` only in the reference artifacts |
| Two prod clusters `us-east-prod`, `eu-west-prod` | One minikube cluster. Live: simulate each "cluster" as its own namespace behind the same delegate. Reference: real two-cluster files with `<PLACEHOLDERS>` |
| K8s ephemeral build infra | Live CI runs on Harness Cloud (hosted ephemeral VMs, equivalent in spirit). Reference: Kubernetes build-infrastructure variant |
| Matrix, Test Intelligence, Cache Intelligence | Live if licensed (Java/Maven app, so modules become OS variants / test suites) |
| STO with `fail_on_severity` | Live (Trivy, already in the pipeline) |
| OIDC/IRSA, no static secrets | Docker Hub has no OIDC, so live uses the secret; reference shows IRSA/GCP WIF on ECR/GAR |
| Approval + `Release_Managers` + freeze window | Live if user groups and freeze windows are available on this plan |
| Canary + Continuous Verification | Canary live (`K8sCanaryDeploy`); Verify step only if the CV (SRM) module is licensed; otherwise reference |
| OPA Rego policies | Rego files in the repo; live only if Policy as Code is available |
| Namespace-scoped delegate RBAC | Live (already built: `scripts/demo-env.sh`); reference file adds IRSA annotations |
| Harness RBAC matrix | Reference (custom roles need a paid plan; see `docs/RBAC.md`) |
| Demo script + failure injection | Written for what is live; the rest marked reference |

## Feasibility check before building

Before promising any "live" item, verify it against the real account (the `harness-cicd` skill lists the API calls):
1. Licensed modules: `GET /ng/api/licenses/account` (CV needs SRM; the free account listed CI, CD, STO, SSCA, but no SRM).
2. Policy as Code: whether `GET /pm/api/v1/policies` is available.
3. Freeze windows and user groups: whether they exist or can be created.
4. Step types: submit an invalid step type to the schema and read the enum, to see whether `RunTests` (Test Intelligence), `Verify` and canary steps are accepted.

Report what is live versus reference before writing the pipeline, and never present a reference artifact as something that ran.

### Result of the feasibility check on this account (2026-12-07)

| Capability | Result |
|---|---|
| OPA Policy as Code | Available (`GET /pm/api/v1/policies` answers; example policies exist, no policy sets yet) |
| Continuous Verification (CV / SRM) | **Not licensed.** The `Verify` step type exists in the schema but cannot run here |
| User groups | Only `All Account Users` exists; custom groups can be created |
| Custom roles / resource groups | Paid tier (see `docs/RBAC.md`) |
| Freeze windows | API route not identified (`/pipeline/api/freeze/getFreezeList`, `/gateway/...`, `/list` all returned 404); check in the UI, or find the route |
| Step types | `RunTests` (Test Intelligence), `Policy`, `StoPolicyEnforcement`, `SscaOrchestration` valid in CI; `K8sCanaryDeploy`, `K8sCanaryDelete`, `HarnessApproval`, `Barrier`, `Verify` valid in CD |
