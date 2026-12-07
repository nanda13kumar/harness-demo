#!/usr/bin/env bash
# apply-policysets.sh - create the four Rego policies and two policy sets (On Save, On Run) in Harness.
#
# REQUIRES a Harness plan with Policy as Code (Enterprise, DevOps Essentials or Essentials). On the Free plan
# the API answers HTTP 403 "account does not have a valid ... license" (verified 2026-12-07), which is why the
# live demo uses the in-pipeline OPA gate (template opa_governance_gate) instead. Not run yet.
#
# Usage: golden/policies/apply-policysets.sh [account|org:<ORG>|project:<ORG>:<PROJECT>]   (default: account)
# Uses ~/.harness/token through scripts/harness-api.sh. Safe to re-run: existing policies are updated (PUT).
set -euo pipefail
cd "$(dirname "$0")/../.."
source scripts/harness-api.sh

SCOPE_ARG="${1:-account}"
case "${SCOPE_ARG}" in
  account)       SCOPE="" ;;
  org:*)         IFS=: read -r _ ORG <<<"${SCOPE_ARG}"; SCOPE="&orgIdentifier=${ORG}" ;;
  project:*:*)   IFS=: read -r _ ORG PROJ <<<"${SCOPE_ARG}"; SCOPE="&orgIdentifier=${ORG}&projectIdentifier=${PROJ}" ;;
  *) echo "usage: $0 [account|org:<ORG>|project:<ORG>:<PROJECT>]" >&2; exit 1 ;;
esac

POLICIES=(
  "golden_mandatory_security_scan|Golden - Mandatory Security Scan|golden/policies/1_mandatory_security_scan.rego"
  "golden_block_mutable_image_tags|Golden - Block Mutable Image Tags|golden/policies/2_block_mutable_image_tags.rego"
  "golden_prod_requires_approval|Golden - Production Requires Release Manager Approval|golden/policies/3_prod_requires_approval.rego"
  "golden_team_concurrency_caps|Golden - Team Concurrency Caps|golden/policies/4_team_concurrency_caps.rego"
)

for entry in "${POLICIES[@]}"; do
  IFS='|' read -r id name file <<<"${entry}"
  body=$(ruby -rjson -e 'puts JSON.generate({"identifier"=>ARGV[0],"name"=>ARGV[1],"rego"=>File.read(ARGV[2])})' "${id}" "${name}" "${file}")
  out=$(hapi POST "/pm/api/v1/policies?accountIdentifier=${ACC}${SCOPE}" -H "Content-Type: application/json" -d "${body}")
  code=$(tail -1 <<<"${out}")
  if [[ "${code}" == "HTTP 409" || "${code}" == "HTTP 400" && "${out}" == *"already exists"* ]]; then
    out=$(hapi PUT "/pm/api/v1/policies/${id}?accountIdentifier=${ACC}${SCOPE}" -H "Content-Type: application/json" -d "${body}"); code=$(tail -1 <<<"${out}")
  fi
  echo "policy ${id}: ${code}"
  [[ "${code}" == "HTTP 200" ]] || { head -c 300 <<<"${out}"; echo; exit 1; }
done

# A policy set has ONE action, so there is one per event.
for action in onsave onrun; do
  body=$(cat <<JSON
{"identifier":"golden_governance_${action}","name":"Golden Governance (${action})","action":"${action}","type":"pipeline","enabled":true,
 "description":"Mandatory scan, immutable tags, production approval, team concurrency caps. Opt-in via pipeline tag policy=golden.",
 "policies":[{"identifier":"golden_mandatory_security_scan","severity":"error"},{"identifier":"golden_block_mutable_image_tags","severity":"error"},
             {"identifier":"golden_prod_requires_approval","severity":"error"},{"identifier":"golden_team_concurrency_caps","severity":"error"}]}
JSON
)
  out=$(hapi POST "/pm/api/v1/policysets?accountIdentifier=${ACC}${SCOPE}" -H "Content-Type: application/json" -d "${body}")
  echo "policy set golden_governance_${action}: $(tail -1 <<<"${out}")"
done
