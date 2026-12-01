# Demo script (about 15 minutes)

## Before the call (about 30 minutes ahead)

1. Start the cluster and check the delegate:
   ```bash
   ../minikube-cluster.sh start                  # or: minikube start
   ./scripts/demo-env.sh create                  # creates ns "demo", checks the delegate
   # if the delegate is crash-looping on DNS:
   kubectl delete pod -n harness -l harness.io/name=harness-delegate
   ```
   In Harness, check that the delegate shows **Connected** under **Account Settings → Delegates**.
2. Run the pipeline once (`ubuntu`, `v1`). This warms the build and leaves a healthy release to roll back to.
3. Open these tabs:
   - Harness pipeline studio
   - the latest execution
   - the Templates page
   - the GitHub repo
   - Docker Hub tags (`hub.docker.com/r/nanda13kumar/demo-service/tags`)
4. Start a terminal that watches the live service:
   ```bash
   kubectl port-forward -n demo svc/demo-service 8080:80 >/dev/null &
   while true; do curl -s localhost:8080/; echo; sleep 1; done
   ```
   `port-forward` attaches to a single pod. To see responses spread across pods, use `minikube service demo-service -n demo --url` and curl that URL instead.

## 1. Architecture (2 minutes)

Use the diagram in the [README](../README.md). Points to make:
- **Everything is code in one repo:** the app, the Kubernetes manifests, the pipeline, templates, service, environment and infrastructure. The pipeline is stored with Git Experience.
- **CI runs on Harness Cloud, so there are no build servers to manage. CD runs through a delegate inside the cluster.** The delegate only makes outbound HTTPS calls, so the laptop needs no open firewall ports. The same pattern works for private EKS or AKS clusters.
- **One Dockerfile produces 4 images** (2 OS bases × 2 CPU architectures), published as 2 multi-arch tags.

## 2. Pipeline walkthrough (3 minutes)

Open the pipeline studio and click through:
- **Build stage:** unit tests with JUnit reports, then the **same step template used twice**, once with `TARGET=ubuntu` and once with `TARGET=centos`. This is the bonus exercise. Open the template and show that the inputs are runtime parameters and the template is versioned (`v1`).
- **Deploy stage:** the service (manifests from GitHub plus a Docker Hub artifact), the `dev` environment, the `minikube` infrastructure, a rolling deployment, the **smoke test template**, and a **rollback** failure strategy.
- **Runtime inputs:** `os_variant` and `app_version`.

## 3. Live run: a new version on a different OS (5 minutes)

Run with `os_variant=centos` and `app_version=v2`.

While it runs, point out:
- **Tests tab:** 5 JUnit tests.
- **Build log:** `docker buildx imagetools inspect` lists `linux/amd64` and `linux/arm64` digests. Maven runs once at native speed and only the OS layer is emulated.
- **Docker Hub:** the new `<build#>-ubuntu` and `<build#>-centos` tags appear.
- **Deploy:** the rolling update replaces pods one at a time (`maxUnavailable: 0`). In the curl loop, responses switch from `v1 / Ubuntu` to `v2 / CentOS Stream 9` without any errors. That's a zero-downtime rollout.
- **Smoke Test:** runs on the delegate and calls the in-cluster Service URL. It passes only once `"version":"v2"` is served.
- **`"arch":"aarch64"`:** the ARM nodes pulled the arm64 image from the same tag automatically.

## 4. Failure and automatic rollback (3 minutes)

**Run pipeline → Select stages → Deploy to Minikube only**, with `app_version=v3`.

No Build stage runs, so the tag `<new build#>-ubuntu` doesn't exist:
1. The new pods go into `ImagePullBackOff`. Because of `maxUnavailable: 0`, the old `v2` pods keep serving, and the curl loop never breaks.
2. Rolling Deployment times out after 5 minutes.
3. The failure strategy triggers **Rolling Rollback**, and Harness reverts to the last successful release.

The point to make: a bad artifact never causes an outage, and recovery needs nobody to act.

You can skip the wait by showing a rollback from an earlier run instead.

## 5. Wrap-up (2 minutes)

How this extends to a real setup:
- **Triggers:** run the pipeline on every push to `main`.
- **Environments:** add `qa` and `prod`, with a Harness Approval step before prod.
- **Promotion:** promote the same image tag between environments instead of rebuilding.
- **Deployment strategies:** Canary or Blue-Green steps, plus Continuous Verification against metrics.
- **Shared templates:** move the step templates to account level so every team reuses them.
- **Policy as code:** OPA policies such as "images must come from approved registries".

## After the demo

```bash
./scripts/demo-env.sh delete    # drains pods, then removes the "demo" namespace
```
