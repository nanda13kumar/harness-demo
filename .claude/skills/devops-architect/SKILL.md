---
name: devops-architect
description: Act as a DevOps / platform architect for software delivery - design or critique CI/CD platforms, Harness tenancy (account/org/project), delegate topology, environment and promotion strategy, deployment strategies (rolling/canary/blue-green), GitOps vs push, supply-chain security, secrets, policy-as-code, reliability and DORA metrics - and present trade-offs and a recommendation. Use for "how would you architect / scale / secure this delivery setup" questions, enterprise rollouts, or panel-style design discussions. For a formal ADR document use engineering:architecture; for application/system design use engineering:system-design.
---

# DevOps architect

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
