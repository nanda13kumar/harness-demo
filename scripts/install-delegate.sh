#!/usr/bin/env bash
# install-delegate.sh - install / uninstall the project-level "harness-demo-project-delegate".
#
# Usage: ./scripts/install-delegate.sh <install|uninstall|status>
#
# install needs:
#   HARNESS_ACCOUNT_ID      - your account ID (in the Harness URL after /account/)
#   HARNESS_DELEGATE_TOKEN  - token from project harness-demo -> Project Settings -> Delegates -> Tokens.
#                             Prompted for (hidden input) if not set; never written to disk.
#
# Optional env overrides: KUBE_CONTEXT (default minikube), DELEGATE_IMAGE

set -euo pipefail

KUBE_CONTEXT="${KUBE_CONTEXT:-minikube}"
DELEGATE_IMAGE="${DELEGATE_IMAGE:-us-docker.pkg.dev/gar-prod-setup/harness-public/harness/delegate:3.9.0}"
NAMESPACE="harness-delegate-project"
NAME="harness-demo-project-delegate"
MANIFEST="$(cd "$(dirname "$0")/.." && pwd)/delegate/project-delegate.yaml"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') [$1] $2"; }
usage() { echo "Usage: $0 <install|uninstall|status>"; exit 1; }
k() { kubectl --context "${KUBE_CONTEXT}" "$@"; }

install_delegate() {
  [[ -n "${HARNESS_ACCOUNT_ID:-}" ]] || { log ERROR "Set HARNESS_ACCOUNT_ID"; exit 1; }
  if [[ -z "${HARNESS_DELEGATE_TOKEN:-}" ]]; then
    read -r -s -p "Project-level delegate token: " HARNESS_DELEGATE_TOKEN; echo
  fi
  [[ -n "${HARNESS_DELEGATE_TOKEN}" ]] || { log ERROR "Empty token"; exit 1; }

  log INFO "Applying namespace, service account and deployment (${DELEGATE_IMAGE})"
  sed -e "s#__DELEGATE_IMAGE__#${DELEGATE_IMAGE}#" \
      -e "s#__HARNESS_ACCOUNT_ID__#${HARNESS_ACCOUNT_ID}#" "${MANIFEST}" \
    | k apply -f - --dry-run=client -o name >/dev/null   # fail fast on a bad render

  # Namespace must exist before the Secret; token goes straight from memory to the API
  k create namespace "${NAMESPACE}" --dry-run=client -o yaml | k apply -f - >/dev/null
  k create secret generic "${NAME}-token" -n "${NAMESPACE}" \
      --from-literal=HARNESS_DELEGATE_TOKEN="${HARNESS_DELEGATE_TOKEN}" \
      --dry-run=client -o yaml | k apply -f - >/dev/null
  sed -e "s#__DELEGATE_IMAGE__#${DELEGATE_IMAGE}#" \
      -e "s#__HARNESS_ACCOUNT_ID__#${HARNESS_ACCOUNT_ID}#" "${MANIFEST}" | k apply -f -
  # Pick up a changed token on re-install
  k rollout restart deployment "${NAME}" -n "${NAMESPACE}" >/dev/null

  log INFO "Waiting for the delegate to register (up to 5 minutes)"
  if k rollout status deployment "${NAME}" -n "${NAMESPACE}" --timeout=300s; then
    k logs -n "${NAMESPACE}" "deploy/${NAME}" --tail=200 | grep -m1 "registered delegate successfully" \
      && log INFO "Registered. Check project harness-demo -> Project Settings -> Delegates for '${NAME}'"
  else
    log ERROR "Delegate not ready. Logs: kubectl logs -n ${NAMESPACE} deploy/${NAME}"
    exit 1
  fi
  log INFO "Next: ./scripts/demo-env.sh create project   (grants the delegate access to its namespace)"
}

uninstall_delegate() {
  log INFO "Deleting namespace '${NAMESPACE}' (delegate, service account, token secret)"
  k delete namespace "${NAMESPACE}" --ignore-not-found --wait=true --timeout=660s
  log INFO "Done. Also remove '${NAME}' in Harness: project harness-demo -> Project Settings -> Delegates"
}

status_delegate() {
  k get deployment,pods -n "${NAMESPACE}" 2>/dev/null || log INFO "Delegate not installed"
}

main() {
  [[ $# -eq 1 ]] || usage
  command -v kubectl >/dev/null || { log ERROR "kubectl not found"; exit 1; }
  case "$1" in
    install)   install_delegate ;;
    uninstall) uninstall_delegate ;;
    status)    status_delegate ;;
    *)         usage ;;
  esac
}

main "$@"
