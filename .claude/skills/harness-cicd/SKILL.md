---
name: harness-cicd
description: Write, change or review Harness (harness.io) NG YAML in this repo - pipelines, CI/CD stages, step templates, services, environments, infrastructure definitions and connectors under .harness/ - and the Harness Cloud / delegate wiring behind them. Use for any edit to .harness/, any new pipeline stage or step, or any question on Harness scopes, expressions, identifiers, Git Experience or approvals.
---

# Harness CI/CD (NG YAML)

## Before changing anything

1. Read the files you touch and the entities they reference (`connectorRef`, `templateRef`, `serviceRef`, `environmentRef`, infrastructure identifiers, `getValue` secrets). Harness fails at import or run time, not at commit time, so a broken reference only shows up later.
2. Check the **scope** of every entity (table below). The scope decides the reference prefix.
3. If you can't validate inside Harness (no API key or UI access), say so explicitly in your report. Local checks prove syntax, not Harness schema.

## Scope model used in this repo

| Entity | Scope | Identifier fields | Referenced as |
|---|---|---|---|
| Connectors, secrets, step templates, delegate | Org `demo` | `orgIdentifier: demo`, **no** `projectIdentifier` | `org.<id>`, `<+secrets.getValue("org.<id>")>` |
| Pipeline, service, environment, infrastructure | Project `harness_demo` | both identifiers | bare `<id>` |
| User groups, service account | Org `demo` | n/a (UI or Terraform) | `org.demo_tech_leads` |

Rules:
- A reference to a higher scope **must** carry the prefix (`org.` or `account.`). Same-scope references are bare. A connector at org scope refers to an org secret by its bare ID.
- Scope flows downward only: project → org → account. Never reference sideways (another project) or downward.
- Identifiers match `^[a-zA-Z_][0-9a-zA-Z_]*$`: **no hyphens**. Display names may contain hyphens (project name `harness-demo`, identifier `harness_demo`).

## Conventions

- **Runtime inputs:** `<+input>`, optionally `.default(x)` and `.allowedValues(a,b)`. Don't put commas inside `.default()` (for example a platform list). Pass such values from the caller instead.
- **Step templates:** every field the caller should set is `<+input>`. The caller supplies `templateInputs` that mirror the template's `spec` shape (`type` plus the same nesting). Secrets go in as `<+secrets.getValue("org.x")>` values, never as plain text.
- **Harness Cloud CI** (`runtime.type: Cloud`):
  - Run steps without `image` execute on the VM, which has Docker.
  - Connectors used by Cloud builds need `executeOnDelegate: false` ("connect through Harness Platform").
- **CD on Kubernetes:**
  - Manifests are Go-templated with `{{.Values.x}}`, and `values.yaml` may contain `<+...>` expressions.
  - Use `{{int .Values.n}}` for numbers.
  - The delegate can't create namespaces here, so manifests never include a `Namespace`.
- **Failure strategy:** CD stages use `StageRollback` on `AllErrors`, with `K8sRollingRollback` in `rollbackSteps`.
- **Approvals:** `HarnessApproval` with `approvers.userGroups` using the scoped ID, and `disallowPipelineExecutor: true` (separation of duties).
- **Selective runs:** keep `allowStageExecutions: true`; the rollback demo relies on it.
- **Git Experience:** pipelines and templates are imported from `main`. A change in Git only becomes live after it's pushed, and remote entities re-read the branch.

## Validation checklist (run before claiming done)

```bash
# 1. YAML parses (no python yaml module on this machine; ruby has it built in)
ruby -ryaml -e 'Dir.glob([".harness/**/*.yaml","k8s/values.yaml"]).each{|f| YAML.load_file(f)}; puts "ok"'
# 2. Scope consistency: every org-scoped ref has the prefix, identifiers are uniform
grep -rn "orgIdentifier\|projectIdentifier" .harness | sort
grep -rn "connectorRef\|templateRef\|getValue\|userGroups" -A1 .harness
# 3. No secrets or personal data (public repo)
grep -rniE "dckr_pat|ghp_|github_pat_[A-Za-z0-9]|HARNESS_DELEGATE_TOKEN: " --exclude-dir=.git . || echo clean
# 4. Render the k8s manifests and apply them while impersonating the delegate (see k8s-delegate-least-privilege)
```

Update `docs/SETUP.md` whenever an entity, identifier or connector field changes. It's the user's click-path.

## Unverified assumptions (confirm in Harness, then move them to lessons learned)

- An org-scoped delegate token registers the delegate at org scope. The manifest also sets `HARNESS_ORG_ID`.
- Org-level service accounts can be bound in a project's access control.
- The Execute Pipeline API path `/gateway/pipeline/api/pipeline/execute/<id>` with `branch=` for remote pipelines.

## Lessons learned

- 2026-12-01: The project ID is in the Harness URL (`/orgs/<org>/projects/<project>/`). Read it from there; don't assume one. An early version assumed `harness_demo` when the real one was `default_project`.
- 2026-12-01: An empty *Project Settings → Delegates* page doesn't mean "no delegate". Account- and org-level delegates appear only at their own scope.
