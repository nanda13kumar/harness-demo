---
name: multiarch-container-images
description: Build, change or debug the multi-architecture (linux/amd64 + linux/arm64), multi-OS (Ubuntu / CentOS Stream targets) container images for app/ with docker buildx and QEMU - Dockerfile stages, build.sh, the CI build template, Docker Hub pushes and manifest inspection. Use for any Dockerfile or image-build change, or when an image fails on one architecture.
---

# Multi-arch, multi-OS container images

## Dockerfile pattern (app/Dockerfile)

- **Build stage on `--platform=$BUILDPLATFORM`.** The jar doesn't depend on architecture, so Maven runs once at native speed. Only the small runtime stages run per target architecture, under QEMU when they don't match the host.
- **One runtime stage per OS, chosen with `--target`.**
  - `ubuntu`: `eclipse-temurin:21-jre-noble`
  - `centos`: `quay.io/centos/centos:stream9` plus `java-21-openjdk-headless`
  - The **last stage is the default target** (ubuntu).
- **Pinned base and builder image tags.** Base images are build args, so they can be overridden.
- **BuildKit cache mount** for `~/.m2`: `RUN --mount=type=cache,target=/root/.m2`.
- **Tests run inside `mvn package` by default.** CI passes `MVN_ARGS=-DskipTests` only because a dedicated test step ran just before. Never skip tests to make a failing build pass.
- **Non-root user with a fixed UID** (`USER 10001`, files owned via `COPY --chown`), so Kubernetes `runAsNonRoot` works.
- **`ENTRYPOINT ["sh","-c","exec java $JAVA_OPTS -jar ..."]`.** The `exec` keeps the JVM as PID 1, so SIGTERM triggers a graceful shutdown. `-XX:MaxRAMPercentage` respects the container's memory limit.

## Build rules

| Goal | Command |
|---|---|
| Local (host architecture), loaded into Docker | `./build.sh` (uses `--load`, which holds **one** platform only) |
| Multi-arch, pushed | `PUSH=true TAG=x ./build.sh` (`--platform linux/amd64,linux/arm64 --push`) |
| CI on an amd64 VM | `tonistiigi/binfmt --install arm64,amd64`, then a `docker-container` buildx builder (the default `docker` driver can't build multi-platform images) |

## Verify (evidence, not assumptions)

```bash
docker buildx imagetools inspect docker.io/nanda13kumar/demo-service:<tag>   # expect linux/amd64 AND linux/arm64
docker run --rm --platform linux/amd64 -p 18082:8080 <image>; curl localhost:18082/  # "arch":"amd64" under emulation
curl localhost:8080/   # "os" shows which target (Ubuntu 24.04 / CentOS Stream 9) is actually running
```

`unknown/unknown` entries in `imagetools inspect` are buildx provenance attestations, not broken platforms.

## Lessons learned

- 2026-12-02: **Build speed (measured on Harness Cloud, whole pipeline 376 s → 160 s).** The slow part was the arm64 variant of the CentOS image: `dnf install` under QEMU, 152 s.
  - Parallel builds in one `parallel:` group, with a single `buildx_prepare` step before them, cut the cold run to 280 s.
  - A registry cache cut each build to about 9 s on a warm run: `--cache-from type=registry,ref=<repo>:buildcache-<target> --cache-to type=registry,ref=...,mode=max,image-manifest=true,oci-mediatypes=true`. Docker Hub accepts this format.
  - Dependency download must be a normal Dockerfile layer, not `RUN --mount=type=cache`: mount contents aren't exported to the registry cache.
  - The next step is native arm64 build runners (no QEMU), then merging with `docker buildx imagetools create`.
  - The delegate is not in the build path (CI runs on Harness Cloud); say so when asked about build time.
- 2026-12-01: In Harness Cloud CI, the buildx and QEMU multi-arch build of both platforms completed in about 2 minutes. The push failed with `401 … access token has insufficient scopes`: `docker login` succeeds with a **read-only** Docker Hub token, and the push fails later. The token behind `account.harness_demo_account_dockerhub` must have **Read & Write** scope.

- 2026-12-01: Two pipelines push to one Docker Hub repository, so CI tags are `<app_name>-<build #>-<os>`. The shared template no longer pushes `latest-<os>`, because concurrent pipelines would overwrite it. Manual pushes use semantic versions (`PUSH=true TAG=1.1.0 ./build.sh`; 1.1.0 = delegate-aware response).
- 2026-11-30: There's no local JDK or Maven on this Mac. All Java builds and tests go through the Dockerfile's build stage. That's also the CI story: the same Dockerfile everywhere.
- 2026-11-30: Docker Desktop may be stopped. `open -a Docker` and wait for `docker info` before building.
- 2026-11-30: When running two test containers, give each an explicit, different host port. A port derived from the name length collided because "ubuntu" and "centos" are both 6 letters.
- 2026-11-30: The arm64 minikube nodes pull the arm64 variant of the same tag automatically. `"arch":"aarch64"` in the response proves it.
