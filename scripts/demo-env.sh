#!/usr/bin/env bash
# demo-env.sh - prepare or tear down a demo app namespace on the minikube cluster.
#
# Usage: ./scripts/demo-env.sh <create|delete|status> <account|project|golden>
#   profile account : namespace account-delegate-demo, deployed by the existing
#                     account-level delegate "harness-delegate" (ns harness, SA default)
#   profile golden  : namespaces golden-staging, golden-us-east-prod, golden-eu-west-prod for the
#                     account-golden-pipeline (also deployed by the account-level delegate)
#   profile project : namespace project-delegate-demo, deployed by the project-level
#                     delegate "harness-demo-project-delegate" (ns harness-delegate-project)
#
#   create : create the namespace (idempotent) and grant the profile's delegate
#            deploy rights in THIS namespace only (Role + RoleBinding), plus
#            read access to this one Namespace object (needed by Harness' namespace check)
#   delete : gracefully remove the demo namespace:
#              1. scale workloads to 0 so pods get SIGTERM and finish in-flight requests
#              2. wait for pods to terminate
#              3. delete the namespace (its Role/RoleBinding go with it) and the
#                 cluster-scoped namespace-reader grant
#   status : show what is running in the namespace and what the delegate may do
#
# Optional env overrides:
#   KUBE_CONTEXT (default: minikube) - pinned so the script never touches another cluster
#   TIMEOUT (default: 120s)          - wait limit for pod termination / namespace deletion

set -euo pipefail

KUBE_CONTEXT="${KUBE_CONTEXT:-minikube}"
TIMEOUT="${TIMEOUT:-120s}"

# Namespaces this script must never delete
PROTECTED_NAMESPACES="default kube-system kube-public kube-node-lease harness harness-delegate-project kubernetes-dashboard"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') [$1] $2"; }

usage() {
  echo "Usage: $0 <create|delete|status> <account|project|golden>"
  exit 1
}

# Each profile = one demo app, its namespace, and the delegate that deploys it.
# Must match the Harness infrastructure definitions and k8s connectors in .harness/.
load_profile() {
  case "$1" in
    account)
      NAMESPACES=(account-delegate-demo dev-account-delegate-demo)   # release + dev (temp preview namespaces are created by the pipeline)
      DELEGATE_NAMESPACE="harness"
      DELEGATE_SA="default"                      # as installed by the Harness-generated manifest
      DELEGATE_SELECTOR="harness.io/name=harness-delegate"
      ;;
    project)
      NAMESPACES=(project-delegate-demo dev-project-delegate-demo)
      DELEGATE_NAMESPACE="harness-delegate-project"
      DELEGATE_SA="harness-demo-project-delegate"
      DELEGATE_SELECTOR="harness.io/name=harness-demo-project-delegate"
      ;;
    golden)
      # one namespace per stage / "region" of the golden pipeline (names = infrastructure names)
      NAMESPACES=(golden-staging golden-us-east-prod golden-eu-west-prod)
      DELEGATE_NAMESPACE="harness"
      DELEGATE_SA="default"
      DELEGATE_SELECTOR="harness.io/name=harness-delegate"
      ;;
    *) usage ;;
  esac
  DELEGATE_USER="system:serviceaccount:${DELEGATE_NAMESPACE}:${DELEGATE_SA}"
}

# Select one namespace of the profile; the grant name is per namespace
use_namespace() {
  NAMESPACE="$1"
  NS_READER="harness-delegate-ns-reader-${NAMESPACE}"   # cluster-scoped grant, one per namespace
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
    log INFO "Harness delegate (${DELEGATE_SELECTOR}) is Ready in namespace '${DELEGATE_NAMESPACE}'"
  else
    log WARN "Harness delegate (${DELEGATE_SELECTOR}) is not Ready in '${DELEGATE_NAMESPACE}'."
    log WARN "If it is crash-looping on DNS after a restart: kubectl delete pod -n ${DELEGATE_NAMESPACE} -l ${DELEGATE_SELECTOR}"
  fi
}

# Least-privilege grant: everything Harness needs for a rolling deploy/rollback of this
# app, in this namespace only. No namespace creation, no access to other namespaces.
apply_delegate_rbac() {
  log INFO "Granting '${DELEGATE_USER}' deploy rights in namespace '${NAMESPACE}' only"
  k apply -f - <<EOF
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: harness-deployer
  namespace: ${NAMESPACE}
rules:
  # Workloads Harness applies, scales and rolls back
  - apiGroups: ["apps"]
    resources: ["deployments", "deployments/scale"]
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
  # Read-only: steady-state checks and rollout history
  - apiGroups: ["apps"]
    resources: ["replicasets"]
    verbs: ["get", "list", "watch"]
  - apiGroups: [""]
    resources: ["pods", "pods/log", "events"]
    verbs: ["get", "list", "watch"]
  - apiGroups: ["events.k8s.io"]
    resources: ["events"]
    verbs: ["get", "list", "watch"]
  # Services from the manifests; ConfigMaps/Secrets also hold Harness release history
  - apiGroups: [""]
    resources: ["services", "configmaps", "secrets"]
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
  # Hostname route (k8s/ingress.yaml)
  - apiGroups: ["networking.k8s.io"]
    resources: ["ingresses"]
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: harness-deployer
  namespace: ${NAMESPACE}
subjects:
  - kind: ServiceAccount
    name: ${DELEGATE_SA}
    namespace: ${DELEGATE_NAMESPACE}
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: Role
  name: harness-deployer
---
# Namespaces are cluster-scoped, so "may read the demo namespace" needs a ClusterRole,
# restricted by resourceNames to this single namespace.
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: ${NS_READER}
  labels:
    app.kubernetes.io/part-of: harness-demo
rules:
  - apiGroups: [""]
    resources: ["namespaces"]
    resourceNames: ["${NAMESPACE}"]
    verbs: ["get"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: ${NS_READER}
  labels:
    app.kubernetes.io/part-of: harness-demo
subjects:
  - kind: ServiceAccount
    name: ${DELEGATE_SA}
    namespace: ${DELEGATE_NAMESPACE}
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: ClusterRole
  name: ${NS_READER}
EOF
}

create_env() {
  if namespace_exists; then
    log INFO "Namespace '${NAMESPACE}' already exists"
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
  # Always (re)apply: keeps the grant in sync even if the namespace pre-existed
  apply_delegate_rbac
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
    k delete clusterrolebinding,clusterrole "${NS_READER}" --ignore-not-found >/dev/null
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

  # 3. Delete the namespace (Role/RoleBinding inside it go too) and the cluster-scoped grant
  log INFO "Deleting namespace '${NAMESPACE}'"
  k delete namespace "${NAMESPACE}" --wait=false
  k delete clusterrolebinding,clusterrole "${NS_READER}" --ignore-not-found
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

# Show a few allow/deny checks so the least-privilege setup is visible in the demo
show_delegate_permissions() {
  local check
  log INFO "Delegate permissions (${DELEGATE_USER}):"
  for check in \
      "create deployments -n ${NAMESPACE}" \
      "get namespace/${NAMESPACE}" \
      "create deployments -n default" \
      "get secrets -n kube-system" \
      "create namespaces" \
      "list nodes"; do
    # shellcheck disable=SC2086  # word splitting of the check is intended
    printf '  %-40s %s\n' "${check}" "$(k auth can-i ${check} --as="${DELEGATE_USER}" 2>/dev/null || true)"
  done
  # Flag delegates bound to cluster-admin (the Harness-generated manifest's default)
  if [[ "$(k auth can-i '*' '*' --all-namespaces --as="${DELEGATE_USER}" 2>/dev/null || true)" == "yes" ]]; then
    log WARN "This delegate has cluster-admin: the namespace Role above is redundant until that binding is removed."
  fi
}

status_env() {
  if ! namespace_exists; then
    log INFO "Namespace '${NAMESPACE}' does not exist (run: $0 create <profile>)"
  else
    k get namespace "${NAMESPACE}"
    k get deployments,pods,services -n "${NAMESPACE}" -o wide
  fi
  check_delegate
  show_delegate_permissions
}

main() {
  [[ $# -eq 2 ]] || usage
  load_profile "$2"
  require kubectl
  check_cluster

  local ns
  for ns in "${NAMESPACES[@]}"; do
    use_namespace "${ns}"
    case "$1" in
      create) create_env ;;
      delete) delete_env ;;
      status) status_env ;;
      *)      usage ;;
    esac
  done
}

main "$@"
