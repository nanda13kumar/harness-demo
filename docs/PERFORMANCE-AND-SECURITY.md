# Build performance, delegate sizing, and security scanning

## 1. Where the time went (measured, run 5, the baseline)

| Stage / step | Seconds | Runs on |
|---|---|---|
| Build stage (total) | 295 | **Harness Cloud** VM (not your laptop) |
| ↳ VM + build engine start | 33 | Harness Cloud |
| ↳ Clone, Unit Tests | 3, 29 | Harness Cloud |
| ↳ **Ubuntu image** (amd64 + arm64) | **69** | Harness Cloud, one after the other |
| ↳ **CentOS image** (amd64 + arm64) | **152** | Harness Cloud |
| Deploy stage (total) | 63 | **Your delegate**, on minikube |
| ↳ Rolling Deployment | 41 | mostly JVM start-up of the new pods |
| **Whole pipeline** | **376** | |

**Key point for the panel:** the delegate is **not** in the build path. CI runs on Harness Cloud. The delegate only runs the Deploy stage (about 17% of the time), so a bigger or cloud-hosted delegate would not have made the build faster.

Why CentOS is the slowest: its arm64 variant runs `dnf install java-21-openjdk` **under QEMU emulation**, because the Harness Cloud VM is amd64. Emulated builds are many times slower than native ones.

## 2. What was changed

| Change | Effect |
|---|---|
| Ubuntu and CentOS builds run in **parallel** (`parallel:` group, one shared `buildx` builder) | The stage now takes as long as the slower build, not the sum |
| New one-time **`buildx_prepare`** step (QEMU, builder, registry login) before the parallel pair | The two builds can't race each other creating the builder or writing the Docker config |
| **Registry layer cache** (`--cache-from/--cache-to type=registry`, tags `buildcache-ubuntu` / `buildcache-centos`) | A fresh VM starts empty; now unchanged layers, including the slow emulated Java install, are pulled instead of rebuilt |
| Dockerfile: dependency download is a **normal layer**, not a BuildKit cache mount | Cache mounts aren't exported to a registry cache; layers are |
| Deployment `maxSurge: 2` | Both new pods start together |

### Results

| | Baseline (run 5) | Parallel, cold cache (run 6) | Parallel, warm cache (run 7) |
|---|---|---|---|
| Ubuntu image | 69 s | 61 s | **9 s** |
| CentOS image | 152 s | 115 s | **9 s** (simultaneous) |
| **Build stage** | **295 s** | **194 s** | **92 s** |
| **Whole pipeline** | **376 s** | **280 s** | **160 s** |

Measured with `security_scan=false`. **Whole pipeline: 376 s → 160 s, 57% faster.** Run 7 had no code change, so every layer was a cache hit. A real code change re-runs the Maven compile layers but still reuses the dependency and Java-install layers, so expect tens of seconds per build rather than 9 s. The first stage-start (33 s) is Harness Cloud VM provisioning, which can't be tuned.

### Still on the table, in order of payoff

1. **Build each architecture natively, then merge.** Harness Cloud offers Linux **arm64** VMs. Build `amd64` and `arm64` in parallel on matching hardware (4 parallel builds: 2 OS × 2 architectures), then combine them with `docker buildx imagetools create`. No QEMU at all. Cost: more build credits, and a merge step.
2. **Build only the variant you deploy** (`os_variant`) unless a release needs both. That halves the work for a typical run.
3. **Cache Maven dependencies for the Unit Tests step** (Harness Cache Intelligence), taking about 25 s off a warm run.
4. **Smaller rollout time:** the 38–41 s rolling deploy is dominated by Spring Boot start-up; a lighter startup (lazy init, CDS/AOT) shortens it.

## 3. Delegate specs on EKS / AKS / GKE

These are starting points to be validated by a load test, not vendor-guaranteed numbers.

**What a delegate does:** it pulls tasks from Harness over outbound HTTPS and runs them near your infrastructure: `kubectl` and manifest rendering, artifact and Git fetches, shell scripts, connector tests. It is **light on CPU, but a Java process that needs memory**.

| Setting | Starting point | Why |
|---|---|---|
| Image | The full-featured delegate (version shown as "Latest" in the UI). **Not** the lightweight 3.x image, which can't run CD artifact tasks | We hit this: `DOCKER_ARTIFACT_TASK_NG not supported` |
| Resources per replica | request 0.5–1 vCPU, **2 GiB memory request = limit** | The Harness default. Memory is what matters |
| Replicas | **2 minimum** (HA) across zones, scaled out on CPU/memory or task queue; the default manifest's HPA is min 1 / max 1, so raise it | One replica is an outage for that scope on every restart or node drain |
| Scheduling | Dedicated small "platform" node pool, `topologySpreadConstraints` across zones, `PodDisruptionBudget` (minAvailable: 1), `terminationGracePeriodSeconds: 600` so running tasks finish | Delegates shouldn't compete with workloads or be drained mid-deploy |
| Network | Outbound HTTPS 443 to `app.harness.io`, `*.pkg.dev`/Docker Hub or your registry, your Git host. **No inbound.** Private cluster: via NAT gateway or proxy | |
| Kubernetes RBAC | Namespace-scoped Role per environment, **not** `cluster-admin` (see `demo-env.sh`) | Least privilege |
| Cloud identity | **EKS:** IRSA. **GKE:** Workload Identity. **AKS:** Microsoft Entra Workload ID. No static keys | |
| Placement | One set per network zone and environment tier (non-prod / prod), tagged | Blast radius; prod delegates never serve non-prod |
| Node examples | EKS `m7g.large` / `m6i.large`; AKS `Standard_D2s_v5`; GKE `e2-standard-2` (2 vCPU, 8 GiB) | Typical choices. Check current availability and prices |

### If CI ran on your own cluster instead of Harness Cloud

The **build pods**, not the delegate, would need the capacity:

| Concern | Guidance |
|---|---|
| Per-build resources | about 4 vCPU / 8 GiB for a `buildx` multi-arch build, set per step. The delegate itself stays small |
| Native arm64 | Add an **arm64 node pool** (EKS Graviton `m7g`, AKS `Dpsv5`, GKE Tau `t2a` or Axion) and build each architecture on matching nodes. This removes QEMU, as in §2 |
| Elasticity | Cluster Autoscaler or Karpenter (EKS), the AKS cluster autoscaler, GKE node auto-provisioning. Spot / preemptible nodes for builds |
| Caching | Registry layer cache (as now) plus a persistent dependency cache (S3 / GCS / Azure Blob) |
| Image pulls | Pull-through cache or pre-pulled base and tool images on the nodes |

## 4. Security and compliance scanning

Your account has an **active free STO (Security Testing Orchestration) license**, and Harness provides **built-in scanner steps**, not just templates to copy. Checked against this account's schema on 2026-12-02, the step types include:

| Tool | Step type | Scans | Needs an account or token? | Status here |
|---|---|---|---|---|
| **Trivy** | `AquaTrivy` | Container images, filesystem, config (CVEs) | **No** | ✅ **Added** (both images, in parallel; fails on CRITICAL) |
| **SonarQube / SonarCloud** | `Sonarqube` | Code quality and SAST on source | Yes: a SonarQube server, or SonarCloud (free for public repos) with a token, organization and project key | Ready to add |
| **Snyk** | `Snyk` | Dependencies (SCA), code, containers | Yes: a Snyk token (free tier available) | Ready to add |
| **Mend** | `Mend` | Dependencies and licenses (SCA) | Yes: a Mend account and API key | Ready to add |
| Others | `Grype`, `Semgrep`, `OsvScanner`, `Gitleaks`, `Checkov`, `Veracode`, `Checkmarx`, `Fossa`, `Wiz`… | Various | Varies | Available |
| Supply chain | `SscaOrchestration` (SBOM), `SscaEnforcement`, `SlsaVerification`, `SscaArtifactSigning` | SBOM, provenance, signing | No external account | Available (SSCA license is active) |

How it's wired in: `Trivy Scan Ubuntu` and `Trivy Scan CentOS` run in parallel after the images are pushed, with `fail_on_severity: critical`. Findings appear in the execution's **Security Tests** tab. A runtime input `security_scan` (`true` / `false`) skips them for quick iterations (saves about 75 s).

### What the first scan found (run 8)

The gate **worked**: both scans failed the build with `fail_on_severity is set to critical and that threshold was reached`, and the Deploy stage was skipped. Each scan took about 70 s, running in parallel. Both images had **10 CRITICAL** findings. The identical count points at the shared application jar, not at either OS. Running Trivy locally on the pushed image gave the details:

| Library (Spring Boot 3.5.7) | CRITICAL | Fix |
|---|---|---|
| `tomcat-embed-core` 10.1.48 | 7 | Tomcat 10.1.58+ (10.1.58 itself was never published; the newest 10.1.x on Maven Central is 10.1.62) |
| `spring-webmvc` 6.2.12 | 2 | Trivy lists a fix **only in Spring Framework 7.0.9**, i.e. Spring Boot 4 |

A scratch build with **Boot 3.5.16 and `tomcat.version=10.1.62`** passed all 6 tests and cut CRITICAL findings from 9 to 2 (both `spring-webmvc`). It also showed 5 HIGH findings in Jackson 2.21.4 that a version override would fix.

### What was done about it (run 9, the full pipeline with scans on)

| Action | Result |
|---|---|
| Upgraded **Spring Boot 3.5.7 → 3.5.16**, pinned **Tomcat 10.1.62** and **Jackson 2.21.9** (comments in `app/pom.xml`) | All 6 tests pass. CRITICAL findings 9 → 2, HIGH findings 9 → 0 (verified by scanning the rebuilt jar before pushing) |
| The 2 remaining `spring-webmvc` CVEs have **no fix on the 6.2 line** | Recorded in **`.trivyignore`** with the reason, an owner, and an expiry (`exp:2027-02-28`). The scan step passes `--ignorefile /harness/.trivyignore` |
| Checked the exception's behavior locally | No exception file: build fails (exit 1). Valid exception: passes (exit 0). **Expired exception: fails again** (exit 1) |
| Pods in the cluster | Log `Spring Boot (v3.5.16)` and `Apache Tomcat/10.1.62` |

Run 9 (code change, scans on): **276 s total**, Build 206 s, of which the two scans ran in parallel for about 73 s. Both scans passed.

**Why this matters for the panel:**
- The scanner caught real, fixable vulnerabilities that a plain build never shows.
- The fix was verified before it was pushed.
- The part with no fix is **tracked, justified and time-boxed** instead of being switched off, and the gate fails again when the date passes.
- The follow-up is a deliberate migration to Spring Boot 4, which would clear the two remaining findings and let you delete `.trivyignore` and the pins.

**Caveat:** `.trivyignore` hides those two findings from the scan results entirely, so they don't show in the Security Tests tab. The exception file in Git (reviewed like code) is the audit trail. Harness STO also has its own exemption workflow with approvals, which would keep them visible; that is a possible upgrade, not yet verified here.

To add another scanner later: copy the Trivy step, change `type` and `spec.tool`-specific fields, and add its token as a Harness secret. **Which scanners to use is a policy decision.** Typical sets are one SCA tool (Snyk or Mend), one SAST tool (Sonar or Semgrep), one container scanner (Trivy), and a secrets scanner (Gitleaks), gated by an OPA policy.
