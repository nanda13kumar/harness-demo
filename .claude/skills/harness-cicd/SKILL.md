---
name: harness-cicd
description: Write, change or review Harness (harness.io) NG YAML in this repo - pipelines, CI/CD stages, step templates, services, environments, infrastructure definitions and connectors under .harness/ - and the Harness Cloud / delegate wiring behind them. Use for any edit to .harness/, any new pipeline stage or step, or any question on Harness scopes, expressions, identifiers, Git Experience or approvals.
---

# Harness CI/CD (NG YAML)

## Before changing anything

1. Read the files you touch and the entities they reference (`connectorRef`, `templateRef`, `serviceRef`, `environmentRef`, infrastructure identifiers, `getValue` secrets). Harness fails at import or run time, not at commit time, so a broken reference only shows up later.
2. Check the **scope** of every entity (table below). The scope decides the reference prefix.
3. If you can't validate inside Harness (no API key or UI access), say so explicitly in your report. Local checks prove syntax, not Harness schema.

## Scope model used in this repo (free plan, two pipelines)

| Entity | Scope | File location | Identifier fields | Referenced as |
|---|---|---|---|---|
| GitHub and Docker Hub connectors, secrets, step templates, k8s connector to the account delegate | Account | `.harness/account/` | **neither** org nor project | `account.<id>`, `<+secrets.getValue("account.<id>")>` |
| `account-delegate-demo` pipeline, service, env, infra | `default` / `default_project` | `.harness/projects/default_project/` | both | bare `<id>` |
| `project-delegate-demo` pipeline, service, env, infra, k8s connector to the project delegate | `Org_A` / `demo_java_build` | `.harness/projects/demo_java_build/` | both | bare `<id>` |

- **The two pipelines are generated from one definition.** They differ only in app name, delegate variables, k8s connector and the Approval stage.
- When editing, change both, or better, regenerate both from one script, so they can't drift.
- Account-level files have no org or project identifiers.

Rules:
- A reference to a higher scope **must** carry the prefix (`org.` or `account.`). Same-scope references are bare. A connector at org scope refers to an org secret by its bare ID.
- Scope flows downward only: project → org → account. Never reference sideways (another project) or downward.
- Identifiers match `^[a-zA-Z_][0-9a-zA-Z_]*$`: **no hyphens**. Display names may contain hyphens (project name `demo-java-build`, identifier `demo_java_build`).

## Conventions

- **Fixed pipeline variables (not `<+input>`) carry per-pipeline identity:** `app_name`, `delegate_scope`, `delegate_name`.
  - The shared `k8s/values.yaml` reads them, so one manifest set serves both pipelines.
  - Image tags are `<app_name>-<sequenceId>-<os>`. `sequenceId` restarts at 1 in every pipeline, so tags would collide in a shared repository without the prefix.
  - Don't push floating tags (`latest-*`) from shared templates; parallel pipelines overwrite each other's.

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
- **Approvals:** `HarnessApproval` with `approvers.userGroups` using the scoped ID.
  - With real users: a tech-lead group, and `disallowPipelineExecutor: true` (separation of duties).
  - On the free plan with a single user: `_project_all_users` and `false`. Comment it as temporary.
- **Selective runs:** keep `allowStageExecutions: true`; the rollback demo relies on it.
- **Git Experience:** pipelines and templates are imported from `main`. A change in Git only becomes live after it's pushed, and remote entities re-read the branch.

## Validation checklist (run before claiming done)

```bash
# 1. YAML parses (no python yaml module on this machine; ruby has it built in)
ruby -ryaml -e 'Dir.glob([".harness/**/*.yaml","k8s/values.yaml"]).each{|f| YAML.load_file(f)}; puts "ok"'
# 2. Structure and scope: stage order, fixed vars, no identifiers in account files, ref prefixes
ruby -ryaml -e 'Dir.glob(".harness/projects/*/pipelines/*.yaml").each{|f| p=YAML.load_file(f)["pipeline"]; puts f, p["stages"].map{|s| s["stage"]["identifier"]}.join(" -> ")}'
ruby -ryaml -e 'Dir.glob(".harness/account/**/*.yaml").each{|f| y=YAML.load_file(f); k=y.keys[0]; abort f if y[k]["orgIdentifier"]||y[k]["projectIdentifier"]}; puts "account ok"'
grep -rhoE "(connectorRef|templateRef): \S+|getValue\(\"[^\"]+\"\)" .harness | sort | uniq -c
# 3. No secrets or personal data (public repo)
grep -rniE "dckr_pat|ghp_|github_pat_[A-Za-z0-9]|HARNESS_DELEGATE_TOKEN: " --exclude-dir=.git . || echo clean
# 4. Render the k8s manifests and apply them while impersonating the delegate (see k8s-delegate-least-privilege)
```

Update `docs/SETUP.md` whenever an entity, identifier or connector field changes. It's the user's click-path.

## Harness REST API (verified 2026-12-01 with a personal access token)

The token is in `~/.harness/token` (mode 600, never echoed). Account ID = second dot-separated field of the token. Header: `x-api-key`.

| Action | Call |
|---|---|
| Who am I | `GET /ng/api/user/currentUser?accountIdentifier=` |
| List or test connectors | `GET /ng/api/connectors?accountIdentifier=[&orgIdentifier=&projectIdentifier=]`; `POST /ng/api/connectors/testConnection/<id>?…` |
| Create connector | `POST /ng/api/connectors?…`, JSON body (YAML converted to JSON) |
| Create step template | `POST /template/api/templates?accountIdentifier=&isNewTemplate=true&storeType=INLINE`, body = template YAML (`Content-Type: application/yaml`) |
| Environment / infrastructure / service | `POST /ng/api/environmentsV2` / `infrastructures` / `servicesV2`. JSON with `identifier`, `name`, `orgIdentifier`, `projectIdentifier`, the full `yaml` as a string, plus `type` (env), or `environmentRef`, `type`, `deploymentType` (infra) |
| Import pipeline from Git | `POST /pipeline/api/pipelines/import?…&connectorRef=&repoName=&branch=&filePath=&isHarnessCodeRepo=false&pipelineIdentifier=`, JSON `{pipelineName, pipelineDescription}` |
| Create pipeline inline (good for schema probes) | `POST /pipeline/api/pipelines/v2?…&storeType=INLINE`, YAML body. Schema errors list the allowed enum values |
| Run pipeline | `POST /pipeline/api/pipeline/execute/<id>?…&moduleType=cd&branch=main`, YAML runtime-input body |
| Run status | `GET /pipeline/api/pipelines/execution/v2/<planExecutionId>?…`; `data.pipelineExecutionSummary.status` and `layoutNodeMap[*].status` |

The Git import's error only says "could not be parsed" for a bad step. Re-submit the same YAML inline to get the real schema error.

## Unverified assumptions (confirm in Harness, then move them to lessons learned)

- An org-scoped delegate token registers the delegate at org scope. The manifest also sets `HARNESS_ORG_ID`.
- Org-level service accounts can be bound in a project's access control.

## Lessons learned

- 2026-12-07: **Concurrency in Harness (docs + this account).** There is no per-pipeline concurrency setting. "Concurrent active pipeline executions" is account-wide (Free = 2 and fixed; Team 200; Enterprise 500) and executions over it are queued, not failed. Native per-team caps = **per-project concurrency** (feature flags, paid plan). `Queue` steps serialize by key (one holder, account-wide, lock until pipeline/stage end) and are **valid in Custom and Deployment stages but NOT in CI stages** (verified by an invalid-step probe). A "slot gate" (`key = <pipeline>-slot-<seq mod cap>`) in a Custom stage approximates a cap; it has head-of-line blocking and holds the slot for the whole pipeline when scope is Pipeline.
- 2026-12-07: **Auto-abort.** Trigger `autoAbortPreviousExecutions` is per trigger (same trigger/branch/PR), not per user, and `<+pipeline.triggeredBy.email>` is null for webhook triggers. Per-user abort needs a custom step (list executions, same actor, older, still in Admission/CI, then `PUT /pipeline/api/pipeline/execute/interrupt/<id>?interruptType=AbortAll`). Never abort when the actor is unknown.
- 2026-12-07: **Governance holes found by review, not by tests:** `allowStageExecutions: true` lets a user run only the Production stage and skip scan and approval; a stage-level `when` on the CI stage skips the scan even if the scan step has none. Policies must deny both. Always ask "what is the cheapest way to bypass this check?" and add a test for it.
- 2026-12-07: Service accounts have no UI login (API tokens only), so a multi-persona demo is driven through the API. Docs disagree on whether a service account token may call the approval API; keep a UI-approval fallback.
- 2026-12-07: Free ways to test without spending credits: schema probes with an invalid step type (rejected, nothing created; the error lists valid step types per stage type), `opa test`, extracting template scripts and running them against fake services, read-only GETs. A *valid* probe creates an object and must be deleted.

- 2026-12-07: **Pipeline runs cost Harness credits (HSUs); the user stopped further triggers.** Never call `scripts/harness-exec.sh run` (or the `execute` API) without an explicit request. Before asking for a run, exhaust free checks: `ruby -ryaml` parse, `opa test --v0-compatible`, extract template scripts and run them locally with Docker (fake services, `--user` flags to mimic the VM), `kubectl auth can-i --as`, and the import/validation API (an import validates the schema without running). Batch what is left into ONE planned test run with a checklist of what it must prove.

- 2026-12-07: **`fail_on_severity` is a lowercase enum** (`critical|high|medium|low|none`); `CRITICAL` is rejected when the run starts (not at import). Run-start validation catches schema errors that import does not, so a failed `execute` call returns the schema message in the response body.
- 2026-12-07: **Policy as Code needs a paid license to CREATE policies or policy sets** (HTTP 403 "requires an Enterprise, DevOps Essentials or Essentials license"), even though `GET /pm/api/v1/policies` returns built-in examples. Test Rego locally with `docker run openpolicyagent/opa:latest test --v0-compatible` (Harness uses the classic `deny[msg] { }` syntax; the latest OPA defaults to the `if`/`contains` syntax). A real-OPA stand-in gate step (`opa_governance_gate`) enforces the same files inside the pipeline.

- 2026-12-07: **A waiting Approval step expires after 60 minutes** even with `timeout: 1d` (two runs ended `Expired` at 3,602 s; nothing deployed, no cleanup needed). Only start an approval-gated run when someone can click Approve right away; the run is cheap to repeat but each attempt costs a full Harness Cloud build. The user chose to keep the gate (not to add a skip switch). Agents must not approve on the user's behalf: that is the control the stage exists for.
- 2026-12-06: **Where a failed Kubernetes deploy step explains itself:** its log is empty under the plain key, but the graph node's `failureInfo.message` / `responseMessages` (and `unitProgresses`, e.g. `Fetch Files=FAILURE`) carry the real reason. `scripts/harness-exec.sh` prints step logs; read `failureInfo` for deploy steps. A message like `Delegate(s) don't have selectors […]` means the delegate was not active at that moment (restarting or starved), not that the selector is wrong.
- 2026-12-06: Moving a pipeline to a new org/project: rename `.harness/projects/<project>/`, change `orgIdentifier`/`projectIdentifier` in every entity, then create connector, environment, infrastructure, service and import the pipeline in the new scope. Account-level connectors and templates (`account.` prefix) need no change.
- 2026-12-06: Helper pitfalls in `scripts/harness-api.sh`: never name a local variable `path` (zsh ties it to `$PATH`); `hjson 'expr' arg` exposes extra arguments as `ARGV[1..]`, because `ARGV[0]` is the expression.
- 2026-12-02: **Security scanning with the built-in STO steps** (free STO license active here; `AquaTrivy`, `Snyk`, `Sonarqube`, `Mend`, `Grype`, `Semgrep`, `OsvScanner`, `Gitleaks`… are valid step types in a CI stage; list them by submitting an invalid type to `POST /pipeline/api/pipelines/v2` and reading the enum in the error).
  - Trivy step that works: `type: AquaTrivy`, `spec: {mode: orchestration, config: default, target: {type: container, detection: manual, name: <image>, variant: <tag>}, advanced: {log: {level: info}, fail_on_severity: critical}, privileged: true, image: {type: docker_v2, name: <image>, tag: <tag>}}`.
  - No account is needed for Trivy. The step log shows only totals; individual CVEs are in the Security Tests tab, or re-run `aquasec/trivy image --severity CRITICAL <image>` locally.
  - `fail_on_severity` failed the stage with a clear message, and Deploy was skipped.
  - **Exceptions in Git:** the step's `advanced.args.cli: "--ignorefile /harness/.trivyignore"` is honored (the repo is mounted at `/harness`). Trivy's `.trivyignore` supports `CVE-… exp:YYYY-MM-DD`, so an exception expires and the gate fails again. Verified locally (exit 1 without, 0 with, 1 once expired) and in run 9. Excepted findings do not appear in the Security Tests tab.
  - Cost: both scans in parallel took about 73 s; make them skippable (`security_scan` input) for quick iterations.
- 2026-12-02: **A schema probe that is valid creates a real object.** An inline probe pipeline was accepted (HTTP 200) and had to be deleted (`DELETE /pipeline/api/pipelines/<id>`). To probe without side effects, use an invalid step type, which is rejected with the enum list.
- 2026-12-02: Creating a new version of an existing template: `POST /template/api/templates?…&isNewTemplate=false&storeType=INLINE` with the new `versionLabel`. Old versions stay available.
- 2026-12-02: Steps inside a `parallel:` group show up as separate nodes in the execution graph; per-step seconds are `(endTs-startTs)/1000`.
- 2026-12-01: **Harness CI Run steps see pipeline variables as environment variables** (`app_name` was set during `mvn test`). Spring Boot binds an env var `app_name` onto the property `app.name`, so an "outside Harness" test failed only in CI. Tests must pin the properties they assume (`@SpringBootTest(properties=…)` outranks env vars). Reproduce locally with `docker run -e app_name=… maven:… mvn test`.
- 2026-12-01: Step logs come from `GET /gateway/log-service/blob?accountID=<acc>&key=<url-encoded logBaseKey>` (same `x-api-key`). **Shell Script steps** log under `<logBaseKey>-commandUnit:Execute`; the bare key returns nothing (verified 2026-12-02). Step outputs are in the graph node's `outcomes.output.outputVariables`. Each line is JSON with an `out` field. Get the `logBaseKey` from `execution/v2/<id>?stageNodeId=<stage nodeUuid>&renderFullBottomGraph=true` → `executionGraph.nodeMap`.
- 2026-12-01: The Kubernetes rolling step type is **`K8sRollingDeploy`** (rollback: `K8sRollingRollback`), not `K8sRollingDeployment`. A local YAML parse can't catch enum mistakes; only Harness schema validation does.
- 2026-12-01: A GitHub connector of type Account whose URL is `https://github.com/` (not `…/<owner>`) needs `repoName: <owner>/<repo>` everywhere: codebase, manifest store, import.
- 2026-12-01: Use the identifiers the user actually created (`account.Github`, `account.nanda13kumar_dockerhub`, secret `account.harness_demo_account_dockerhub`). List them through the API rather than assuming them from the docs.
- 2026-12-01: A connector's stored status can be stale (it showed FAILURE while a fresh test passed). Re-test before debugging.
- 2026-12-01: The project ID is in the Harness URL (`/orgs/<org>/projects/<project>/`). Read it from there; don't assume one. An early version assumed `harness_demo` when the real one was `default_project`.
- 2026-12-01: An empty *Project Settings → Delegates* page doesn't mean "no delegate". Account- and org-level delegates appear only at their own scope.
- 2026-12-01: On the free plan, put shared connectors, secrets and templates at **account** scope so pipelines in different orgs can reuse them. Custom roles and resource groups (docs/RBAC.md) wait for a paid tier.
- 2026-12-01: Restructuring the YAML: generate the per-pipeline files from one Python definition, then verify the stage order and reference counts with the ruby and grep checks. That caught nothing wrong, but it makes drift impossible to miss.

- 2026-12-07: On the Free CI plan (checked: edition FREE), docs say Kubernetes build infrastructure needs a paid plan; the self-hosted option is the local Docker runner (`runtime: Docker`, `scripts/local-runner.sh`). Not yet proven with a run.
- 2026-12-07: Rate cards: Free plan 1,000 HSU/month; 60 per repo built, 1 per deployment event, 1 per STO scan; builds on own infrastructure carry no compute charge. `kubectl set env` for RUNNER_URL rolls the delegate (old pod stays until the new one is Ready, about 4 min).
- 2026-12-07: Local runner run failed at Initialize with "Delegate(s) don't have selectors [macos-arm64]": for `platform: MacOS/Arm64` + `runtime: Docker` the delegate needs `DELEGATE_TAGS=macos-arm64` (set by `scripts/local-runner.sh start`).
- 2026-12-07: On the local runner the workspace is `/tmp/harness-<id>`, not `/harness`. Pass files to container steps through a stage `sharedPaths` entry under /tmp (`/tmp/scan-config/.trivyignore`). On the local runner `sharedPaths` are HOST folders, not Docker volumes; a root-level path fails Initialize with "read-only file system". Trivy's report for the CentOS Stream image lists only the jar, so its OS packages appear not to be scanned.
- 2026-12-10: Template-driven flow (docs/CICD-FLOW.md). A pipeline-template instance can be validated for free: create it INLINE (`POST /pipeline/api/pipelines/v2`), call `POST /pipeline/api/inputSets/template` for the remaining runtime inputs and `GET /pipeline/api/pipelines/<id>?getTemplatesResolvedPipeline=true` for the fully expanded YAML, then delete it. Webhook triggers: PR action enum is `Open, Reopen, Synchronize` (not Sync); a PAT without `admin:repo_hook` leaves the webhook unregistered (the trigger still saves). macOS ships bash 3.2 and Ruby 2.6: no `mapfile`, no endless `def`.
