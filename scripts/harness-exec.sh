#!/usr/bin/env bash
# harness-exec.sh - follow and inspect a Harness pipeline execution through the REST API.
#
# Usage: scripts/harness-exec.sh <run|watch|timings|logs> <org> <project> <pipelineId|execId> [inputs.yaml]
#   run     <org> <project> <pipelineId> <inputs.yaml> : start a run (re-reads the pipeline from Git), print the execution id
#   watch   <org> <project> <execId>                   : print stage status changes until the run ends
#   timings <org> <project> <execId>                   : seconds per step and per stage
#   logs    <org> <project> <execId> [stageId]         : tail of every FAILED step's log (default stage: Build)
set -uo pipefail
source "$(dirname "$0")/harness-api.sh" || exit 1
CMD=${1:-}; ORG=${2:-}; PROJ=${3:-}; ID=${4:-}; EXTRA=${5:-}
[[ -n "${CMD}" && -n "${ORG}" && -n "${PROJ}" && -n "${ID}" ]] || { sed -n '3,9p' "$0"; exit 1; }
hscope "${ORG}" "${PROJ}"
EXEC="/pipeline/api/pipelines/execution/v2/${ID}?accountIdentifier=${ACC}${SCOPE}"

stage_uuid() { hapi GET "${EXEC}" | hjson 'puts (j["data"]["pipelineExecutionSummary"]["layoutNodeMap"].values.find{|x| x["nodeIdentifier"]==ARGV[1]}||{})["nodeUuid"].to_s' "$1" 2>/dev/null; }

case "${CMD}" in
  run)
    hapi POST "/pipeline/api/pipeline/execute/${ID}?accountIdentifier=${ACC}${SCOPE}&moduleType=cd&branch=main" \
      -H "Content-Type: application/yaml" -H "Load-From-Cache: false" --data-binary @"${EXTRA}" \
      | hjson 'e=j.dig("data","planExecution"); puts(e ? e["uuid"] : j["message"].to_s[0,900])' ;;
  watch)
    last=""
    for _ in $(seq 1 240); do
      out=$(hapi GET "${EXEC}" | hjson 's=j.dig("data","pipelineExecutionSummary")||{}; puts "#{s["status"]} | " + (s["layoutNodeMap"]||{}).values.map{|n| "#{n["nodeIdentifier"]}=#{n["status"]}"}.join(" ")' 2>/dev/null)
      [[ "${out}" != "${last}" ]] && { echo "$(date '+%H:%M:%S') ${out}"; last="${out}"; }
      case "${out%% *}" in Success|Failed|Aborted|Expired|ApprovalRejected|Errored|IgnoreFailed) echo "FINAL: ${out%% *}"; exit 0;; esac
      sleep 20
    done; echo "watch timed out" ;;
  timings)
    for st in Build Approve_Deployment Deploy_to_Minikube; do
      sn=$(stage_uuid "${st}"); [[ -z "${sn}" ]] && continue
      echo "== ${st}"
      hapi GET "${EXEC}&stageNodeId=${sn}&renderFullBottomGraph=true" | hjson 'n=j["data"]["executionGraph"]["nodeMap"].values.select{|x| x["startTs"] && x["endTs"] && x["stepType"]!~/NG_EXECUTION|STAGE|IntegrationStageStepPMS|^Parallel|SECTION|FORK/i}.sort_by{|x| x["startTs"]}; t0=n.map{|x| x["startTs"]}.min; n.each{|x| printf("  +%4ds %4ds  %-26s %s\n", (x["startTs"]-t0)/1000, (x["endTs"]-x["startTs"])/1000, x["name"], x["status"])}' 2>/dev/null
    done
    hapi GET "${EXEC}" | hjson 's=j["data"]["pipelineExecutionSummary"]; e=s["endTs"]||(Time.now.to_f*1000).to_i; puts "== total #{(e-s["startTs"])/1000}s status=#{s["status"]}#{" (still running)" unless s["endTs"]}"' ;;
  logs)
    sn=$(stage_uuid "${EXTRA:-Build}")
    hapi GET "${EXEC}&stageNodeId=${sn}&renderFullBottomGraph=true" | hjson 'j["data"]["executionGraph"]["nodeMap"].values.select{|n| n["logBaseKey"] && %w[Failed Errored].include?(n["status"])}.each{|n| puts "#{n["name"]}\t#{n["logBaseKey"]}\t#{n["stepType"]}"}' \
    | while IFS=$'\t' read -r name key type; do
        echo "===== ${name}"
        # Shell Script steps keep their output under a command-unit key
        [[ "${type}" == "ShellScript" ]] && key="${key}-commandUnit:Execute"
        hapi GET "/gateway/log-service/blob?accountID=${ACC}&key=$(ruby -ruri -e 'print URI.encode_www_form_component(ARGV[0])' "${key}")" \
          | ruby -rjson -e 'STDIN.each_line{|l| j=JSON.parse(l) rescue next; puts j["out"].to_s.chomp}' | grep -vE "Download(ing|ed) from|^\s*$" | tail -"${TAIL:-40}"
      done ;;
  *) sed -n '3,9p' "$0"; exit 1 ;;
esac
