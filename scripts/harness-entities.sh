#!/usr/bin/env bash
# harness-entities.sh - create or update environments and infrastructure definitions from .harness/ files.
# Creating entities is not a pipeline run: no HSUs. Usage: scripts/harness-entities.sh push <file.yaml> ...
#   environment:               top-level key `environment`
#   infrastructureDefinition:  top-level key `infrastructureDefinition`
set -uo pipefail
source "$(dirname "$0")/harness-api.sh" || exit 1
[[ "${1:-}" == push && $# -ge 2 ]] || { sed -n '2,5p' "$0"; exit 1; }; shift
for f in "$@"; do
  kind=$(ruby -ryaml -e 'puts YAML.load_file(ARGV[0]).keys.first' "$f")
  body=$(ruby -ryaml -rjson -e 'y=YAML.load_file(ARGV[0]); k=y.keys.first; e=y[k]
    h={"identifier"=>e["identifier"],"name"=>e["name"],"orgIdentifier"=>e["orgIdentifier"],"projectIdentifier"=>e["projectIdentifier"],"yaml"=>File.read(ARGV[0])}
    if k=="environment" then h["type"]=e["type"] else h["environmentIdentifier"]=e["environmentRef"] end
    puts JSON.generate(h)' "$f")
  case "${kind}" in
    environment)              api=/ng/api/environmentsV2 ;;
    infrastructureDefinition) api=/ng/api/infrastructures ;;
    *) echo "unsupported file ${f}"; continue ;;
  esac
  id=$(ruby -ryaml -e 'puts YAML.load_file(ARGV[0]).values.first["identifier"]' "$f")
  org=$(ruby -ryaml -e 'puts YAML.load_file(ARGV[0]).values.first["orgIdentifier"]' "$f")
  proj=$(ruby -ryaml -e 'puts YAML.load_file(ARGV[0]).values.first["projectIdentifier"]' "$f")
  envref=$(ruby -ryaml -e 'puts YAML.load_file(ARGV[0]).values.first["environmentRef"].to_s' "$f")
  q="accountIdentifier=${ACC}&orgIdentifier=${org}&projectIdentifier=${proj}"
  [[ "${kind}" == infrastructureDefinition ]] && q="${q}&environmentIdentifier=${envref}"
  if hapi GET "${api}/${id}?${q}" | grep -q '"status":"SUCCESS"'; then verb=updated; out=$(hapi PUT "${api}?${q}" -H 'Content-Type: application/json' -d "${body}")
  else verb=created; out=$(hapi POST "${api}?${q}" -H 'Content-Type: application/json' -d "${body}"); fi
  if echo "${out}" | grep -q '"status":"SUCCESS"'; then printf '  %-8s %-26s %s/%s\n' "${verb}" "${kind}" "${org}" "${id}"
  else printf '  FAILED   %-26s %s\n    %s\n' "${kind}" "${id}" "$(echo "${out}" | head -c 700)"; fi
done
