# demo-service (app)

See the [repo README](../README.md) for the Harness CI/CD pipeline.


A minimal Spring Boot 3.5 / Java 21 microservice for CI/CD demos.

It returns its **app name**, **version**, **hostname** (the pod name in Kubernetes), **base OS**, **CPU architecture**, **start time**, and **which Harness delegate deployed it** (scope and name, plus the org, project, pipeline and build), so you can see which version, which pod and which architecture answered a request. This makes rollouts and multi-arch deploys visible.

## Architecture

```
src/main/java/com/example/demo/
├── DemoApplication.java              # Spring Boot entry point (+ @ConfigurationPropertiesScan)
├── config/AppProperties.java         # typed deployment metadata (app.*), from env vars
├── runtime/RuntimeInfo.java          # hostname, OS, CPU arch, start time
├── api/HelloResponse.java            # response record (stable JSON field order)
└── controller/HelloController.java   # GET /
src/main/resources/application.properties   # port, APP_VERSION, probes, log format
src/test/java/.../HelloControllerTest.java  # GET / with and without Harness metadata, probes
src/test/java/.../RuntimeInfoTest.java      # os-release parsing
Dockerfile                            # multi-stage, multi-arch, ubuntu/centos targets
build.sh                              # docker buildx wrapper
```

| Endpoint | Purpose |
|---|---|
| `GET /` | `{"message","app","version","hostname","os","arch","startedAt","delegate":{scope,name},"deployment":{…}}` |
| `GET /actuator/health/liveness` | Kubernetes liveness probe |
| `GET /actuator/health/readiness` | Kubernetes readiness probe |
| `GET /actuator/health`, `/actuator/info` | General health and info |

| Env var | Default | Effect |
|---|---|---|
| `APP_NAME` | `demo-service` | Value of `app` in `GET /` |
| `APP_VERSION` | `v1` | Value of `version` in `GET /` |
| `DELEGATE_SCOPE`, `DELEGATE_NAME` | `none` | `delegate` block (set by the Harness pipeline) |
| `HARNESS_ORG`, `HARNESS_PROJECT`, `HARNESS_PIPELINE`, `HARNESS_EXECUTION_ID`, `BUILD_NUMBER` | `none` | `deployment` block |
| `JAVA_OPTS` | `-XX:MaxRAMPercentage=75.0` | Extra JVM flags |

## Docker image

The image supports two platforms and two OS bases:

| Target | Base | Java |
|---|---|---|
| `ubuntu` (default) | Ubuntu 24.04 (`eclipse-temurin:21-jre-noble`) | Temurin 21 JRE |
| `centos` | CentOS Stream 9 (`quay.io/centos/centos:stream9`) | OpenJDK 21 headless |

Both targets build for **linux/amd64** and **linux/arm64**.

How it works:
- **Build stage:** Maven runs on the *build* platform (`--platform=$BUILDPLATFORM`). The jar is architecture-independent, so it builds natively and isn't slowed down by QEMU emulation. Unit tests run here, so a failing test fails the image build.
- **Runtime stage:** only the selected OS base is built for each target architecture.
- **Security:** the app runs as a non-root user (UID 10001), so it works with `runAsNonRoot: true`.

## Prerequisites

- Docker with buildx (Docker Desktop has it built in)
- Optional, for building without Docker: JDK 21 and Maven 3.9+

## Build and run

### Local build (your machine's architecture)
```bash
./build.sh
# creates docker.io/nanda13kumar/demo-service:1.0.0-ubuntu, :1.0.0-centos, :1.0.0

docker run --rm -p 8080:8080 -e APP_VERSION=v2 docker.io/nanda13kumar/demo-service:1.0.0-ubuntu
docker run --rm -p 8080:8080 docker.io/nanda13kumar/demo-service:1.0.0-centos

curl localhost:8080/
curl localhost:8080/actuator/health/readiness
```

### Multi-arch build and push (amd64 + arm64)
A multi-platform image can't be loaded into the local Docker image store, so push it to a registry:
```bash
docker login
PUSH=true TAG=1.0.0 ./build.sh   # pushes to docker.io/nanda13kumar/demo-service
```

Check the manifest list:
```bash
docker buildx imagetools inspect docker.io/nanda13kumar/demo-service:1.0.0-centos
```

### Plain buildx commands (for a CI pipeline step)
```bash
docker buildx create --name multiarch-builder --driver docker-container --use
docker buildx build --platform linux/amd64,linux/arm64 --target ubuntu \
  -t docker.io/nanda13kumar/demo-service:1.0.0-ubuntu --push .
docker buildx build --platform linux/amd64,linux/arm64 --target centos \
  -t docker.io/nanda13kumar/demo-service:1.0.0-centos --push .
```

### Run a different architecture locally (QEMU emulation)
```bash
docker run --rm --platform linux/amd64 -p 8080:8080 docker.io/nanda13kumar/demo-service:1.0.0-centos
curl localhost:8080/   # "arch":"amd64"
```

### Without Docker
```bash
mvn clean package
java -jar target/app.jar
```

## Tests

```bash
mvn test
```
The tests cover `GET /` and both probe endpoints. They also run during every Docker build.

## Demo tips

- **Rolling or canary deploy:** deploy with `APP_VERSION=v1`, then switch to `v2`. Call `GET /` in a loop to watch traffic move over and `hostname` change between pods.
- **Multi-arch:** run the same tag on an ARM node and an x86 node, and `arch` shows `aarch64` or `amd64`.
- **Failed deploy / rollback:** point the readiness probe at a wrong path. The rollout stalls and the pipeline's verify or rollback step kicks in.
