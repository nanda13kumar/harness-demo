# Demo script (about 20 minutes)

The story: **the same app, two delegate scopes.** It shows how a customer chooses between convenience (account-level) and isolation (project-level), and that least privilege goes all the way down to Kubernetes.

## Before the call (about 30 minutes ahead)

1. Cluster, namespaces and delegates:
   ```bash
   minikube start
   ./scripts/demo-env.sh create account && ./scripts/demo-env.sh create project
   ./scripts/demo-env.sh status account     # cluster-admin warning: that's the point to make
   ./scripts/demo-env.sh status project     # "yes" only for its own namespace
   # a delegate crash-looping on DNS after a restart: delete its pod
   ```
   Keep the Mac awake for the whole session (`caffeinate -d` in a spare terminal): sleep/wake makes the delegates miss health checks and restart. Check `kubectl get pods -n harness -n harness-delegate-project` shows 0 recent restarts.
   In Harness, check that both delegates show **Connected**: Account Settings → Delegates, and Project demo-java-build → Project Settings → Delegates.
2. Run both pipelines once (`ubuntu`, `v1`) and approve the project one. **Be at the screen when the run reaches the approval stage (about 3 minutes in): Harness expires a waiting approval after 60 minutes** (two unattended runs expired this way). This warms the build and leaves healthy releases to roll back to.
3. Open these tabs:
   - both pipelines
   - Account Settings → Delegates, and the project's Delegates page
   - the GitHub repo
   - Docker Hub tags
4. Browser access: run `minikube tunnel` in its own terminal (keep it open), then `./scripts/local-dns.sh check`. Both names should return HTTP 200.
5. Open **http://account-app.nandakumar.com/** and **http://project-app.nandakumar.com/** in browser tabs, and start a terminal that watches both:
   ```bash
   while true; do for h in account-app project-app; do curl -s http://$h.nandakumar.com/ | jq -c '{app,version,os,delegate}'; done; echo; sleep 2; done
   ```

## 1. Architecture (3 minutes)

Use the README diagram. Points to make:
- **Shared at account level, used with the `account.` prefix:** GitHub and Docker Hub connectors, secrets and step templates. One definition, reused by both projects.
- **What a delegate's scope decides:** which pipelines can *send work* to it.
  - The account delegate can be used by any project.
  - The project delegate can only be used inside `demo_java_build`. Its connector is invisible elsewhere.
- **What a delegate's Kubernetes service account decides:** what it can *do* once it has the work.
  - Show `demo-env.sh status account`: `cluster-admin`, yes to everything.
  - Then `status project`: one namespace only.
  - **Least privilege needs both layers.**

## 2. Pipeline walkthrough (3 minutes)

- **The two pipelines are generated from one definition.** The only differences are the app name, delegate variables, Kubernetes connector, and the Approval stage.
- **Build:** unit tests (Tests tab), then **one account-level step template used twice** (Ubuntu and CentOS). That's the bonus exercise.
- **Deploy:** rolling deployment, then the smoke-test template, with automatic rollback on failure.

## 3. Live run (6 minutes)

Run **project-delegate-demo** with `os_variant=centos` and `app_version=v2`. While it runs:
- **Build log:** `imagetools inspect` lists the amd64 and arm64 digests. The tag `project-delegate-demo-<n>-centos` is unique per pipeline.
- **Approval:** the run pauses for sign-off. It's approved by the project's built-in group for now; this becomes a tech-lead group once licensed.
- **Deploy:** in the curl loop, the project app switches to `v2 / CentOS Stream 9` with zero errors. Its `delegate` block says `project / harness-demo-project-delegate`. The account app beside it is untouched and says `account / harness-delegate`.

## 4. Failure and rollback (3 minutes)

**Run pipeline → Select stages → Deploy to Minikube only**, with `app_version=v3`.
1. The new tag doesn't exist, so the new pods go into `ImagePullBackOff`.
2. Old pods keep serving (`maxUnavailable: 0`).
3. The step times out after 5 minutes, then **Rolling Rollback** runs.

## 5. Isolation proof (2 minutes)

```bash
# The project delegate can't touch the account app's namespace:
kubectl scale deploy/account-delegate-demo -n account-delegate-demo --replicas=3 \
  --as=system:serviceaccount:harness-delegate-project:harness-demo-project-delegate   # Forbidden
```

In Harness: `default_project` has no way to select `minikube_project_delegate`.

## 6. Wrap-up (3 minutes)

What changes for an enterprise (see the `devops-architect` skill and RBAC.md):
- **Delegates:** placed per network zone and environment, at org scope, never `cluster-admin`.
- **Production separation:** Production environment type, an approval with `disallowPipelineExecutor`, and OPA policies.
- **Access:** custom roles and resource groups for developers, tech leads and DevOps. This needs the paid tier, and it's ready in RBAC.md.
- **Harness as code:** orgs, projects and access managed with the Terraform provider; groups synced from the identity provider (SCIM).

## After the demo

```bash
./scripts/demo-env.sh delete project && ./scripts/demo-env.sh delete account
```
