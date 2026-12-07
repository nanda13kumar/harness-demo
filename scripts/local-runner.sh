#!/usr/bin/env bash
# local-runner.sh - Harness Docker Runner on this Mac, for CI stages with `runtime: Docker`.
#
# Flow: Harness -> account delegate (minikube) -> http://host.minikube.internal:3000 -> this runner
#       -> containers in Docker Desktop (steps without an image run directly on the Mac).
#
# SECURITY: the runner executes whatever it is asked to over plain HTTP, and the Harness docs show no
# authentication for it. Run it only while demoing, on a trusted network, and `stop` it afterwards.
#
# Usage: ./scripts/local-runner.sh <start|stop|status>

set -euo pipefail

VERSION="v0.1.32"
SHA256="47606d5b7284eccb85ce75c7e52ae0bc20bf4f6e2c2f6d70f2b447cb0f5d6c10"
URL="https://github.com/harness/harness-docker-runner/releases/download/${VERSION}/harness-docker-runner-darwin-arm64"
DIR="${HOME}/.harness/runner"
BIN="${DIR}/harness-docker-runner"
PID_FILE="${DIR}/runner.pid"
LOG_FILE="${DIR}/runner.log"
NS="harness"
DEPLOY="harness-delegate"
# DELEGATE_TAGS=macos-arm64 is required: Harness routes MacOS/Arm64 Docker builds only to that selector

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') [$1] $2"; }
running() { [[ -f "${PID_FILE}" ]] && kill -0 "$(cat "${PID_FILE}")" 2>/dev/null; }

download() {
  mkdir -p "${DIR}"
  [[ -x "${BIN}" ]] && return 0
  log INFO "Downloading runner ${VERSION}"
  curl -fsSL -o "${BIN}.tmp" "${URL}"
  # Refuse to run a binary that does not match the pinned checksum
  if ! echo "${SHA256}  ${BIN}.tmp" | shasum -a 256 -c - >/dev/null; then
    log ERROR "Checksum mismatch. Got: $(shasum -a 256 "${BIN}.tmp" | cut -d' ' -f1)"
    rm -f "${BIN}.tmp"; exit 1
  fi
  mv "${BIN}.tmp" "${BIN}"; chmod +x "${BIN}"
}

start() {
  download
  if running; then log INFO "Runner already running"; else
    (cd "${DIR}" && nohup "${BIN}" server >"${LOG_FILE}" 2>&1 & echo $! >"${PID_FILE}")
    sleep 3
    running || { log ERROR "Runner exited; see ${LOG_FILE}"; tail -20 "${LOG_FILE}"; exit 1; }
  fi
  log INFO "Pointing delegate ${NS}/${DEPLOY} at the runner (restarts the delegate pod)"
  kubectl -n "${NS}" set env "deploy/${DEPLOY}" RUNNER_URL=http://host.minikube.internal:3000 DELEGATE_TAGS=macos-arm64
  kubectl -n "${NS}" rollout status "deploy/${DEPLOY}" --timeout=300s
  status
}

stop() {
  if running; then kill "$(cat "${PID_FILE}")"; log INFO "Runner stopped"; else log INFO "Runner not running"; fi
  rm -f "${PID_FILE}"
}

status() {
  if running; then log INFO "Runner running (pid $(cat "${PID_FILE}"), log ${LOG_FILE})"; else log WARN "Runner not running"; fi
  # The check that matters: can the delegate pod reach the runner on the Mac?
  if kubectl -n "${NS}" exec "deploy/${DEPLOY}" -- curl -fsS -m 5 http://host.minikube.internal:3000/healthz; then
    echo; log INFO "Delegate can reach the runner"
  else
    log WARN "Delegate cannot reach the runner"
  fi
}

case "${1:-}" in
  start)  start ;;
  stop)   stop ;;
  status) status ;;
  *)      echo "Usage: $0 <start|stop|status>"; exit 1 ;;
esac
