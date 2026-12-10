#!/usr/bin/env bash
# local-dns.sh - make the demo apps reachable in the browser at http://<app>.nandakumar.com/
#
# nandakumar.com is not a real domain, so names resolve locally:
#   browser -> /etc/hosts (name -> 127.0.0.1) -> `minikube tunnel` (127.0.0.1:80/443)
#           -> NGINX ingress controller -> Ingress (by Host header) -> Service -> pods
#
# Why 127.0.0.1 and a tunnel: with the Docker driver on macOS the minikube IP (192.168.49.2)
# is not reachable from the Mac; `minikube tunnel` exposes the ingress on localhost instead.
#
# Usage: ./scripts/local-dns.sh <add|remove|check>
#   add    : add the hostnames to /etc/hosts (asks for your sudo password; idempotent)
#   remove : remove them again
#   check  : show DNS resolution, tunnel status and the HTTP response for each hostname
#
# Prerequisite (separate terminal, keep it running; it asks for sudo for ports 80/443):
#   minikube tunnel

set -euo pipefail

HOSTS_FILE="/etc/hosts"
MARK_BEGIN="# >>> harness-demo (scripts/local-dns.sh) >>>"
MARK_END="# <<< harness-demo <<<"
# One name per demo app; must match each pipeline's app_host variable
HOSTNAMES=(account-app.nandakumar.com dev-account-app.nandakumar.com project-app.nandakumar.com dev-project-app.nandakumar.com golden-staging.nandakumar.com golden-us-east-prod.nandakumar.com golden-eu-west-prod.nandakumar.com)

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') [$1] $2"; }
usage() { echo "Usage: $0 <add|remove|check>"; exit 1; }

has_block() { grep -qF "${MARK_BEGIN}" "${HOSTS_FILE}"; }

add_hosts() {
  # An older block with a different name list is replaced, so new hostnames can be added later
  if has_block && ! grep -qxF "127.0.0.1 ${HOSTNAMES[*]}" "${HOSTS_FILE}"; then
    log INFO "Updating the harness-demo block in ${HOSTS_FILE}"
    remove_hosts
  fi
  if has_block; then
    log INFO "Entries already present in ${HOSTS_FILE}"
  else
    log INFO "Adding ${HOSTNAMES[*]} -> 127.0.0.1 to ${HOSTS_FILE} (sudo)"
    printf '%s\n127.0.0.1 %s\n%s\n' "${MARK_BEGIN}" "${HOSTNAMES[*]}" "${MARK_END}" \
      | sudo tee -a "${HOSTS_FILE}" >/dev/null
    # macOS caches DNS answers; flush so the new names resolve immediately
    sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder 2>/dev/null || true
  fi
  check_hosts
}

remove_hosts() {
  if ! has_block; then log INFO "No harness-demo entries in ${HOSTS_FILE}"; return 0; fi
  log INFO "Removing harness-demo entries from ${HOSTS_FILE} (sudo)"
  # Delete the marked block only; everything else in /etc/hosts is left untouched
  sudo sed -i '' "/^${MARK_BEGIN//\//\\/}\$/,/^${MARK_END//\//\\/}\$/d" "${HOSTS_FILE}"
  sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder 2>/dev/null || true
}

check_hosts() {
  local h ip code
  if pgrep -f "minikube tunnel" >/dev/null; then
    log INFO "minikube tunnel: running"
  else
    log WARN "minikube tunnel: NOT running. Start it in another terminal: minikube tunnel"
  fi
  for h in "${HOSTNAMES[@]}"; do
    ip=$(dscacheutil -q host -a name "${h}" 2>/dev/null | awk '/ip_address/ {print $2; exit}')
    code=$(curl -s -o /dev/null -m 5 -w '%{http_code}' "http://${h}/" || true)
    printf '  %-32s resolves to %-10s HTTP %s\n' "${h}" "${ip:-<none>}" "${code}"
  done
  log INFO "HTTP 200 = open http://<name>/ in the browser. 404 = the app isn't deployed yet. 000 = no DNS entry or no tunnel."
}

main() {
  [[ $# -eq 1 ]] || usage
  case "$1" in
    add)    add_hosts ;;
    remove) remove_hosts ;;
    check)  check_hosts ;;
    *)      usage ;;
  esac
}

main "$@"
