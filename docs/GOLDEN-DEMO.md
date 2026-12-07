# Golden pipeline demo runbook (deliverable 7): 15-20 minutes

**Status: NOT YET REHEARSED. Nothing in this runbook has been run.** It is the script we will rehearse once the plan
(`golden/PLAN.md`) is approved and built, spending credits only in the order of the test ladder (PLAN.md section 7).
Each step says what is **LIVE** (already ran), **CUSTOM** (built by us, to verify) or **REFERENCE** (explained, not run).

Before the session: Mac awake (`caffeinate -d`), minikube up, both delegates Ready with 0 restarts, `minikube tunnel`
running, `/etc/hosts` updated (`scripts/local-dns.sh add`), your Harness token in `~/.harness/token`, persona tokens in
`~/.harness/personas/`. Open: the pipelines list, an execution view, the Policy / template pages, and a terminal.

---

## Demo step 1: Governance and OPA (3 min). LIVE gate, platform enforcement REFERENCE

**Say:** "Governance is code. The same Rego policies a platform team would attach as a policy set stop a bad pipeline
before it spends a minute of build time."

1. Show `golden/policies/*.rego` and the test result: `docker run --rm -v "$PWD/golden/policies":/p openpolicyagent/opa:latest test --v0-compatible /p` -> **PASS 25/25**.
2. **Failure Mode 1a: mutable tag.** Run the golden pipeline with `release_version=latest` (inputs file below).
   Expected (this exact case already ran): the **OPA Governance Gate** step fails in ~70 s with
   `DENY: release_version 'latest' is not a semantic version (x.y.z) or commit SHA`, and the build, scan and deploy are skipped.
3. **Failure Mode 1b: removing the scan.** On a throwaway branch delete the `Trivy Scan` step from the pipeline file, push,
   and run from that branch: `DENY: CI stage 'Build' has no security scan step`.
4. **Failure Mode 1c: raising the cap** (needs policy 4 and the team pipelines): edit team B's `concurrency_cap` to `15`
   on a branch and run: `DENY: concurrency_cap 15 exceeds the Standard tier limit of 5`.
5. **Be honest about the stand-in:** "On a paid plan this is a real policy set that authors cannot bypass; here it is a
   gate step using the same files." (`golden/policies/apply-policysets.sh` is ready.)

```yaml
# failure-mode-1.yaml, run with: scripts/harness-exec.sh run default default_project account_golden_pipeline failure-mode-1.yaml
pipeline:
  identifier: account_golden_pipeline
  properties: {ci: {codebase: {build: {type: branch, spec: {branch: main}}}}}
  variables:
    - {name: release_version,   type: String, value: "latest"}
    - {name: os_variant,        type: String, value: "ubuntu"}
    - {name: chaos_error_rate,  type: String, value: "0"}
    - {name: chaos_latency_ms,  type: String, value: "0"}
```

## Demo step 2: Multi-team queueing and auto-abort (5 min). CUSTOM, to verify in the probe first

**Say:** "Ten teams share one template. Priority teams get a bigger share of build capacity; everyone else is capped;
excess builds wait instead of failing; and a developer who pushes again replaces their own stale build."

1. Show the template catalog and the two team pipelines (A = tier `Dev`, cap 15; B = tier `Standard`, cap 5): same template, a 25-line file each.
2. **Queueing.** Fire 7 runs of team B: `for i in 1 2 3 4 5 6 7; do scripts/as-persona.sh sa_dev_carol run team_b_payment_service; done`
   Expected: 5 runs hold slots 1-5 and run; runs 6 and 7 show **waiting in the Acquire Build Slot step**, not failed.
   *Free-plan note:* the account allows 2 concurrent executions, so the demo uses the probe pipeline with scaled caps (for example 2 and 1) and explains the real 15 / 5 on a Team plan.
3. **Per-user auto-abort.** `sa_dev_alice` starts a run, then starts a second one: her first run is **Aborted** by the second run's
   Admission stage; `sa_dev_bob`'s run keeps going; a run already in Staging/Production is never touched.
4. Explain the limits (head-of-line blocking, slot held during approval) and the production answer: per-project concurrency plus a CI / CD split.

## Demo step 3: CI scale, security and RBAC (5 min). LIVE (K8s build pods are REFERENCE)

1. **Scale:** open an execution of the golden pipeline: matrix builds in parallel (`Build and Push` x ubuntu/centos), registry cache. Show timings: `scripts/harness-exec.sh timings default default_project <execId>` (376 s -> 160 s warm in the earlier measurement).
2. **Secret masking:** open the `Prepare Buildx` step log and the `docker login`: the registry password is shown as `*******`; it comes from a Harness secret reference, never from YAML. (Reference design: OIDC/IRSA, no secret at all.)
3. **Security gate:** show the STO scan result and the `.trivyignore` with its expiry date.
4. **Namespace-scoped delegate:** `scripts/demo-env.sh status project` -> yes only for its own namespace; show `golden/reference/delegate-rbac.yaml` (IRSA annotation, outbound-only explanation).
5. **RBAC switch:** as `sa_dev_alice`, try to edit the template and to approve: **403**. As you (a `Release_Managers` member) approve the Staging gate in the UI. If the service-account approval works, show `sa_release_manager` approving through the API.

## Demo step 4: Self-healing CD (5 min). Canary and rollback LIVE, Continuous Verification REFERENCE

**Say:** "The new version starts on 20% of replicas; a check compares it with the healthy baseline; a bad release rolls itself back."

1. Run 1: `release_version=1.0.0`, no faults. Approve staging. Watch both regions canary, verify and promote. Open `http://golden-us-east-prod.nandakumar.com/` and `http://golden-eu-west-prod.nandakumar.com/`.
2. **Failure Mode 2:** run `release_version=1.0.1` with `chaos_error_rate=1.0` (every request to the new pods returns HTTP 500).

```yaml
# failure-mode-2.yaml
pipeline:
  identifier: account_golden_pipeline
  properties: {ci: {codebase: {build: {type: branch, spec: {branch: main}}}}}
  variables:
    - {name: release_version,   type: String, value: "1.0.1"}
    - {name: os_variant,        type: String, value: "ubuntu"}
    - {name: chaos_error_rate,  type: String, value: "1.0"}      # or chaos_latency_ms: "1500" for a latency fault
    - {name: chaos_latency_ms,  type: String, value: "0"}
```

   Expected: after approval, `Canary 20 Percent` deploys 1 faulty pod next to 3 healthy ones (about 25% of traffic); **Verify Canary** measures about 25% errors against a 5% limit and **fails**; the stage **rolls back automatically** (canary deleted, previous stable release restored). Prove it: `curl http://golden-us-east-prod.nandakumar.com/` still reports `1.0.0`.
3. **Say plainly:** the verification here is our own error-rate and p95 gate. The real feature, Continuous Verification with Prometheus or Datadog and ML-based baselines, needs the SRM module; `golden/reference/pipeline.yaml` shows the exact step.

## Cost and ordering (credits are limited)

| Step | Harness runs | CI build minutes |
|---|---|---|
| 1a (mutable tag) | 1, stops at the gate (~70 s) | tiny |
| 1b, 1c | 1 each, stop at the gate | tiny |
| 2 (queue / abort) | probe pipelines: Custom stages only | none |
| 3 and 4 (full path) | 2 (healthy, then faulty) | 2 builds |

Rehearse in the ladder order from PLAN.md; do not repeat a run without a checklist of what it must prove.
