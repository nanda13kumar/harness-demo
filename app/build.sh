#!/usr/bin/env bash
# Builds the demo-service image for Ubuntu and CentOS with docker buildx.
#
#   ./build.sh                                   # local build for this machine's arch, loaded into Docker
#   PUSH=true TAG=1.0.0 ./build.sh
#                                                # amd64 + arm64 manifest lists, pushed to the registry
#
# Tags produced:
#   ${IMAGE}:${TAG}-ubuntu   ${IMAGE}:${TAG}-centos   ${IMAGE}:${TAG} (same as -ubuntu)
set -euo pipefail

IMAGE="${IMAGE:-docker.io/nanda13kumar/demo-service}"
TAG="${TAG:-1.0.0}"
PUSH="${PUSH:-false}"
PLATFORMS="${PLATFORMS:-linux/amd64,linux/arm64}"
BUILDER="${BUILDER:-multiarch-builder}"

cd "$(dirname "$0")"

# The docker-container driver is required for multi-platform builds
if ! docker buildx inspect "$BUILDER" >/dev/null 2>&1; then
  echo "Creating buildx builder '$BUILDER'"
  docker buildx create --name "$BUILDER" --driver docker-container --bootstrap >/dev/null
fi

if [[ "$PUSH" == "true" ]]; then
  OUTPUT=(--platform "$PLATFORMS" --push)
else
  # --load can only hold a single platform, so local builds use the host arch
  OUTPUT=(--load)
fi

for OS in ubuntu centos; do
  TAGS=(-t "${IMAGE}:${TAG}-${OS}")
  [[ "$OS" == "ubuntu" ]] && TAGS+=(-t "${IMAGE}:${TAG}")

  echo "==> Building ${IMAGE}:${TAG}-${OS} (push=${PUSH})"
  docker buildx build --builder "$BUILDER" --target "$OS" "${TAGS[@]}" "${OUTPUT[@]}" .
done

echo "Done."
