# Claude skills for this repo

These are project-scoped skills that Claude Code loads when working under `harness-demo/`. They're **living documents**: after each non-trivial task, verified lessons are added to the most relevant skill (see `skill-upkeep`).

## Project skills (written here, from verified work)

| Skill | Area | Covers |
|---|---|---|
| `harness-cicd` | Tech / niche | Harness NG YAML: scopes and `account.`/`org.` references, two generated pipelines, identifiers, templates, Harness Cloud, approvals, validation checklist |
| `k8s-delegate-least-privilege` | Tech / security | Delegate token scope plus namespace-only RBAC, impersonation tests, troubleshooting |
| `multiarch-container-images` | Tech | buildx + QEMU, `$BUILDPLATFORM` build stage, Ubuntu/CentOS targets, verification |
| `devops-architect` | Architecture / soft skills | CI/CD platform design method, decision guides (tenancy, delegates, promotion, strategies, GitOps), supply chain, anti-patterns, answer format |
| `harness-access-design` | Architecture | Account/org/project layout, roles, resource groups, bindings, enterprise scale |
| `interview-demo-delivery` | Soft skills | Story arc, failure-proofing, talk track, likely panel questions |
| `skill-upkeep` | Process | How these skills are improved, and how third-party skills are vetted |

## Third-party skills (vetted copies)

Each folder keeps the upstream license as `LICENSE.upstream`. Upstream text isn't edited; local overrides go in `LOCAL.md` (currently: `java-junit/LOCAL.md`, `java-springboot/LOCAL.md`).

| Skill | Source | Commit | License | Why |
|---|---|---|---|---|
| `java-springboot` | [github/awesome-copilot](https://github.com/github/awesome-copilot) `skills/java-springboot` | `c6c7ee0` | MIT | Spring Boot 3/4 changes: checks the real versions first, no silent upgrades |
| `java-junit` | [github/awesome-copilot](https://github.com/github/awesome-copilot) `skills/java-junit` | `c6c7ee0` | MIT | JUnit 5/6 tests; never weaken or skip failing tests |
| `terraform-style-guide` | [hashicorp/agent-skills](https://github.com/hashicorp/agent-skills) `plugins/terraform/skills/terraform-style-guide` | `5e30fa5` | MPL-2.0 | For the planned Harness-as-code (Terraform provider) work |
| `verification-before-completion` | [obra/superpowers](https://github.com/obra/superpowers) `skills/verification-before-completion` | `22f0b46` | MIT | Evidence before claiming anything works |

Found through [skills.sh](https://www.skills.sh/) on 2026-12-01. Each one was read in full and scanned for embedded commands and prompt-injection text before copying.

### Considered, not installed

| Skill | Reason |
|---|---|
| `create-architectural-decision-record`, `devops-rollout-plan` (awesome-copilot) | Already covered by the built-in `engineering:architecture` and `engineering:deploy-checklist`; overlapping skills make triggering ambiguous |
| `multi-stage-dockerfile` (awesome-copilot) | Generic, and partly conflicts with our design (suggests Alpine; no multi-arch). `multiarch-container-images` covers it |
| `spring-boot-testing`, `threat-model-analyst` (awesome-copilot) | Large (3–5k lines); vet before adopting if Spring slice tests or a formal threat model become needed |
| Harness, Kubernetes RBAC, Helm skills | None existed in the catalog, hence the project skills above |

## Changelog

- 2026-12-01: Initial set: 6 project skills and 4 vetted third-party skills.
- 2026-12-01: Added `devops-architect`. Updated `harness-cicd` (account-scope shared resources, two generated pipelines, unique image tags), `k8s-delegate-least-privilege` (account/project profiles), `multiarch-container-images` (tagging), `interview-demo-delivery` (two-delegate story) and `harness-access-design` (phase 2 status). Used `java-springboot` (typed `@ConfigurationProperties`, record DTOs) and `java-junit` (same MockMvc style, no weakened tests) for the delegate-aware response.
- 2026-12-01: First real Harness run. Lessons added to `harness-cicd` (REST API calls, `K8sRollingDeploy`, GitHub connector `repoName`, CI env vars, log retrieval), `k8s-delegate-least-privilege` (plugin download race) and `java-junit/LOCAL.md` (pin properties against CI env vars).
- 2026-12-02: `account-delegate-demo` deployed successfully (run #4). Lessons: Docker Hub token needs Read & Write (`multiarch-container-images`); CD needs the full-featured delegate image, not 3.x (`k8s-delegate-least-privilege`).
- 2026-12-02: Build optimization (parallel builds + registry cache: 376 s → 160 s) and Trivy scanning added. Lessons in `multiarch-container-images`, `harness-cicd`, `interview-demo-delivery` and `java-springboot/LOCAL.md`.
- 2026-12-07: `project-delegate-demo` deployed successfully in Org_A / demo_java_build (run #5). Lessons: starved minikube nodes and delegate probes (`k8s-delegate-least-privilege`), project-scoped delegate token via API and deploy failure diagnosis (`harness-cicd`), approval expiry after 60 minutes.
