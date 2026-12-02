# syntax=docker/dockerfile:1.7
#
# Multi-arch (linux/amd64, linux/arm64) image with two runtime bases:
#   --target ubuntu  -> Ubuntu 24.04 (Noble) + Eclipse Temurin 21 JRE   (default)
#   --target centos  -> CentOS Stream 9 + OpenJDK 21 headless
#
# The jar is platform-independent, so the build stage runs on the BUILD
# platform (native speed, no QEMU emulation) and is shared by both targets.

ARG MAVEN_IMAGE=maven:3.9.11-eclipse-temurin-21
ARG UBUNTU_IMAGE=eclipse-temurin:21-jre-noble
ARG CENTOS_IMAGE=quay.io/centos/centos:stream9

# ---------- Stage 1: build the jar (runs natively on the builder) ----------
FROM --platform=$BUILDPLATFORM ${MAVEN_IMAGE} AS build
WORKDIR /src

# Resolve dependencies first so this layer is cached between code changes.
# Deliberately NOT a BuildKit cache mount: mount contents are not exported to a registry
# cache, so every fresh CI VM would re-download all dependencies. As a normal layer it is
# exported with --cache-to type=registry and reused by the next run.
COPY pom.xml .
RUN mvn -B -q dependency:go-offline

COPY src ./src
# Tests run here by default, so a failing test fails the image build.
# CI already runs tests in a dedicated step and passes MVN_ARGS=-DskipTests.
ARG MVN_ARGS=""
RUN mvn -B package ${MVN_ARGS}

# ---------- Stage 2a: CentOS Stream 9 runtime ----------
FROM ${CENTOS_IMAGE} AS centos
RUN dnf install -y --setopt=install_weak_deps=False \
        java-21-openjdk-headless shadow-utils \
    && dnf clean all \
    && rm -rf /var/cache/dnf \
    && useradd --system --uid 10001 --no-create-home --shell /sbin/nologin app
WORKDIR /app
COPY --from=build --chown=10001:10001 /src/target/app.jar app.jar
USER 10001
EXPOSE 8080
# Respect container memory limits
ENV JAVA_OPTS="-XX:MaxRAMPercentage=75.0"
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/app.jar"]

# ---------- Stage 2b: Ubuntu runtime (last stage = default target) ----------
FROM ${UBUNTU_IMAGE} AS ubuntu
RUN useradd --system --uid 10001 --no-create-home --shell /usr/sbin/nologin app
WORKDIR /app
COPY --from=build --chown=10001:10001 /src/target/app.jar app.jar
USER 10001
EXPOSE 8080
ENV JAVA_OPTS="-XX:MaxRAMPercentage=75.0"
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/app.jar"]
