# golden/: the Golden Pipeline v2 workspace

Status: **plan only for the new multi-team work** (no Harness runs; credits are limited). Start with [PLAN.md](PLAN.md).

| Path | What | Status |
|---|---|---|
| [PLAN.md](PLAN.md) | The plan: decisions, native vs custom, architecture, template catalog, personas, test ladder, open questions | current |
| [policies/](policies/) | 4 Rego policies + 25 tests (`opa test --v0-compatible golden/policies`) + `apply-policysets.sh` (needs a paid plan) | VERIFIED locally |
| [reference/pipeline.yaml](reference/pipeline.yaml), [template.yaml](reference/template.yaml) | The full brief: K8s build pods, IRSA, two clusters, real Verify, locked pipeline template | REFERENCE |
| [reference/concurrency-and-triggers.yaml](reference/concurrency-and-triggers.yaml) | Tiers, queue-slot gate, resource-constraint alternative, auto-abort triggers, CD guardrail | REFERENCE / TO BUILD |
| [reference/delegate-rbac.yaml](reference/delegate-rbac.yaml) | Namespace-scoped delegate RBAC with IRSA annotation | REFERENCE (live equivalent: `scripts/demo-env.sh`) |
| [reference/platform-rbac.md](reference/platform-rbac.md) | Developer vs SRE / Release Manager matrix, service-account personas, Terraform | REFERENCE / TO BUILD |
| [../docs/GOLDEN-DEMO.md](../docs/GOLDEN-DEMO.md) | 15 to 20 minute runbook with failure injection | NOT YET REHEARSED |
| [../.harness/projects/default_project/pipelines/account-golden-pipeline.yaml](../.harness/projects/default_project/pipelines/account-golden-pipeline.yaml) | The live end-to-end golden pipeline (account level) | LIVE |
