# Golden Pipeline blueprint: enterprise multi-team demo brief (v2)

The brief below is the user's own specification, kept verbatim so it can be applied consistently. **It supersedes the earlier single-team brief (v1)**: it adds 10 teams, concurrency tiers with queuing, per-user auto-abort, a fourth OPA policy, and a seventh deliverable. Read it when asked for a "golden pipeline", multi-team scale, locked templates, OPA policies, delegate RBAC, a Harness RBAC matrix, or a demo runbook.

Contents: [The brief](#the-brief-verbatim) · [User decisions](#user-decisions-2026-12-07) · [How it maps to this repo](#how-it-maps-to-this-repo) · [Verified facts about this account](#verified-facts-about-this-account-and-harness)

---

## The brief (verbatim)

### Role & Objective
Act as a Principal DevOps & Platform Architect specializing in Harness.io, Kubernetes security, Policy-as-Code, and multi-tenant CI/CD governance. Your task is to generate a complete, production-grade set of configuration files, YAML pipelines, Rego policies, Kubernetes RBAC manifests, and a live demo runbook to showcase Harness at enterprise scale for a customer demonstration.

### Demo Scenario & Architecture
Build an end-to-end "Golden Pipeline" setup for a sample microservice (`payment-service`) shared across **10 engineering teams** and deployed across two Kubernetes clusters (`us-east-prod` and `eu-west-prod`). The setup must prove:
1. **Multi-Tenant Scale, Fair Queuing & Auto-Abort:**
   - **Team-Based Concurrency Tiers:** Out of 10 teams using the pipeline template, priority teams tagged with `Dev` are allowed up to **15 concurrent builds** in parallel, while all other teams are capped at **5 concurrent builds** (irrespective of team size). Any builds exceeding the limit must cleanly enter a **waiting queue** rather than failing.
   - **User-Scoped Auto-Abort:** If an individual team member triggers a new build while their previous build on the same pipeline is still running or queued, their old build must **automatically abort** immediately so the new build triggers without creating a stale per-user backlog (without affecting other team members' builds or aborting active CD production rollouts).
   - **Ephemeral Build Scale:** Kubernetes cluster build infrastructure with matrix parallelism and CI intelligence.
2. **Rigid Governance:** Locked pipeline templates and automated OPA policy enforcement.
3. **Kubernetes & Platform Security:** Outbound-only namespace-scoped Delegates, OIDC/IRSA authentication (no static secrets), external vault integration, and granular Harness RBAC.
4. **Resilient CD:** Multi-cluster Canary rollout with AI-driven Continuous Verification (CV) and automated rollback.

### Required Deliverables
Generate clean, valid, well-commented code and configuration files organized into the following 7 sections:

#### 1. Multi-Team Concurrency, Queueing & Auto-Abort Architecture (`.harness/concurrency-and-triggers.yaml`)
Explain and provide the exact Harness YAML configurations to implement the 10-team scheduling rules cleanly:
- **Project/Pipeline Tier Pattern (Recommended Best Practice):** Show how an Org-level Golden Template is instantiated for `Dev`-tagged teams (`maxConcurrency: 15`, queue enabled) vs. standard teams (`maxConcurrency: 5`, queue enabled), plus an alternative Stage-level **Resource Constraint** approach using dynamic keys (`<+pipeline.tags.team_tier>`).
- **Webhook / Pipeline Trigger with User-Scoped Auto-Abort:** Configure a Git trigger (`On Push` / `Pull Request`) using Harness's **Auto-Abort Previous Executions** setting scoped strictly to the triggering user (`<+pipeline.triggeredBy.email>`) and branch/PR, ensuring stale builds by the same developer are canceled while other users' builds continue undisturbed.
- **CD Safety Guardrail:** Show how auto-abort is isolated to the CI build stage so in-flight CD deployments are never unexpectedly aborted.

#### 2. Harness Golden Pipeline YAML (`.harness/pipeline.yaml`)
Create a complete Harness Pipeline YAML (using Harness YAML v1 schema) stored in Git Experience that includes:
- **Stage 1: CI (Build, Intelligence & Security)**
  - Run on Kubernetes cluster build infrastructure (ephemeral pods).
  - Configure a **Matrix Strategy** (`maxConcurrency: 3` per pipeline execution) across multiple microservice modules (`auth`, `billing`, `ledger`) or test suites.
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

#### 3. Locked Pipeline Template YAML (`.harness/template.yaml`)
- Provide an Account/Org-level **Pipeline Template** showing how platform engineers lock the STO security scan, concurrency/queueing guardrails, and Continuous Verification steps while exposing only `<+input>` variables (such as `image_tag` and `environment`) to the 10 teams.

#### 4. OPA Policy-as-Code (Rego Rules)
Write 4 practical Open Policy Agent (`.rego`) policies compatible with Harness Policy Sets (`On Run` / `On Save` events):
1. **Enforce Mandatory Security Scan:** Deny pipeline execution if the STO security step is missing or bypassed.
2. **Block Mutable Image Tags:** Deny deployment if any container image uses `:latest` or lacks a semantic version/commit SHA tag.
3. **Enforce Production Approval & Freeze:** Deny production stage execution if a manual approval step is absent.
4. **Enforce Team Concurrency Caps:** Deny pipeline creation/execution if a non-`Dev` tagged pipeline attempts to configure `maxConcurrency > 5` (or `Dev` > 15), preventing teams from bypassing queue limits.

#### 5. Least-Privilege Kubernetes RBAC for Harness Delegate (`delegate-rbac.yaml`)
- Provide Kubernetes manifests (`Namespace`, `ServiceAccount`, `Role`, and `RoleBinding`) for deploying a **namespace-scoped Harness Delegate** (strictly avoiding `cluster-admin`).
- Include annotations on the `ServiceAccount` for cloud workload identity (e.g., AWS IRSA `https://amazonaws.com` or GCP Workload Identity).
- Explain how this enforces outbound-only TLS communication and isolates blast radius across the 10 teams.

#### 6. Harness Platform RBAC Matrix (YAML / Terraform / Configuration Guide)
- Provide the exact permission mapping (Resource Groups + Roles + User Groups) for two distinct demo personas across the 10 teams:
  - **Persona A (`Developer`):** Can view/execute pipelines in `Dev`/`QA` within their team scope, view `Prod` logs, but cannot execute or approve `Prod` deployments, modify concurrency settings, or edit OPA policies.
  - **Persona B (`SRE / Release Manager`):** Can approve `Prod` gates, trigger manual rollbacks, and override active Deployment Freeze Windows.

#### 7. Step-by-Step Live Demo Script & Failure Injection Guide
Provide a concise 15–20 minute walkthrough script explaining:
- **Demo Step 1 (Governance & OPA):** Trigger a pipeline with `:latest` or a concurrency limit above 5 on a non-`Dev` team; watch **OPA Policy** block it immediately.
- **Demo Step 2 (Multi-Team Queueing & Auto-Abort):** Fire 7 concurrent builds from a non-`Dev` team to show 5 running in parallel and 2 queued; then trigger a rapid second commit from the same developer and watch their first build **auto-abort** immediately.
- **Demo Step 3 (CI Scale, Security & RBAC):** Showcase ephemeral K8s build pods, secret masking in logs, namespace-scoped Delegate permissions, and switching from *Developer* to *Release Manager* to pass the Prod gate.
- **Demo Step 4 (Self-Healing CD):** Run a multi-cluster **Canary deployment**, inject synthetic HTTP 500 errors/latency, and showcase **Continuous Verification automated rollback**.

### Formatting & Constraints
- Use valid, up-to-date Harness YAML syntax (`pipeline:`, `stages:`, `spec:`, `execution:`, `steps:`, `trigger:`).
- Clearly mark placeholder values (e.g., `<YOUR_ORG_ID>`, `<YOUR_CONNECTOR_REF>`) so they are easy to find and replace.
- Keep comments clear and focused on explaining *why* each configuration matters for enterprise security, multi-tenancy, and scale.

---

## User decisions (2026-12-07)

- **Scope:** these changes go into the **golden pipeline**, at **account level**. The project-level pipeline is untouched.
- **PLAN ONLY. Do not trigger anything in Harness.** The user's Harness credits (HSUs) are limited; testing waits until the plan matures and the user asks. Verify locally for free (YAML parse, `opa test`, scripts against fake services, schema probes that are rejected). Entities may be created through the API only when the user asks to build.
- **Templates are a focus:** design and catalogue the templates (step, stage, pipeline) first.
- **Pipelines:** one for dev team A (Dev tier, 15 builds) and one for dev team B (Standard tier, 5 builds). If both constraints fit in one pipeline, prefer that; otherwise two. The user said "three pipelines" and listed two; the working reading is: the platform-owned golden pipeline plus team A plus team B (confirm with the user).
- **Per-user auto-abort** on consecutive runs applies to the team pipelines (follow the rest of the brief).
- **Demo personas:** there is only one human user. Create multiple **service accounts** to mimic developers and the release manager. (Service accounts authenticate with API tokens and cannot log in to the UI, so the demo drives each persona through the API; see `golden/PLAN.md`.)

## How it maps to this repo

One local minikube cluster and a free Harness plan, so every requirement is **live**, **custom-built** (live, but not a Harness feature), or **reference** (written, not runnable here). See `golden/PLAN.md` for the full matrix and the plan.

| Brief requirement | Status here |
|---|---|
| `payment-service`, 10 teams | Existing `demo-service`; 2 team pipelines stand for the 10 teams (same template, different tier) |
| Two prod clusters | Two namespaces on one cluster (live); real two-cluster files are reference |
| Concurrency tiers 15 / 5 with queue | Not a native pipeline setting: queue-slot gate (custom, live, needs verification) + native per-project concurrency (reference: paid plan and feature flags) |
| Per-user auto-abort | Native trigger auto-abort is per trigger, not per user: custom API step (live, needs verification) + native trigger YAML (reference) |
| OPA policies (4) | Rego tested locally (22 tests); platform enforcement needs a paid license; in-pipeline gate is the live stand-in |
| Continuous Verification | Not licensed; live custom verification gate + reference `Verify` YAML |
| RBAC personas | Service accounts + built-in roles + approver user group (live possible); custom roles and resource groups are reference |

## Verified facts about this account and Harness

- Free plan: **Concurrent active pipeline executions = 2** and not editable (Team default 200, Enterprise 500). Executions over the limit are **queued, not failed**. Limits are account-wide, not per pipeline. Source: Harness pipeline-settings docs.
- Per-project concurrency (and High/Low priority partitions) exist behind feature flags (`PIPE_PER_PROJECT_CONCURRENCY_OVERRIDES` etc.); the native way to give teams different caps if each team is a project.
- `Queue` step: key-based, **account-wide**, one holder at a time, lock held until the pipeline or stage completes. **Valid in Custom and Deployment stages, NOT in CI stages** (checked against this account's schema).
- Trigger `autoAbortPreviousExecutions` is per trigger (key at `source.spec.spec.spec`), not per user. `<+pipeline.triggeredBy.email>` is null for webhook triggers.
- Policy as Code: creating policies or policy sets returns 403 (needs Enterprise / DevOps Essentials / Essentials). CV/SRM not licensed. Resource groups may be unavailable on Free.
- Service accounts use `sat.` tokens; docs disagree on whether they may call the approval API.
- Free checks are always allowed (opa test, schema probes with an invalid step type, read-only GETs); runs and anything that consumes credits are not.
