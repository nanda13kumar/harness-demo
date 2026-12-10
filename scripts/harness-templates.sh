#!/usr/bin/env bash
# harness-templates.sh - publish account-level templates from .harness/account/templates/ to Harness.
# Creates the template version, or updates it if it already exists. Publishing a template is NOT a pipeline
# run: it consumes no HSUs. Pipelines that use "v1" pick up an updated v1 immediately, so bump the version
# (v2) for breaking changes.
#
# Usage: scripts/harness-templates.sh push [file.yaml ...]     (default: every file, step -> stage -> pipeline)
#        scripts/harness-templates.sh list
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "${ROOT}/scripts/harness-api.sh" || exit 1
DIR="${ROOT}/.harness/account/templates"

push_one() {
  local f=$1 id ver typ
  id=$(ruby -ryaml -e 'puts YAML.load_file(ARGV[0])["template"]["identifier"]' "$f")
  ver=$(ruby -ryaml -e 'puts YAML.load_file(ARGV[0])["template"]["versionLabel"]' "$f")
  typ=$(ruby -ryaml -e 'puts YAML.load_file(ARGV[0])["template"]["type"]' "$f")
  local out
  out=$(hapi GET "/template/api/templates/${id}?accountIdentifier=${ACC}&versionLabel=${ver}" | hjson 'puts j["status"]' 2>/dev/null)
  if [[ "${out}" == "SUCCESS" ]]; then
    out=$(hapi PUT "/template/api/templates/update/${id}/${ver}?accountIdentifier=${ACC}&isNewTemplate=false&setDefaultTemplate=false&comments=update" \
      -H 'Content-Type: application/yaml' --data-binary @"$f")
    verb=updated
  else
    out=$(hapi POST "/template/api/templates?accountIdentifier=${ACC}&storeType=INLINE&comments=initial" \
      -H 'Content-Type: application/yaml' --data-binary @"$f")
    verb=created
  fi
  if echo "${out}" | grep -q '"status":"SUCCESS"'; then printf '  %-8s %-9s %-34s %s\n' "${verb}" "${typ}" "${id}" "${ver}"
  else printf '  FAILED   %-9s %-34s %s\n    %s\n' "${typ}" "${id}" "${ver}" "$(echo "${out}" | head -c 900)"; return 1; fi
}

case "${1:-}" in
  push)
    shift
    files=("$@")
    if [[ ${#files[@]} -eq 0 ]]; then   # dependency order: steps, then stages, then pipelines
      for t in Step Stage Pipeline; do
        for f in "${DIR}"/*.yaml; do
          [[ "$(ruby -ryaml -e 'puts YAML.load_file(ARGV[0])["template"]["type"]' "$f")" == "$t" ]] && files+=("$f")
        done
      done
    fi
    rc=0; for f in "${files[@]}"; do push_one "$f" || rc=1; done; exit ${rc} ;;
  list)
    hapi POST "/template/api/templates/list?accountIdentifier=${ACC}&templateListType=All&size=100" -H 'Content-Type: application/json' -d '{"filterType":"Template"}' \
      | hjson 'j["data"]["content"].sort_by{|t| [t["templateEntityType"], t["identifier"]]}.each{|t| puts [t["templateEntityType"],t["identifier"],t["versionLabel"]].join("  ")}' ;;
  *) sed -n '2,9p' "$0"; exit 1 ;;
esac
