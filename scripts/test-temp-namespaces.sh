#!/usr/bin/env bash
# test-temp-namespaces.sh - prove the temporary-namespace rules without touching a cluster or Harness.
#
#   ./scripts/test-temp-namespaces.sh            run the step's script against a FAKE kubectl (free, safe)
#   ./scripts/test-temp-namespaces.sh --cluster  ALSO test the reaper's guard rails on the real minikube
#                                                (needs k8s/ops/temp-namespace-reaper.yaml applied; creates
#                                                 and deletes two throwaway namespaces named guard-test-*)
#
# The script under test is extracted from the Harness step template, so what is tested is what runs.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TEMPLATE="${ROOT}/.harness/account/templates/temp_namespace_prepare_v1.yaml"
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT
STATE="${WORK}/state"; mkdir -p "${STATE}" "${WORK}/bin"
PASS=0; FAIL=0

ok()   { PASS=$((PASS+1)); echo "  PASS  $1"; }
bad()  { FAIL=$((FAIL+1)); echo "  FAIL  $1"; }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }

# 1. the step script, exactly as Harness runs it
ruby -ryaml -e 'puts YAML.load_file(ARGV[0])["template"]["spec"]["spec"]["source"]["spec"]["script"]' "${TEMPLATE}" > "${WORK}/prepare.sh"

# 2. fake kubectl: a directory of JSON files, one per namespace
cat > "${WORK}/bin/kubectl" <<'RUBY'
#!/usr/bin/env ruby
require 'json'; require 'yaml'
S = ENV.fetch('FAKE_STATE'); args = ARGV.dup
def load(n); JSON.parse(File.read("#{S}/#{n}.json")); end
def names; Dir["#{S}/*.json"].map { |f| File.basename(f, '.json') }; end
case args.shift
when 'get'
  args.shift                                   # namespace | ns
  name = args.first && !args.first.start_with?('-') ? args.shift : nil
  sel = nil; i = args.index('-l'); sel = args[i + 1] if i
  list = names.map { |n| [n, load(n)] }
  list = list.select { |n, _| n == name } if name
  if sel
    want = sel.split(',').map { |kv| kv.split('=', 2) }
    list = list.select { |_, d| want.all? { |k, v| d['labels'][k] == v } }
  end
  list = list.select { |_, d| d['phase'] == 'Active' } if args.include?('--field-selector')
  list = list.sort_by { |_, d| d['created'] } if args.include?('--sort-by=.metadata.creationTimestamp')
  exit 1 if list.empty? && name
  list.each { |n, _| puts "namespace/#{n}" }
when 'delete'
  n = args.shift.sub('namespace/', ''); File.delete("#{S}/#{n}.json"); File.open("#{S}/deleted.log", 'a') { |f| f.puts n }
when 'apply'
  y = YAML.safe_load($stdin.read); m = y['metadata']
  File.write("#{S}/#{m['name']}.json", JSON.generate('labels' => m['labels'] || {}, 'annotations' => m['annotations'] || {},
    'phase' => 'Active', 'created' => (Dir["#{S}/*.json"].size + 1) * 1000 + File.read("#{S}/clock").to_i))
  File.write("#{S}/clock", (File.read("#{S}/clock").to_i + 1).to_s)
else abort 'fake kubectl: unsupported call'
end
RUBY
echo 0 > "${STATE}/clock"; chmod +x "${WORK}/bin/kubectl"
# macOS has no GNU date -d; the delegate does. Shim only the one call the script makes.
cat > "${WORK}/bin/date" <<'SH'
#!/bin/sh
if [ "$1" = "-u" ] && [ "$2" = "-d" ]; then exec /bin/date -u -r "${3#@}" "$4"; fi
exec /bin/date "$@"
SH
chmod +x "${WORK}/bin/date"

# run the step: team, PR number [, namespace override]
run_step() {
  local team=$1 pr=$2 ns=${3:-temp-$1-demo-app-pr$2}
  FAKE_STATE="${STATE}" PATH="${WORK}/bin:${PATH}" NAMESPACE="${ns}" TEAM="${team}" APP="demo-app" PR="${pr}" \
    bash "${WORK}/prepare.sh" >"${WORK}/out.txt" 2>&1
}
have()   { [ -f "${STATE}/$1.json" ]; }
count()  { ls "${STATE}" | grep -c "^temp-$1-.*\.json$"; }

echo "Fake-kubectl tests (the step script from ${TEMPLATE#${ROOT}/})"
run_step team-a 1 || { echo "first run failed:"; cat "${WORK}/out.txt"; }; run_step team-a 2; run_step team-a 3
check "three PRs from team-a create three namespaces"               '[ "$(count team-a)" = 3 ]'
check "namespace name is temp-<team>-<app>-pr<N>"                    'have temp-team-a-demo-app-pr1'
check "the labels the quota and the reaper rely on are set"          'grep -q "\"harness-demo/temp\":\"true\"" "${STATE}/temp-team-a-demo-app-pr1.json"'
EXP=$(ruby -rjson -e 'puts JSON.parse(File.read(ARGV[0]))["annotations"]["harness-demo/expires-epoch"]' "${STATE}/temp-team-a-demo-app-pr1.json")
check "expiry is 7 days from creation"                               '[ $(( EXP - $(date +%s) )) -ge $((7*86400-60)) ] && [ $(( EXP - $(date +%s) )) -le $((7*86400+60)) ]'

run_step team-a 4
check "a 4th PR deletes the OLDEST namespace (pr1)"                  '! have temp-team-a-demo-app-pr1'
check "...and keeps the newer ones plus the new one (still 3)"       'have temp-team-a-demo-app-pr2 && have temp-team-a-demo-app-pr3 && have temp-team-a-demo-app-pr4 && [ "$(count team-a)" = 3 ]'

rm -f "${STATE}/deleted.log"
run_step team-a 3
check "a push to an existing PR reuses its namespace, deletes nothing" '[ ! -f "${STATE}/deleted.log" ] && [ "$(count team-a)" = 3 ] && grep -q Reusing "${WORK}/out.txt"'

run_step team-b 1
check "team-b has its own quota and team-a is untouched"             'have temp-team-b-demo-app-pr1 && [ "$(count team-a)" = 3 ]'

run_step team-a 9 kube-system
check "a namespace not named temp-<team>-* is refused"               '! run_step team-a 9 kube-system && grep -q REFUSING "${WORK}/out.txt"'
check "another team's prefix is refused"                             '! run_step team-a 9 temp-team-b-demo-app-pr9 && grep -q REFUSING "${WORK}/out.txt"'
echo '{"labels":{},"annotations":{},"phase":"Active","created":1}' > "${STATE}/temp-team-a-lookalike.json"
check "an existing namespace that is not a temp namespace is refused" '! run_step team-a 9 temp-team-a-lookalike && grep -q REFUSING "${WORK}/out.txt"'
check "a name longer than 63 characters is refused"                  '! run_step team-a 9 "temp-team-a-$(printf "x%.0s" $(seq 1 60))" && grep -q REFUSING "${WORK}/out.txt"'

# ------------------------------------------------------------------------------------------ real cluster
if [ "${1:-}" = "--cluster" ]; then
  echo; echo "Real cluster: guard rails of the temp-ns-reaper (k8s/ops/temp-namespace-reaper.yaml)"
  R=system:serviceaccount:harness:temp-ns-reaper
  kubectl create namespace guard-test-plain >/dev/null && kubectl create namespace guard-test-temp >/dev/null
  kubectl label namespace guard-test-temp harness-demo/temp=true >/dev/null
  check "reaper is DENIED deleting an unlabelled namespace"          '! kubectl delete namespace guard-test-plain --as='"${R}"' >/dev/null 2>&1'
  check "reaper is DENIED deleting kube-public (dry run)"            '! kubectl delete namespace kube-public --dry-run=server --as='"${R}"' >/dev/null 2>&1'
  check "reaper may delete a namespace labelled harness-demo/temp"   'kubectl delete namespace guard-test-temp --as='"${R}"' >/dev/null 2>&1'
  check "reaper cannot create pods anywhere"                         '[ "$(kubectl auth can-i create pods -A --as='"${R}"')" = no ]'
  kubectl delete namespace guard-test-plain --wait=false >/dev/null 2>&1
fi

echo; echo "passed=${PASS} failed=${FAIL}"; [ "${FAIL}" = 0 ]
