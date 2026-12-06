#!/usr/bin/env bash
# harness-api.sh - small helpers for the Harness REST API. Source it:  source scripts/harness-api.sh
#
# The personal access token is read from ~/.harness/token (mode 600, outside the repo) on every
# call and is never printed. PAT format: pat.<accountId>.<tokenId>.<secret>
#   Create one: Harness UI -> avatar -> My Profile -> My API Keys -> + API Key -> + Token
#   Save it:    read -rs "T?Harness token: " && printf '%s' "$T" > ~/.harness/token && chmod 600 ~/.harness/token
#
# Functions:
#   hapi METHOD PATH [curl args...]   call the API; prints the body, then "HTTP <code>" on the last line
#   hjson 'ruby expr'                 parse a hapi response; `j` is the parsed JSON body
#   y2j file.yaml                     YAML -> JSON (for APIs that take JSON)
#   hscope ORG [PROJECT]              set SCOPE="&orgIdentifier=ORG[&projectIdentifier=PROJECT]"

HARNESS_URL="${HARNESS_URL:-https://app.harness.io}"
HARNESS_TOKEN_FILE="${HARNESS_TOKEN_FILE:-$HOME/.harness/token}"
[[ -r "${HARNESS_TOKEN_FILE}" ]] || { echo "No Harness token at ${HARNESS_TOKEN_FILE} (see header of scripts/harness-api.sh)" >&2; return 1 2>/dev/null || exit 1; }
ACC=$(cut -d. -f2 "${HARNESS_TOKEN_FILE}")      # account id = 2nd field of the token

hapi() {
  # NB: never name a local `path` - in zsh it is tied to $PATH and breaks every command inside
  local http_method=$1 api_path=$2; shift 2
  curl -sS -X "${http_method}" "${HARNESS_URL}${api_path}" -H "x-api-key: $(cat "${HARNESS_TOKEN_FILE}")" -w '\nHTTP %{http_code}\n' "$@"
}
# hjson 'expr' [args...]: inside expr, `j` is the parsed body, `code` the HTTP line, ARGV[1..] the extra args
hjson() { ruby -rjson -e 'b=STDIN.read; code=b.lines.last.to_s.strip; j=JSON.parse(b.lines[0..-2].join) rescue (puts code, b[0,600]; exit 1); eval(ARGV[0])' "$@"; }
y2j()   { ruby -ryaml -rjson -e 'puts JSON.generate(YAML.load_file(ARGV[0]))' "$1"; }
hscope() { SCOPE="&orgIdentifier=$1${2:+&projectIdentifier=$2}"; }
