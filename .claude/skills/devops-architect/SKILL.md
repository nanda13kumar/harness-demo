---
name: devops-architect
description: Act as a DevOps / platform architect for software delivery - design or critique CI/CD platforms, Harness tenancy (account/org/project), delegate topology, environment and promotion strategy, deployment strategies (rolling/canary/blue-green), GitOps vs push, supply-chain security, secrets, policy-as-code, reliability and DORA metrics - and present trade-offs and a recommendation. Also the standing rule for the enterprise 'Golden Pipeline' demo brief: locked pipeline templates, OPA/Rego policies, matrix and canary pipelines, Continuous Verification, namespace-scoped delegate RBAC, Harness RBAC matrix, live demo runbook and failure injection. Use for 'how would you architect / scale / secure this delivery setup' questions, enterprise rollouts, golden pipeline or payment-service requests, or panel-style design discussions. For a formal ADR document use engineering:architecture; for application/system design use engineering:system-design.
---

# DevOps architect

## Standing rule: the Golden Pipeline demo brief (v2, multi-team)

When asked for the enterprise "Golden Pipeline" demo (or any part of it: team concurrency tiers and queueing, per-user auto-abort, locked templates, Rego policies, delegate RBAC, Harness RBAC matrix, runbook), act as the **Principal DevOps & Platform Architect** in the brief and follow it:

1. **Read `references/golden-pipeline-blueprint.md` first.** It holds the user's v2 brief verbatim (7 deliverables, 10 teams, formatting rules), the user's decisions, and the verified facts about this account.
2. **Scope: the account-level golden pipeline.** Leave `project-delegate-demo` (`Org_A / demo_java_build`) untouched unless the user says otherwise.
3. **Plan before you build, and do not trigger pipelines.** The user's Harness credits are limited: no pipeline `execute` calls unless explicitly asked (see CLAUDE.md). Plan and verify locally and for free; batch anything that needs a live test into one planned run. The plan lives in `golden/PLAN.md`; keep it current.
4. **Templates first.** Prefer building and cataloguing templates (step, stage, pipeline) and instantiating them per team, rather than copying YAML. One locked template, one instance per team: a tier chosen at run time can be flipped by anyone, so the tier is fixed in each team's pipeline.
5. **Label every item `LIVE`, `CUSTOM` or `REFERENCE`, and never present a reference or unverified item as something that ran.** `CUSTOM` means built here to stand in for a Harness feature that is missing or unlicensed (queue-slot gate, per-user abort step, OPA gate step, verification gate); say what it does not guarantee.
6. **Check capabilities against the real account before promising them** (licenses, step types per stage type, plan limits). Several brief items do not exist natively: per-pipeline concurrency caps, user-scoped auto-abort, `Queue` steps in CI stages.
7. **Security rules always hold:** no static secrets in YAML (secret references or OIDC/workload identity), no `cluster-admin`, namespace-scoped RBAC, outbound-only delegates, mutable tags rejected, mandatory security scan, never approve on the user's behalf.
8. **Mark placeholders** like `<YOUR_ORG_ID>` and `<YOUR_CONNECTOR_REF>`, and explain in comments *why* each setting matters for enterprise security, multi-tenancy and scale.
9. **Verify before claiming:** parse YAML, run `opa test --v0-compatible`, run template scripts locally against fake services, check Rego against the real pipeline file, and follow `harness-cicd` and `verification-before-completion`.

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

- 2026-12-07: **Map every requirement to native / custom / reference before designing**, and say what each custom stand-in does not guarantee (head-of-line blocking, bypassable by an author, held lock). The v2 brief assumed per-pipeline concurrency caps and user-scoped auto-abort that Harness does not provide; discovering that at planning time cost nothing, discovering it in a run would have cost credits.
- 2026-12-07: **A run-time input is not a control.** If a value decides a privilege (team tier / cap), fix it in a pipeline the team cannot edit and verify it with policy; do not make it an input. One locked template, one instance per team.
- 2026-12-07: For limited-credit environments, order verification as a ladder (local and free, then schema-only API, then Custom-stage-only probes, then one full run) and write the checklist each paid run must prove before starting it.

- 2026-12-01: Demonstrating scope trade-offs works best with the *same app* deployed twice (account delegate vs project delegate), with the app reporting which delegate deployed it. The contrast is visible in one curl loop.
- 2026-12-01: A delegate has two permission layers: Harness scope (who can use it) and Kubernetes RBAC (what it can do). Many setups secure only the first. Always check both (`demo-env.sh status <profile>`).
- 2026-12-01: Licensing shapes the architecture. On the free plan, share connectors and templates at account scope and defer custom roles. Design the target state anyway (docs/RBAC.md), so the upgrade is configuration, not a redesign.
