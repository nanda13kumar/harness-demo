---
name: interview-demo-delivery
description: Prepare, rehearse and deliver a live technical demo for a hiring panel (Harness Implementation Engineer lab) - story arc, timing, talk track, pre-warming, failure-proofing, persona switching, and likely panel questions with crisp answers. Use when editing docs/DEMO.md or docs/LAB-NOTES.md, planning the presentation, or practicing answers about design decisions.
---

# Interview demo delivery

The panel is assessing an **implementation engineer**:
- Can you get a customer from zero to a working, governed pipeline?
- Can you explain *why* each decision was made?
- Can you diagnose problems calmly?

Every segment should show one of those.

## Story arc (about 20 minutes, matches docs/DEMO.md)

The theme is **the same app, two delegate scopes**: convenience (account) versus isolation (project), with least privilege at both the Harness layer and the Kubernetes layer.

1. **Architecture (3 minutes).** One diagram. Shared account resources, two projects, two delegates. Run `demo-env.sh status account` (cluster-admin) and then `status project` (one namespace).
2. **Pipeline walkthrough (3 minutes).** One definition generates two pipelines. The step template is reused for each OS.
3. **Live run (6 minutes).** The project pipeline runs, gets approved, and the curl loop shows its `delegate` block next to the untouched account app.
4. **Live failure (3 minutes).** A bad artifact leads to automatic rollback, and traffic never breaks.
5. **Isolation proof (2 minutes).** A Forbidden cross-namespace attempt, and the project connector being invisible from `default_project`.
6. **Wrap-up (3 minutes).** The enterprise version (`devops-architect` skill, RBAC.md phase 2).

## Failure-proofing checklist (T-30 minutes)

- [ ] minikube up; `scripts/demo-env.sh status` shows the delegate Ready and the expected permission check
- [ ] Delegate **Connected** in Harness (Org Settings → Delegates)
- [ ] One warm run done (the build cache is hot and there's a healthy release to roll back to)
- [ ] Browser profiles logged in: admin, developer, tech lead, DevOps
- [ ] `minikube tunnel` running in its own terminal. `scripts/local-dns.sh check` shows HTTP 200 for `account-app` and `project-app.nandakumar.com`
- [ ] Browser tabs open on the app URLs (realistic hostnames, not `localhost:port`)
- [ ] Curl loop running in a visible terminal; font size increased
- [ ] **Fallback:** screenshots or a recording of a full successful run, in case Harness Cloud or the network fails
- [ ] Notifications off; unrelated tabs closed

## Talk-track principles

- **Lead with the why.** "The delegate makes only outbound calls, so the customer opens no inbound firewall ports" is better than "this is the delegate".
- **Narrate while waiting.** Never stay silent during a build; use the time for the Tests tab, the template, or Docker Hub tags.
- **Own the issues you hit.** Tell the delegate DNS crash-loop story as a diagnosis example: symptom, hypothesis, evidence, fix.
- **Say what's unverified or simplified** before someone asks (for example, minikube standing in for EKS, or a single `dev` environment).

## Likely panel questions (keep the answers to 2–3 sentences)

| Question | Core of the answer |
|---|---|
| Account or project delegate: which would you recommend? | Scope = who can send it work, and the Kubernetes service account = what it can do. Account is fine for a small shared platform, *if* its Kubernetes rights are tight. Project gives isolation but sprawls at scale. Enterprise default: org-level delegates per environment or network zone. |
| Why does the account delegate still have cluster-admin? | Deliberately kept as the Harness default, for contrast. The fix is one deleted ClusterRoleBinding, because the namespace Role is already there. |
| How would this work for 300 developers? | Orgs by business unit, projects by team, delegates by network zone. Groups synced from the identity provider, custom roles, Terraform-managed. Golden templates enforced by OPA. |
| Why buildx in a Run step instead of the built-in Build and Push step? | Explicit multi-platform builds and Dockerfile target control, and the manifest is visible in the log. The trade-off is more script to maintain, which is why it's wrapped in a versioned template. |
| The build is slow: is it the delegate? How would you size delegates on EKS/AKS/GKE? | No: CI runs on Harness Cloud and the delegate only does CD (about 17% of the run). The build was slow because of sequential image builds and QEMU-emulated arm64 layers; parallel steps plus a registry cache gave 376 s → 160 s. Delegate sizing guidance is in docs/PERFORMANCE-AND-SECURITY.md §3: 2+ replicas, 0.5–1 vCPU and 2 GiB each, a dedicated node pool, workload identity, namespace-scoped RBAC. |
| Which security scanners did you integrate? | Trivy (container image) via Harness's built-in STO step, gating on CRITICAL. It found real Tomcat and Spring CVEs in the first run. Sonar, Snyk and Mend are the same step shape; they just need an account token. |
| What if the delegate goes down? | Deployments queue and fail. Run 2+ replicas behind the same selector, monitor its `/health` probe, and use the auto-upgrader. |
| How do you stop a developer deploying to production? | Resource group restricted to Pre-Production environments, plus an approval with `disallowPipelineExecutor`, plus OPA. |
| Secrets handling? | Org-level secrets the developer can't view; at enterprise scale, an external secret manager. The delegate token never touches disk. |

## Lessons learned

- 2026-12-01: The lab brief asks for screenshots and notes as you go. `docs/LAB-NOTES.md` has a checklist per exercise; tick items as they're captured.
