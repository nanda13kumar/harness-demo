#!/usr/bin/env bash
# demo-env.sh - prepare or tear down the demo namespace on the minikube cluster.
#
# Usage: ./scripts/demo-env.sh <create|delete|status>
#   create : create the demo namespace (idempotent) and check the Harness delegate
#   delete : gracefully remove the demo namespace:
#              1. scale workloads to 0 so pods get SIGTERM and finish in-flight requests
#              2. wait for pods to terminate
#              3. delete the namespace and wait until it is fully gone
#   status : show what is running in the demo namespace
#
# Optional env overrides:
#   NAMESPACE (default: demo)       - must match the Harness infrastructure definition
#   KUBE_CONTEXT (default: minikube) - pinned so the script never touches another cluster
#   TIMEOUT (default: 120s)          - wait limit for pod termination / namespace deletion

set -euo pipefail

NAMESPACE="${NAMESPACE:-demo}"
KUBE_CONTEXT="${KUBE_CONTEXT:-minikube}"
TIMEOUT="${TIMEOUT:-120s}"
DELEGATE_NAMESPACE="harness"
DELEGATE_SELECTOR="harness.io/name=harness-delegate"

# Namespaces this script must never delete
PROTECTED_NAMESPACES="default kube-system kube-public kube-node-lease harness kubernetes-dashboard"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') [$1] $2"; }

usage() {
  echo "Usage: $0 <create|delete|status>"
  exit 1
}

# kubectl pinned to the demo cluster context
k() { kubectl --context "${KUBE_CONTEXT}" "$@"; }

require() {
  command -v "$1" >/dev/null 2>&1 || { log ERROR "'$1' not found in PATH"; exit 1; }
}

check_cluster() {
  if ! k cluster-info >/dev/null 2>&1; then
    log ERROR "Cluster '${KUBE_CONTEXT}' is not reachable. Start it first (minikube start / ./minikube-cluster.sh start)"
    exit 1
  fi
}

namespace_exists() { k get namespace "${NAMESPACE}" >/dev/null 2>&1; }

# Warn (don't fail) if the delegate is down: create still succeeds, but deploys won't
check_delegate() {
  local ready
  ready=$(k get pods -n "${DELEGATE_NAMESPACE}" -l "${DELEGATE_SELECTOR}" \
    -o jsonpath='{.items[*].status.containerStatuses[0].ready}' 2>/dev/null || true)
  if [[ "${ready}" == *true* ]]; then
    log INFO "Harness delegate is Ready in namespace '${DELEGATE_NAMESPACE}'"
  else
    log WARN "Harness delegate is not Ready. If it is crash-looping on DNS after a restart, run:"
    log WARN "  kubectl delete pod -n ${DELEGATE_NAMESPACE} -l ${DELEGATE_SELECTOR}"
  fi
}

create_env() {
  if namespace_exists; then
    log INFO "Namespace '${NAMESPACE}' already exists, nothing to create"
  else
    log INFO "Creating namespace '${NAMESPACE}'"
    # apply keeps it idempotent; labels make demo resources easy to find
    k apply -f - <<EOF
apiVersion: v1
kind: Namespace
metadata:
  name: ${NAMESPACE}
  labels:
    app.kubernetes.io/part-of: harness-demo
    app.kubernetes.io/managed-by: demo-env-script
EOF
  fi
  k get namespace "${NAMESPACE}"
  check_delegate
  log INFO "Ready. Run the Harness pipeline to deploy demo-service into '${NAMESPACE}'"
}

delete_env() {
  if [[ " ${PROTECTED_NAMESPACES} " == *" ${NAMESPACE} "* ]]; then
    log ERROR "Refusing to delete protected namespace '${NAMESPACE}'"
    exit 1
  fi
  if ! namespace_exists; then
    log INFO "Namespace '${NAMESPACE}' does not exist, nothing to delete"
    return 0
  fi

  # 1. Scale down first: pods receive SIGTERM and Spring Boot drains in-flight requests
  #    (server.shutdown=graceful) before the namespace and Services disappear
  local workloads
  workloads=$(k get deployments,statefulsets -n "${NAMESPACE}" -o name 2>/dev/null || true)
  if [[ -n "${workloads}" ]]; then
    log INFO "Scaling workloads to 0 for a graceful shutdown"
    # shellcheck disable=SC2086  # word splitting of the resource list is intended
    k scale -n "${NAMESPACE}" --replicas=0 ${workloads}
  fi

  # 2. Wait for pods to finish terminating (bounded by their terminationGracePeriodSeconds)
  if [[ -n "$(k get pods -n "${NAMESPACE}" -o name 2>/dev/null)" ]]; then
    log INFO "Waiting up to ${TIMEOUT} for pods to terminate"
    k wait pods --all -n "${NAMESPACE}" --for=delete --timeout="${TIMEOUT}" \
      || log WARN "Some pods are still terminating, continuing with namespace deletion"
  fi

  # 3. Delete the namespace and block until Kubernetes has removed everything in it
  log INFO "Deleting namespace '${NAMESPACE}'"
  k delete namespace "${NAMESPACE}" --wait=false
  if k wait namespace "${NAMESPACE}" --for=delete --timeout="${TIMEOUT}" 2>/dev/null \
     || ! namespace_exists; then
    log INFO "Namespace '${NAMESPACE}' deleted"
  else
    log ERROR "Namespace '${NAMESPACE}' is still terminating after ${TIMEOUT}. Remaining resources:"
    k api-resources --verbs=list --namespaced -o name \
      | xargs -n1 kubectl --context "${KUBE_CONTEXT}" get -n "${NAMESPACE}" --ignore-not-found -o name 2>/dev/null || true
    log ERROR "Check finalizers: kubectl get namespace ${NAMESPACE} -o yaml"
    exit 1
  fi
}

status_env() {
  if ! namespace_exists; then
    log INFO "Namespace '${NAMESPACE}' does not exist (run: $0 create)"
  else
    k get namespace "${NAMESPACE}"
    k get deployments,pods,services -n "${NAMESPACE}" -o wide
  fi
  check_delegate
}

main() {
  [[ $# -eq 1 ]] || usage
  require kubectl
  check_cluster

  case "$1" in
    create) create_env ;;
    delete) delete_env ;;
    status) status_env ;;
    *)      usage ;;
  esac
}

main "$@"
