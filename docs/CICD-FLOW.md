# CI/CD flow: pull-request previews and main promotion

Everything is built from **templates** (account level, stored in the separate repo github.com/nanda13kumar/harness-templates and pinned to `release/v1`); a pipeline file is only
the app-specific values. Nothing here has run in Harness yet: see "Status" at the end.

## The two flows

```
PULL REQUEST into main, files under app/ changed   (trigger: opened / reopened / synchronized)
  Build and Scan  ->  Deploy Preview
  tests, buildx, Trivy   temp-<team>-<app>-pr<N>      -> result reported to the PR -> merge gate

PUSH to main (a merged PR), files under app/ changed
  Build and Scan -> Deploy Dev -> Approve Release -> Deploy Release
                    dev-<app>     you (Release_Managers)  <app>   (the same image, never rebuilt)
```

| Pipeline | File | Template it instantiates |
|---|---|---|
| `account-delegate-pr-preview` | `.harness/projects/default_project/pipelines/account-delegate-pr-preview.yaml` | `pr_preview_pipeline` v1 |
| `account-delegate-demo` | `.../pipelines/account-delegate-demo.yaml` | `main_promotion_pipeline` v1 |
| `project-delegate-demo` (Org_A) | `.harness/projects/demo_java_build/pipelines/project-delegate-demo.yaml` | `main_promotion_pipeline` v1 |

## Template catalog (account scope; registered with `harness-templates/scripts/harness-sync.sh register`; see that repo's README)

| Level | Template | What it does |
|---|---|---|
| Pipeline | `pr_preview_pipeline` v1 | Build and Scan, then Deploy Preview |
| Pipeline | `main_promotion_pipeline` v1 | Build and Scan, Dev, Approval, Release |
| Stage | `ci_build_scan_stage` v1 | the only place that says WHERE CI runs (local Docker runner) and what CI does |
| Stage | `deploy_k8s_stage` v1 | rolling deploy, smoke test, URLs, rollback; optional temp-namespace creation |
| Stage | `promotion_approval_stage` v1 | approval by group `account.Release_Managers` |
| Step | `maven_unit_tests` v1, `stash_scan_config` v1, `buildx_prepare` v1, `multiarch_docker_build_push` v2, `trivy_image_scan` v1 | CI steps |
| Step | `temp_namespace_prepare` v1 | create or reuse the PR namespace, enforce the team quota |
| Step | `http_smoke_test` v1, `publish_app_urls` v1 | CD verification |
| Step | `opa_governance_gate` v2, `canary_verification_gate` v1 | used by the golden pipeline |

Add a new app: copy a pipeline file, change the values (app, team, service, environments). Change how every app
builds: publish a new template version.

## Your rules, and where each one is enforced

| Rule | Enforced by | Verified |
|---|---|---|
| Build + test on PR open / reopen / sync, only for `app/` changes | trigger `account_delegate_pr` (actions Open, Reopen, Synchronize; condition `changedFiles contains app/`) | trigger accepted by Harness. **Behaviour not yet seen** |
| CD only after CI succeeded | stage order in the pipeline template | by design |
| PR deploys only to a temp namespace | the PR pipeline has no other environment; only `preview` is wired | resolved pipeline checked |
| Name `temp-<team>-<app>` | `temp-<team>-<app>-pr<N>`: **N is added**, see below | script tested (12 checks) |
| Max 3 namespaces per team, a new PR deletes the oldest | `temp_namespace_prepare` (labels + creation order) | **tested against a fake kubectl** (`scripts/test-temp-namespaces.sh`) |
| 7-day lifetime | annotation set at creation; CronJob `temp-ns-reaper` (hourly) | **tested on the cluster**: expired namespace deleted, fresh one kept |
| Reaper cannot harm other namespaces | RBAC + admission policy: deletes only if labelled `harness-demo/temp=true` | **tested on the cluster** (`--cluster`) |
| Merge only if CI + CD (incl. Trivy) pass | the whole pipeline's result is the PR status check + `scripts/protect-main.sh` | **not applied, name of the check unknown until a PR has run** |
| CD from main goes to dev first | `main_promotion_pipeline`: Deploy Dev = `dev-account-delegate-demo` / `dev-project-delegate-demo` | resolved pipeline checked |
| Release only if dev succeeded and you approve | stage order + `promotion_approval_stage`; a failed dev stops the pipeline | by design |
| Trivy cannot be skipped | no input for it; `allowStageExecutions: false` | by design (golden OPA policy 1 covers the golden pipeline only) |

### One deliberate deviation: the `-pr<N>` suffix
With the name exactly `temp-<team>-<app>`, a team could never hold three namespaces for one app: two PRs would
collide on the same name. So the name is `temp-team-a-account-delegate-demo-pr12`. If you really want the plain name, the
quota then counts one namespace per app and a second PR overwrites the first one's deployment. Say so and I change it.

## Environments

| Environment | Account app | Project app (Org_A) |
|---|---|---|
| preview (temporary) | `temp-team-a-account-delegate-demo-pr<N>`, URL `<namespace>.localtest.me` | not built, see below |
| dev | `dev-account-delegate-demo`, `dev-account-app.nandakumar.com` | `dev-project-delegate-demo`, `dev-project-app.nandakumar.com` |
| release | `account-delegate-demo`, `account-app.nandakumar.com` | `project-delegate-demo`, `project-app.nandakumar.com` |

Preview URLs use `localtest.me`, a public domain whose every name resolves to 127.0.0.1, so they need no
`/etc/hosts` entry (with `minikube tunnel` running). Your own `nandakumar.com` names need `./scripts/local-dns.sh add`.

### Project delegate
The project delegate is deliberately limited to its own namespaces, so it cannot create a namespace per PR.
Supporting previews for the project app means giving it cluster-level namespace rights, guarded by the same admission
policy as the reaper. That is a security decision, so it is left for you.

## Turning it on (nothing starts until you do)

1. **Namespaces and cleanup** (done on this machine): `./scripts/demo-env.sh create account|project`,
   `kubectl apply -f k8s/ops/temp-namespace-reaper.yaml`, `./scripts/local-dns.sh add`.
2. **Local runner**: `./scripts/local-runner.sh start`. CI runs on your Mac.
3. **GitHub webhook**: Harness could not register it (the token lacks webhook permission). Either give the
   GitHub connector's token `admin:repo_hook` and re-save the trigger, or add the webhook by hand:
   Harness UI -> pipeline -> Triggers -> the trigger -> copy the webhook URL -> GitHub repo -> Settings -> Webhooks
   (content type `application/json`, events: Pull requests and Pushes).
4. **Enable** the triggers `account_delegate_pr` and `account_delegate_main` in the UI. Each matching event is a run.
5. After the first PR run, read the name of the check on the PR and run
   `./scripts/protect-main.sh "<name>" --apply`.

## Known limits
- **Manifests come from `main`.** The service reads `k8s/*.yaml` from the main branch, so a PR that edits `k8s/` is
  previewed with main's manifests.
- **A new push to the same PR aborts the previous PR run** (trigger setting). That can interrupt a deployment in the
  preview namespace; the next run redeploys. Main runs are never auto-aborted.
- **Memory.** Each preview runs one pod, but three previews plus dev plus release plus the delegates are a lot for a
  laptop cluster.
- **Namespace permissions.** The account delegate is cluster-admin by design (the account-vs-project contrast), so it
  can create and delete namespaces. In production give it only what the reaper has, plus create.

## Status
Verified without running a pipeline: all templates accepted by Harness, both pipelines expand correctly (checked via the
API), the namespace script (12 checks), the reaper and its guard rails on the real cluster (3 checks + expiry).
**Not verified until a run:** the triggers firing, `changedFiles`, `<+stage.variables.*>` inside the manifests, the CI
stage as a template on the local runner, the PR status check name, the namespace step on the delegate, the approval.
