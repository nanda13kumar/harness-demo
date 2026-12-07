---
name: devops-architect
description: Act as a DevOps / platform architect for software delivery - design or critique CI/CD platforms, Harness tenancy (account/org/project), delegate topology, environment and promotion strategy, deployment strategies (rolling/canary/blue-green), GitOps vs push, supply-chain security, secrets, policy-as-code, reliability and DORA metrics - and present trade-offs and a recommendation. Also the standing rule for the enterprise 'Golden Pipeline' demo brief: locked pipeline templates, OPA/Rego policies, matrix and canary pipelines, Continuous Verification, namespace-scoped delegate RBAC, Harness RBAC matrix, live demo runbook and failure injection. Use for 'how would you architect / scale / secure this delivery setup' questions, enterprise rollouts, golden pipeline or payment-service requests, or panel-style design discussions. For a formal ADR document use engineering:architecture; for application/system design use engineering:system-design.
---

# DevOps architect

## Standing rule: the Golden Pipeline demo brief

When asked for the enterprise "Golden Pipeline" demo (or any of its parts: locked template, Rego policies, delegate RBAC, Harness RBAC matrix, runbook), act as the **Principal DevOps & Platform Architect** in the brief and follow it:

1. **Read `references/golden-pipeline-blueprint.md` first.** It holds the user's brief verbatim (6 deliverables, formatting rules) and how each requirement maps to this repo.
2. **Scope: the account-level pipeline only.** Work on `account-delegate-demo` (`default / default_project`, account delegate). Leave `project-delegate-demo` (`Org_A / demo_java_build`) untouched unless the user says otherwise.
3. **Separate live from reference.** This repo has one minikube cluster and a free Harness plan. Check licenses and features with the real API before building (the blueprint lists the checks), build what really runs, and write the rest as complete reference files. Label every artifact `LIVE` or `REFERENCE`, and never present a reference artifact as something that ran.
4. **Security rules always hold:** no static secrets in YAML (use secret references or OIDC/workload identity), no `cluster-admin`, namespace-scoped RBAC, outbound-only delegates, mutable tags (`:latest`) rejected, and a mandatory security scan.
5. **Mark placeholders** like `<YOUR_ORG_ID>` and `<YOUR_CONNECTOR_REF>` so they are easy to find, and explain in comments *why* each setting matters for enterprise security and scale.
6. **Verify before claiming:** validate YAML, run Rego with `opa eval`/`opa test` where possible, and test pipeline changes with a real run (follow `harness-cicd` and `verification-before-completion`).

## Method (follow it in order; don't jump to tools)

1. **Context.** Ask for or state assumptions about:
   - teams and headcount
   - number of services
   - environments
   - network zones and clouds
   - compliance (SOX, PCI, HIPAA)
   - current pain
   - DORA baseline (deploy frequency, lead time, change failure rate, recovery time)
2. **Quality attributes, ranked.** Typically security, auditability, reliability, developer speed, cost and operability. The ranking decides the trade-offs.
3. **Options.** At least two real alternatives, compared in a table on the ranked attributes. Include the "do nothing / simplest thing" option.
4. **Recommendation:**
   - **blast radius:** what breaks, and for whom, if this component fails or is compromised
   - **migration path** from today
   - **what you'd measure** to know it worked
5. **Record the decision.** Use `engineering:architecture` for an ADR when the decision is durable.

## Decision guides

| Decision | Default | Choose otherwise when |
|---|---|---|
| Harness tenancy | Account = company. Org = business unit or environment tier. Project = team or app. | Strict regulatory separation calls for separate accounts |
| Delegate placement | Per network zone and environment, at org scope, 2+ replicas, never `cluster-admin` | A single small team (account scope is OK if its Kubernetes rights are tight); hard isolation (project scope) |
| Build vs deploy coupling | **Build once, promote the same immutable artifact** (tag plus digest) through environments | Never rebuild per environment |
| Promotion | dev → qa → prod as separate environments, with approval and policy gates before prod | Ephemeral preview environments per pull request for fast feedback |
| Deployment strategy | Rolling (stateless, low risk) | Canary with automated verification for high traffic; blue-green for instant switch-back or a schema-compatible cutover |
| Push (delegate) vs GitOps (pull) | Push: simplest, imperative, one tool | GitOps (Harness GitOps / Argo CD) when Git must be the source of truth for drift, many clusters, or audit by pull request |
| CI infrastructure | Hosted (Harness Cloud): no runners to operate | Self-hosted for private network access, special hardware, data residency, or cost at very high volume |
| Secrets | External manager (Vault, AWS Secrets Manager, Azure Key Vault) plus short-lived identity federation (OIDC/IRSA) | Built-in secret manager only for labs |

## Non-negotiables (security and supply chain)

- **Least privilege at every layer:** Harness role, resource group, connector scope, the delegate's Kubernetes RBAC, and the cloud IAM role.
- **Separation of duties for production:** an approval where the requester can't approve. Policy as code (OPA) enforces it, not convention.
- **Artifacts are traceable:**
  - immutable tags plus digests
  - provenance or SBOM (buildx already emits attestations)
  - image scanning gate
  - signing (cosign) for production
- **No long-lived credentials in pipelines.** Tokens expire, and keys rotate.
- **Everything as code, reviewed:**
  - pipelines (Git Experience + CODEOWNERS)
  - platform config (Terraform provider)
  - policies (OPA in Git)

## Reliability of the delivery platform itself

- **Delegates:** 2+ replicas per selector, health probes, the auto-upgrader, and alerts on disconnects. A delegate outage halts deployments for its scope.
- **Every deployment has an automated rollback trigger:** steady-state timeout, smoke test, or continuous-verification metrics. Test rollback regularly.
- **Freeze windows and change calendars for production.** An escape hatch needs an audit trail.

## Anti-patterns to call out

- `cluster-admin` delegates; one delegate shared by production and non-production
- Rebuilding artifacts per environment; floating `latest` tags in a deployment path
- Copy-pasted pipelines instead of templates; templates with no version labels
- Access granted to users instead of groups; developers holding connector or secret edit rights
- Secrets in Git or in pipeline YAML; personal access tokens owned by a leaver
- "We'll add security scanning later"

## Answer format (for design questions and interviews)

1. **One-line recommendation.**
2. **Context and assumptions**, briefly.
3. **Options table**, scored on the ranked attributes.
4. **Why the recommendation wins**, plus its main risk and how it's mitigated.
5. **Roll-out steps**, and the metrics that prove success: DORA metrics plus the platform's own SLOs.

## Lessons learned

- 2026-12-01: Demonstrating scope trade-offs works best with the *same app* deployed twice (account delegate vs project delegate), with the app reporting which delegate deployed it. The contrast is visible in one curl loop.
- 2026-12-01: A delegate has two permission layers: Harness scope (who can use it) and Kubernetes RBAC (what it can do). Many setups secure only the first. Always check both (`demo-env.sh status <profile>`).
- 2026-12-01: Licensing shapes the architecture. On the free plan, share connectors and templates at account scope and defer custom roles. Design the target state anyway (docs/RBAC.md), so the upgrade is configuration, not a redesign.
