# Admission controls for CI and CD: what we have, and what mature looks like

An *admission control* is a gate that decides **before** something is allowed to run: before a pipeline is saved or
started, before a build step is trusted, before a manifest reaches the cluster. This page says honestly what the demo
has today, and what a mature organisation adds.

Status labels used throughout:

| Label | Meaning |
|---|---|
| **RAN** | Executed in a real Harness run in this lab |
| **TESTED** | Tested locally (unit tests, fake services, `kubectl --as`) but not seen in a Harness run |
| **WRITTEN** | Exists as code or config, never executed or applied |
| **PAID** | Needs a licence the Free plan does not have (Policy as Code returns HTTP 403 here) |
| **NOT BUILT** | Idea only |

Written 2026-12-19. The minikube cluster was stopped when this was written, so cluster statements come from checks done
earlier in the project, not from a fresh look.

---

## 1. Short answers

**Do we have OPA for CD?** Partly, and only on the *pipeline definition*, never inside the cluster.

* Two of the four policies in `golden/policies/` govern deployment: **no mutable image tags** (policy 2) and
  **production needs a prior approval by Release Managers** (policy 3). Policy 4 caps concurrency. All are unit-tested
  with `opa test`. They run in the golden pipeline through the step template `opa_governance_gate` v2 (a stand-in for
  Harness Policy Sets) and are **WRITTEN** as real Policy Sets (`golden/policies/apply-policysets.sh`) but **PAID**.
* There is **no OPA/Gatekeeper/Kyverno in the cluster**. The only Kubernetes admission control is one
  ValidatingAdmissionPolicy (CEL, built into Kubernetes) that protects temporary namespaces from deletion.
* The new `approved_templates.rego` in the `harness-templates` repo is about *how a pipeline is built* (CI), although it
  also checks that deploy stages come from approved templates.

**Admission controls for CI today**: see section 2. **For CD today**: see section 3. **Mature versions**: sections 4
and 5. **A realistic order to build them**: section 6.

---

## 2. CI: what we have

| # | Control | How it works | Status |
|---|---|---|---|
| C1 | **Approved-template policy** (OPA) | A pipeline may build only through account-level templates in the approved catalog, pinned to a version and to the `release/v1` Git ref. Inline CI stages, inline build steps, org/project-scope templates, unknown or deprecated versions are denied. Exemptions are in the catalog with an expiry date. | Rules and 21 unit tests **TESTED**. In-pipeline gate **RAN** (run 19, passed in 13 s). GitHub required check **WRITTEN**, never run on GitHub |
| C2 | **Policy gate step as the first CI step** | Fetches the policy at a pinned ref, downloads OPA with a checksum check, evaluates every pipeline in `.harness/`. Fails the run before any build time is spent. | **RAN** (pass). A failing case was **TESTED** in an Alpine container |
| C3 | **Mandatory unit tests** | Part of the stage template; the build fails on a failed test. No input skips it. | **RAN** |
| C4 | **Mandatory Trivy scan of every image** | Part of the stage template; fails on CRITICAL; exception list `.trivyignore` is read from the repo. No toggle. | **RAN** (run 19 passed) |
| C5 | **Mandatory multi-arch build** | The only build step in the stage template builds amd64 + arm64. | **RAN** |
| C6 | **Golden policy 1: security scan cannot be removed or neutered** | A scan step must exist, always run, and have a failure threshold. Opt-in by tag, golden pipeline only. | **TESTED** (`opa test`), ran as the in-pipeline gate for the golden pipeline earlier. Policy Set **PAID** |
| C7 | **Template governance** | Templates live in their own repo; CODEOWNERS; pinned `release/v1`; versions via `versionLabel`; a validator checks nested references are pinned and in the catalog. | Validator **TESTED**. CODEOWNERS and branch protection on the new repo: **NOT turned on** |
| C8 | **Trigger scoping** | PR pipeline fires on open, reopen and synchronize, only when `app/**` changed; new push aborts the older run. | Accepted by Harness; firing **not yet seen** (webhook not added) |
| C9 | **Merge gate** | `scripts/protect-main.sh` makes the CI+CD result a required check. | **WRITTEN**, not applied (needs the check name from a first PR run) |
| C10 | **Tools fetched at a pinned, verified version** | The gate pins OPA 1.23.0 with its checksum and the policy to a Git ref. | **RAN** |

**Gaps in CI today** (honest list):

* Policy Sets (the non-bypassable Harness-side enforcement) are **PAID**. Today, a pipeline that skips the templates is
  stopped only by the GitHub check (C1), which is **not running yet**.
* Step images are tags (`alpine:3.20`, `maven:3.9.11-…`), not digests; a moved tag changes the build.
* Trivy does not appear to scan the CentOS OS packages (seen earlier); the scan is a single severity threshold.
* Nothing signs the image, produces an SBOM, or records provenance.
* No secret scanning, SAST, Dockerfile or manifest linting in the build.
* The `.trivyignore` file is edited by the app team with no owner or expiry.
* Branch protection, signed commits and required reviews are not applied on either repo.

---

## 3. CD: what we have

| # | Control | How it works | Status |
|---|---|---|---|
| D1 | **Promotion order** | Deploy Dev, then approval, then Deploy Release, in the pipeline template. A failed dev deploy skips the rest. | **RAN** (run 19) |
| D2 | **Human approval** by a user group | `HarnessApproval` stage, group `account.Release_Managers`, 1 approver, 60-minute expiry. I never approve for the user. | **RAN** |
| D3 | **Environment-bound targets** | A deploy stage can only go where the environment and infrastructure definition point (`dev`/`release`, namespace fixed per infrastructure). | **RAN** |
| D4 | **Automatic rollback** | `StageRollback` failure strategy with `K8sRollingRollback`. | Configured; a failing deploy was **not exercised** here |
| D5 | **Post-deploy smoke test** | HTTP check against the app host before the stage passes. | **RAN** |
| D6 | **Immutable, traceable image tag** | `<app>-<run sequence>-<os>`; the same image is promoted from dev to release. | **RAN** |
| D7 | **Temporary namespace guard rails** | Name must start with `temp-<team>-`; max 3 per team (oldest deleted); 7-day TTL; hourly reaper. | Script **TESTED** (12 checks), reaper **TESTED** on the cluster |
| D8 | **Admission policy on namespaces** (Kubernetes CEL) | Only the reaper's service account may delete a namespace, and only if it is labelled `harness-demo/temp=true`. | **TESTED** on the cluster with `kubectl --as` |
| D9 | **Delegate least privilege** | Project delegate has a Role in one namespace only. The account delegate is cluster-admin **by design** (the demo's contrast). | Project delegate **RAN**; cluster-admin is a known weakness |
| D10 | **Pod hygiene in the manifest** | `runAsNonRoot`, CPU/memory requests, a memory limit, startup probe. | Present in `k8s/deployment.yaml`, **not enforced** by anything |
| D11 | **Golden policies 2 and 3** | No `:latest` / unversioned tags; production stage must follow an approval by Release Managers. | **TESTED** (`opa test`); Policy Set **PAID** |
| D12 | **Deployment freeze** | Described in policy 3's comments. | **NOT configured** |

**Gaps in CD today** (honest list):

* **Nothing in the cluster validates what is deployed.** No Pod Security Admission labels, no ResourceQuota or
  LimitRange, no NetworkPolicy, no Gatekeeper or Kyverno. Anyone with `kubectl` (or the cluster-admin delegate) can
  create a privileged pod in any namespace.
* The 3-namespaces-per-team quota is enforced **only by the pipeline script**; `kubectl create ns temp-team-a-x`
  bypasses it. Only *deletion* is protected by admission.
* The approval stage sets `disallowPipelineExecutor: false`, so the person who runs the pipeline can approve it (a
  demo convenience; production must set `true`).
* Nothing verifies the image that is deployed is the image CI built and scanned (no signature, no digest pin, no
  provenance check).
* D4 rollback and D12 freeze are not proven.

---

## 4. Mature CI admission controls

Ordered roughly by value for effort. "Free?" says whether the demo could show it on the Free plan.

| Control | What it adds | Typical tool | Free? |
|---|---|---|---|
| **Policy Sets on pipeline save and run** | The same Rego, enforced by Harness itself so authors cannot bypass it; can block **save**, not only run | Harness Policy as Code | PAID (403 here) |
| **Required, centrally owned workflows and rulesets** | Org-wide required check that repos cannot edit or remove; signed commits; required reviews; CODEOWNERS enforced | GitHub rulesets / required workflows | Partly (public repo, branch protection) |
| **Digest-pinned build images** | `alpine@sha256:…`; a moved tag cannot change a build; the policy rejects unpinned step images | OPA on the template; Renovate to bump digests | Yes |
| **Base-image allow-list** | Only approved, regularly rebuilt base images in the Dockerfile | `conftest` on the Dockerfile, OPA | Yes |
| **Secret scanning on every PR** | Stops committed keys before merge | Gitleaks | Yes |
| **SAST and dependency analysis** | Code and library flaws, licence rules | Semgrep/CodeQL, OSV-Scanner, Dependency-Check | Yes |
| **Dockerfile and manifest linting** | Catches root users, missing limits, `:latest` before deploy | hadolint, Checkov, kube-linter | Yes |
| **Scan the manifests with the same rules the cluster enforces** | One Rego/CEL source for CI and cluster ("shift left"); a manifest that the cluster would reject fails the PR | `conftest` / `kyverno test` | Yes |
| **Stricter Trivy** | Fail on HIGH with a fix available, scan OS packages for every distro, scan IaC and secrets, pin the scanner DB date | Trivy | Yes |
| **Governed exceptions** | `.trivyignore` entries need an owner, reason and expiry; a policy rejects expired or ownerless entries | OPA on the ignore file | Yes |
| **SBOM generated per image** | An inventory to search when a new CVE appears | Syft, Trivy `sbom` | Yes |
| **Image signing** | Proves the image came from the approved pipeline | cosign (keyless with OIDC, or a KMS key) | Yes |
| **Provenance attestations (SLSA)** | A signed record of what source, builder and steps produced the image; build level 3 needs an isolated, ephemeral builder | SLSA generator, Harness SCS | Partly; Harness SCS is PAID |
| **Quality gates** | Coverage threshold, mutation score, static analysis quality gate | JaCoCo, PIT, SonarQube | Yes |
| **Ephemeral, isolated runners and least-privilege tokens** | No shared build state; PRs from forks get no secrets | Docker runtime per step (partly done), short-lived credentials | Partly |
| **Signed template releases and drift detection** | Tag and sign each templates release; alert when a pipeline uses a version not in the catalog | cosign / `git tag -s`, scheduled policy scan of all pipelines | Yes |
| **Policy-as-code change control** | Policy changes need two reviewers, tests, and a canary (audit mode first) | PR rules on `harness-templates` | Yes |

---

## 5. Mature CD admission controls

| Control | What it adds | Typical tool | Free? |
|---|---|---|---|
| **Pod Security Admission, `restricted`** | The cluster rejects privileged, root, host-path and capability-adding pods in labelled namespaces | Built-in: namespace labels `pod-security.kubernetes.io/enforce=restricted` | Yes |
| **ValidatingAdmissionPolicy (CEL)** for house rules | Require resource limits, probes, owner/team/app labels, non-root, read-only root filesystem; deny `:latest`; allow only the team's registry path and ingress host pattern | Built-in since Kubernetes 1.30 | Yes |
| **Gatekeeper or Kyverno** for rules CEL cannot express | Counting (3 namespaces per team) at admission, mutation (inject defaults), generating (quota, default-deny network policy per new namespace), exceptions with expiry, policy reports | Gatekeeper (Rego) or Kyverno (YAML) | Yes (installs on minikube) |
| **Audit first, then enforce** | Every policy rolls out as warn/audit, is read from reports, then switched to deny | `validationActions: [Warn, Audit]` then `[Deny]` | Yes |
| **Verify image signature, SBOM and provenance at admission** | The cluster only runs images that CI signed, with attestations from the approved builder identity | Kyverno `verifyImages`, Sigstore policy-controller | Yes |
| **Deploy by digest** | Release runs exactly the bytes that were scanned; a re-pushed tag changes nothing | Resolve tag to digest in CI, deploy `image@sha256:…` | Yes |
| **Namespace guard rails created with the namespace** | ResourceQuota, LimitRange and default-deny NetworkPolicy in every new namespace; blocks noisy neighbours and lateral movement | Kyverno generate or the namespace step | Yes (NetworkPolicy needs a CNI that enforces it; plain minikube does not) |
| **Real two-person approval** | `disallowPipelineExecutor: true`, 2 approvers for release, approver group separate from the deploy group | Harness approval settings | Yes |
| **Risk-based approvals** | Dev needs none; release needs a ticket; emergency path has a logged break-glass with expiry | Harness approval with Jira/ServiceNow, OPA rule on environment type | Partly |
| **Deployment freeze windows** | No deploys during business-critical periods unless overridden by a named role | Harness Deployment Freeze | Check licence |
| **Progressive delivery with automatic verification** | Canary or blue-green with metric checks (error rate, latency) and automatic rollback | Harness Continuous Verification, Argo Rollouts | Partly (we have a canary gate in the golden pipeline) |
| **Promote the same artifact** | A policy compares the digest deployed to release with the one that passed dev | OPA on pipeline inputs | Yes |
| **Least-privilege delegates** | One delegate per environment, namespace-scoped Roles instead of cluster-admin, non-root, egress allow-list, short-lived credentials | Existing project-delegate pattern, extended | Yes |
| **Harness-side policy on environments, services and infrastructure** | Block creating an environment that points at an unapproved cluster or namespace | Harness Policy Sets on those entities (check the entity list for your plan) | PAID |
| **Runtime detection and audit** | Alerts on unexpected process or network behaviour; decision logs kept as evidence | Falco/Tetragon, OPA decision logs, Harness audit trail | Partly |
| **Drift detection / GitOps** | The cluster is reconciled back to Git; out-of-band changes are visible or reverted | Argo CD / Harness GitOps | Partly |

---

## 6. A realistic order to build them in this demo

Everything below runs on minikube and the Free plan. Nothing here needs a Harness run until the last step.

1. **Turn on what is already built**: add the GitHub webhook, branch protection on `main` and on `harness-templates`
   (CODEOWNERS, required check), and set `disallowPipelineExecutor: true` for a second user. *No new code.*
2. **Namespace baseline** (small): label `dev-*`, `release` and `temp-*` namespaces `pod-security…/enforce=restricted`;
   create ResourceQuota + LimitRange when the namespace is created; replace the script-only 3-namespace quota with an
   admission rule (needs Kyverno or Gatekeeper because it counts).
3. **Admission policies for pods** (CEL): resource limits, non-root, labels, no `:latest`, registry allow-list. Start in
   `Warn`, move to `Deny` after a clean run.
4. **Shift the same policies left**: run `kyverno test` or `conftest` against `k8s/` in the CI stage template so a PR
   that the cluster would reject fails before merge.
5. **CI supply chain**: digest-pin the step images, add Gitleaks, hadolint and Checkov, generate an SBOM, sign the
   image with cosign, and have the cluster verify the signature (`verifyImages`).
6. **Deploy by digest** and a policy that release uses the digest that passed dev.
7. **Prove the failure paths** (needs your go-ahead for runs): a deliberately failing deploy to show rollback, and a
   pipeline that breaks the template rule to show the gate failing in Harness.

Items marked **PAID** (Policy Sets, Harness SCS, some entity policies) stay as documentation until the plan changes.
Every Rego policy here is written so it can move into a Policy Set unchanged.

## 7. Where each thing lives

| Item | Location |
|---|---|
| Approved-template policy, catalog, tests | `github.com/nanda13kumar/harness-templates` → `policies/` |
| Policy gate step | same repo → `templates/step/pipeline_policy_gate/v1.yaml` |
| Golden OPA policies and Policy Set script | `golden/policies/` |
| Namespace admission policy and reaper | `k8s/ops/temp-namespace-reaper.yaml` |
| Namespace step and its tests | `harness-templates` → `templates/step/temp_namespace_prepare/`, `scripts/test-temp-namespaces.sh` |
| Pod manifest | `k8s/deployment.yaml` |
| Rule-to-enforcement table for the PR and promotion flows | `docs/CICD-FLOW.md` |
| Template-repo limits | `harness-templates/docs/LIMITS.md` |
