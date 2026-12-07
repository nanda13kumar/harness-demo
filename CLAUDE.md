# harness-demo: notes for Claude

- **Skills:** `.claude/skills/` holds project skills. Use the matching one before working in its area (Harness YAML, delegate/RBAC, images, access design, DevOps architecture, demo prep).
- **Continuous improvement:** at the end of every non-trivial task, follow `skill-upkeep`.
  - Add verified lessons to the relevant skill.
  - Correct guidance that turned out wrong.
  - Note the update in one line of the final report.
- **Public repo:** never commit secrets, tokens, the Harness account ID, or personal email addresses. Use placeholders.
- **Two pipelines, same app:**
  - `account-delegate-demo` lives in `default`/`default_project` and deploys through the account delegate `harness-delegate`.
  - `project-delegate-demo` lives in `Org_A`/`demo_java_build` and deploys through the project delegate `harness-demo-project-delegate`.
  - Shared connectors, secrets and templates are at account scope (`account.` prefix).
  - Free plan: custom roles are deferred (docs/RBAC.md).
- **Harness API access** is available through a personal access token in `~/.harness/token` (never print it); use `scripts/harness-api.sh` and `scripts/harness-exec.sh`. Anything not checked through the API or a run is still unverified, so say so.
- **Golden Pipeline brief:** see the `devops-architect` skill. Current working scope is the **account-level pipeline only** (`account-delegate-demo`); do not change the project pipeline unless asked.
- **Approval gates:** never approve a pipeline on the user's behalf; a waiting approval expires after 60 minutes.
- **Harness credits are limited: never trigger a pipeline run unless the user explicitly asks** (decided 2026-12-07). Plan, write and verify everything locally first (YAML parse, `opa test`, gate scripts against fake services, `kubectl auth can-i`, Docker builds). Creating or updating Harness entities (templates, services, environments) through the API is fine; `execute` calls are not. Record in the final report what is only locally verified.
