# Golden Pipeline v2: plan (multi-team, concurrency tiers, auto-abort)

**Status: PLAN ONLY.** Nothing in this document has been triggered in Harness, and nothing will be until you say the plan is mature (your Harness credits are limited). Items below are labeled:

| Label | Meaning |
|---|---|
| **LIVE** | Exists and has already run on this account |
| **CUSTOM** | Built by us to stand in for a Harness feature that is missing or unlicensed. Says what it does *not* guarantee |
| **REFERENCE** | Complete file, but cannot run here (license, second cluster, ...) |
| **TO BUILD** | Designed here, not yet written |
| **VERIFIED locally** | Checked for free (YAML parse, `opa test`, scripts against fake services) |

The brief itself is in `.claude/skills/devops-architect/references/golden-pipeline-blueprint.md`.

---

## 1. Decisions and how I read your request

| You said | My reading | Needs your confirmation? |
|---|---|---|
| "Three pipelines. One for team A, one for team B" | **Three pipelines**: the existing end-to-end `account-golden-pipeline` (platform reference), plus `team-a-payment-service` and `team-b-payment-service`, both **instances of one locked pipeline template** | **Yes**: you listed two but said three |
| "If possible, both constraints in a single pipeline" | **Possible technically, not safe.** A tier chosen at run time can be flipped by whoever clicks Run, so a team could pick "Dev" and take 15 slots. The secure form is **one template, one pipeline per team**, with the tier fixed in each pipeline and checked by OPA policy 4 | No (this is the recommendation) |
| "Focus on how to create more templates" | A template catalog in section 4, built bottom-up: step templates, stage templates, one pipeline template | No |
| "Login as service accounts" | **Not possible in the UI**: service accounts authenticate with API tokens only. The demo drives each persona through the API (section 6) | No (correction) |
| "Don't trigger anything" | Honored. Plan and free local checks only | No |

---

## 2. What is native, what is custom (verified against this account and the Harness docs)

| Brief requirement | Native in Harness? | Our design | Label |
|---|---|---|---|
| Tiered concurrency 15 / 5 | **No per-pipeline cap.** Concurrency is an account-wide setting (**Free = 2, fixed**; Team 200; Enterprise 500). Per-project caps exist behind feature flags | Queue-slot gate (section 3.1) + native per-project concurrency as the production answer | CUSTOM + REFERENCE |
| Excess builds wait instead of failing | Yes: executions over the account limit are queued, not failed | Same; the slot gate also queues | LIVE (account level) |
| Per-user auto-abort | **No.** Trigger auto-abort is per trigger (same branch/PR), not per user. `<+pipeline.triggeredBy.email>` is **null for webhook triggers** | Custom abort step using the Harness API (section 3.2) + native trigger YAML as a first layer | CUSTOM + REFERENCE |
| Don't abort in-flight CD | Not stated by the docs | The abort step skips any run whose CD stage has started (section 3.2) | CUSTOM |
| `Queue` step | Yes, but **not valid in CI stages** (checked), valid in Custom / Deployment | Put it in a Custom "admission" stage in front of CI | LIVE-capable |
| 4 OPA policies | Rego yes; **platform enforcement needs a paid license** (HTTP 403) | 25 tests pass locally; in-pipeline gate step is the stand-in; `apply-policysets.sh` is ready for when licensed | VERIFIED locally + CUSTOM |
| Continuous Verification | Needs the SRM module (not licensed) | Custom verification gate (live) + reference `Verify` YAML | CUSTOM + REFERENCE |
| K8s build pods, two real clusters, IRSA | Needs cloud clusters | Reference files; live uses Harness Cloud and two namespaces | REFERENCE |
| Custom roles / resource groups | Free plan: resource groups likely unavailable; custom roles unclear | Built-in roles + approver group + project boundaries (section 6) | verify at test time |

Facts and sources are listed at the end of the blueprint file. The most important consequence: **on the Free plan the account limit of 2 concurrent executions caps everything**, so a real "5 running + 2 queued" demo needs a Team plan. Section 7 shows how to demo the *mechanism* honestly on Free.

---

## 3. Architecture

### 3.1 Concurrency tiers and the waiting queue (CUSTOM, plus the native production answer)

**Native, for production (REFERENCE):** make each team a Harness **project** and use **per-project concurrency** (Team/Enterprise plan; feature flags `PIPE_PER_PROJECT_CONCURRENCY_OVERRIDES` and `PIPE_PROJECT_LEVEL_EXECUTION_CONCURRENCY`; enabled through Harness Support). Set the default to 5 and override Dev-tier projects to 15. Harness queues the rest. This is the supported, work-conserving answer; no custom code.

**Custom, for this account:** a *slot gate* in the first (Custom) stage of every team pipeline.

```
slot = pipeline.sequenceId  mod  concurrency_cap          (cap = 15 for Dev, 5 for Standard)
Queue step key = <pipeline identifier>-slot-<slot>        scope = Pipeline
```

Each key admits one execution at a time, so `cap` keys give at most `cap` concurrent executions per pipeline; executions that land on a busy slot **wait in that slot's FIFO queue** and start when it frees.

Example, Standard tier (cap 5), builds #1 to #7: #1 to #5 take slots 1 to 5 and run; #6 waits behind #1; #7 waits behind #2. That is exactly the "5 running, 2 queued" shape of the brief.

What it does **not** guarantee (state this in the demo):
- **Head-of-line blocking:** if #3 finishes early, #6 still waits for #1 even though slot 3 is free. Per-project concurrency does not have this problem.
- **Lock held for the whole pipeline** (scope `Pipeline`): the slot stays taken while the run waits for the staging approval (up to 60 minutes). Production answer: split CI and CD into two pipelines (see 3.3).
- **Unverified on this account:** the `%` arithmetic inside an expression, the maximum queue length, and the behavior of an aborted run holding a slot. These are the first things the cheap probe in section 7 tests.
- Because `Queue` can't live in a CI stage, the gate sits in a **Custom stage**, which also means waiting costs **no build VM**.

**Alternative the brief mentions: stage-level Resource Constraint with dynamic keys (`<+pipeline.tags.team_tier>`).** Resource constraints in Harness protect a *service + infrastructure* pair for deployments; they are not a general counting semaphore and are not available for CI stages. Documented in the reference file, not recommended.

### 3.2 User-scoped auto-abort (CUSTOM, with a native first layer)

Layer 1, **native**: a Git webhook trigger with `autoAbortPreviousExecutions: true` (PR / push). Scope: executions started by the *same trigger*, not the same user. Good for "new commit to the same branch replaces the old build". REFERENCE until the trigger is created (a trigger fires a run on every push, which costs credits, so it stays disabled until test time).

Layer 2, **custom**, for the brief's per-user rule: the first step of the Custom admission stage (a script on the delegate, so it costs no CI minutes):

1. List this pipeline's running/queued executions through the Harness API.
2. Keep only executions by **the same actor** as this run (see the identity note below) and **older than this one**.
3. **CD guardrail:** skip any execution whose Staging or Production stage has started or is waiting for approval. Only runs still in Admission or CI are eligible.
4. Abort the eligible ones (`PUT /pipeline/api/pipeline/execute/interrupt/<id>?interruptType=AbortAll`).
5. **Fail-safe:** if the actor cannot be determined, abort nothing.

Identity note: `<+pipeline.triggeredBy.email>` is **null for webhook triggers**, so the step compares the execution's triggering identity from the API (user or service account id for manual/API runs; commit author for webhook runs). Whether a service account appears as `triggeredBy` is **unverified** and is checked by the section 7 probe.

The API call needs a token: a dedicated service account (`sa_pipeline_abort`) with minimal execute rights on this project, stored as a Harness secret, never in YAML.

### 3.3 Where each team pipeline begins and ends

```
Stage 0  Admission   (Custom, runs on the delegate: no build VM, no credits for waiting)
           1. Abort my previous builds        [template abort_previous_builds]   CUSTOM
           2. Acquire a build slot            [template concurrency_slot]        CUSTOM
Stage 1  Build       (CI)   governance gate, test intelligence, matrix build, STO scan   LIVE
Stage 2  Staging     (CD)   rolling deploy, smoke test, Release_Managers approval        LIVE
Stage 3  Production  (CD)   canary 20% to verify to 100%, matrix over 2 regions, auto-rollback   LIVE
```

For a **production** setup, split at the approval: a *CI pipeline* (stages 0 and 1, publishes an immutable image) and a *CD pipeline* (stages 2 and 3, triggered per environment). Then the slot lock lasts only for the build, and auto-abort can never touch a deployment, because deployments are in a different pipeline. The demo keeps one pipeline (as in the brief) and uses the stage-aware guardrail instead.

### 3.4 Governance (4 policies + the gaps found while planning)

All VERIFIED locally (`opa test --v0-compatible golden/policies`: 25 of 25) and checked against the real pipeline file.

| Policy | Blocks |
|---|---|
| 1 Mandatory scan | missing, conditional, ignorable, or threshold-less STO step; **a skippable CI stage; `allowStageExecutions: true`** (running only the Production stage would skip the scan and the approval) |
| 2 Immutable tags | `:latest`, untagged or non-semver/SHA images, a non-semver `release_version` |
| 3 Production approval | a production stage not preceded by a `Release_Managers` approval |
| 4 Team caps | unknown tier, cap above the tier ceiling (Dev 15 / Standard 5), a missing queue gate, a matrix wider than 3 |

Enforcement here is the in-pipeline OPA gate (CUSTOM): it can be deleted by a pipeline author, so protect `.harness/**` with CODEOWNERS and branch protection. With a paid license, `golden/policies/apply-policysets.sh` creates real, non-bypassable policy sets.

---

## 4. Template catalog (the focus)

Principle: **platform engineers own templates; teams only supply a few inputs.** Build bottom-up, test each layer offline before composing it.

### Step templates (account scope)

| Template | Version | Purpose | Status |
|---|---|---|---|
| `buildx_prepare` | v1 | QEMU, builder, registry login | LIVE |
| `multiarch_docker_build_push` | v2 | parallel-safe multi-arch build with registry cache | LIVE |
| `opa_governance_gate` | v2 | real OPA on the same Rego, fails before any build | LIVE (CUSTOM) |
| `http_smoke_test` | v1 | poll an endpoint until it returns the expected version | LIVE |
| `canary_verification_gate` | v1 | error-rate and p95 gate, tested against a fake service | LIVE (CUSTOM) |
| `publish_app_urls` | v1 | verify the ingress route, print and export the URLs | LIVE |
| `sto_trivy_scan` | v1 | the STO scan with fixed, non-negotiable settings (no `when`, `fail_on_severity: critical`, ignore file) | **TO BUILD** (today it is inline so policy 1 can see it; once the policy understands template references it can be templated) |
| `abort_previous_builds` | v1 | section 3.2, layer 2 | **TO BUILD** (script tested offline against recorded API output first) |
| `concurrency_slot` | v1 | section 3.1: computes the slot, takes the Queue step | **TO BUILD** (smallest cheap probe first) |

### Stage templates (account scope) TO BUILD

| Template | Contains |
|---|---|
| `admission_stage` | `abort_previous_builds` then `concurrency_slot` |
| `ci_build_scan_stage` | governance gate, test intelligence, `buildx_prepare`, matrix build (max 3), STO scan |
| `staging_approval_stage` | rolling deploy, smoke test, `Release_Managers` approval |
| `prod_canary_stage` | canary, `canary_verification_gate`, promote, rollback steps; matrix over two regions |

### Pipeline template (account scope) TO BUILD

`golden_service_pipeline` v1, composing the four stage templates. **Locked**: the scan, the verification, the queue gate and the approval are fixed values inside it. **Exposed inputs**: `release_version` (semver), `os_variant`, `chaos_error_rate` and `chaos_latency_ms` (demo only). **Fixed per instance**: `team_tier` tag and `concurrency_cap`.

### Pipeline instances

| Pipeline | Tier tag | `concurrency_cap` | Role |
|---|---|---|---|
| `account-golden-pipeline` | none | none | LIVE end-to-end platform reference (already built and run) |
| `team-a-payment-service` | `Dev` | 15 | TO BUILD (about 25 lines: template reference plus the two fixed values) |
| `team-b-payment-service` | `Standard` | 5 | TO BUILD (same file, cap 5) |

Policy 4 (VERIFIED locally) rejects a Standard pipeline that sets a cap above 5, so the "same template, different cap" setup cannot be cheated by editing the instance.

---

## 5. What stays reference

`golden/reference/` holds the complete brief artifacts that cannot run here: `pipeline.yaml` (K8s build pods, IRSA, two clusters, real `Verify`), `template.yaml` (locked pipeline template), `delegate-rbac.yaml` (namespace-scoped, IRSA annotation), and the new files from this plan: `concurrency-and-triggers.yaml`, `platform-rbac.md`. All carry clearly marked `<YOUR_...>` placeholders.

---

## 6. Demo setup with service accounts (no second human)

You can create several **service accounts** to play the developers and the release manager. They can't log in to the UI; each persona is a token used through the API. The UI stays yours (admin).

| Persona | Service account | Group | Built-in role (Free-plan friendly) | Expected to succeed | Expected to be denied |
|---|---|---|---|---|---|
| Team A developer | `sa_dev_alice`, `sa_dev_bob` | `Developers` | Pipeline Executor on the project | run team A's pipeline; view runs | edit the pipeline or template; approve; edit policies |
| Team B developer | `sa_dev_carol` | `Developers` | Pipeline Executor | run team B's pipeline | same as above; also cannot borrow team A's cap (policy 4) |
| Release manager | `sa_release_manager` | `Release_Managers` (the approver group) | Pipeline Executor plus group membership | approve the production gate | edit policies |
| Abort helper | `sa_pipeline_abort` | none | minimal execute on the project | list and abort executions | everything else |
| You (human admin) | your user | `Release_Managers`, admin | Account Admin | everything; UI approval fallback | n/a |

A small driver script (TO BUILD): `scripts/as-persona.sh <persona> <action>`, with each token stored at `~/.harness/personas/<name>.token` (mode 600, outside the repo, never printed). Actions: `whoami`, `run`, `abort`, `approve`, `list`, `try-edit` (expects 403).

Known uncertainties, to resolve at test time and handled by fallbacks:
- **Can a service account approve?** Harness docs disagree. Fallback: you approve in the UI as a `Release_Managers` member, and the service account demonstrates only that a *developer cannot* approve.
- **Dev/QA versus Prod separation:** custom resource groups (filter by environment type) probably aren't available on Free. Fallback: the approval gate is the production control, and an optional second project (`golden_prod`) where developers hold no role gives a stronger boundary using only built-in roles.
- **Does a service account show up as the run's triggering identity?** Needed by auto-abort. Tested by the probe.

---

## 7. Test ladder: spend credits last

| Level | What | Cost | Status |
|---|---|---|---|
| L0 | YAML parse; `opa test` (25); gate scripts against fake services; Rego against the real pipeline file | free | done for everything written so far |
| L0 next | `abort_previous_builds` script against **recorded** API responses (read-only GETs) and a fake interrupt endpoint; slot arithmetic as a pure function | free | after plan approval |
| L1 | Create the new templates in Harness and **validate by import** (no run) | free API calls | on request |
| L2 | **Probe pipeline `admission-probe`**: Custom stages only (admission stage plus a `Wait` step that stands in for a build). Verifies slot expression, queue order, abort-previous incl. service-account identity, CD guardrail | near zero (no CI VM, no image build) | the first thing to run |
| L3 | **One** full team-A run: CI, staging approval, canary in both regions | real credits | once |
| L3 | Failure Mode 1 (OPA gate blocks `latest`): about 70 s | small | once |
| L3 | Failure Mode 2 (canary with injected faults, auto-rollback) | real credits | once |

Credit budget for a full proof: **at most 3 CI builds plus the cheap probes**. Every L3 run is preceded by a checklist of what it must prove so none is repeated.

**Honest limit of the demo on Free:** the account allows only 2 concurrent executions, so "15 vs 5" cannot be shown as real parallelism. The slot gate can be shown with scaled tiers in the probe (for example Dev cap 2, Standard cap 1) and the native per-project mechanism explained as the production answer. On a Team plan the real numbers apply unchanged.

### Risk register

| Risk | Likelihood | Mitigation |
|---|---|---|
| `%` arithmetic or the slot key expression doesn't evaluate | medium | probe L2 first; fallback: compute the slot in a script step and use its output variable as the key |
| Queue lock held during the 60-minute approval wait | certain (by design) | documented; production = CI/CD split |
| Service account not recorded as the triggering identity | medium | fail-safe abort (do nothing); fall back to a human user for the abort demo |
| Service account can't approve | medium | UI approval fallback |
| Test Intelligence / K8s canary specifics not yet exercised | medium | already accepted by Harness's schema; verified only by the L3 run |
| `<+matrix.infra>` as an infrastructure id at run time | low to medium | accepted by import; verified at L3 |

---

## 8. Open questions for you

1. **Three pipelines** = golden + team A + team B? (or two team pipelines only)
2. Is the **single-pipeline-per-tier** conclusion acceptable (one template, one instance per team), given that a runtime-selected tier can be bypassed?
3. Should the demo pipeline stay **one pipeline** (CI + CD, as in the brief) with the stage-aware abort guardrail, with the CI/CD split described as the production pattern?
4. Okay to create a **GitHub webhook trigger** later? It is disabled until test time, because each push would otherwise start a run.
5. When you approve the plan, the first build step (no Harness runs) is: write the two new step templates and test them locally, then the stage and pipeline templates, then the two team pipelines as files.
