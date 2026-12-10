#!/usr/bin/env bash
# protect-main.sh - make the pull-request pipeline a merge gate: a PR into main can merge only when the
# Harness status check passes (tests, build, Trivy and the preview deployment all succeeded).
#
# Dry run by default (prints what it would send). Apply with --apply. Needs `gh` logged in as a repo admin.
#   ./scripts/protect-main.sh <status-check-name> [--apply]
#
# <status-check-name>: the name of the check Harness posts on the PR. Open a PR that ran the pipeline and read
# it in the "Checks" list at the bottom of the PR. UNVERIFIED until the first PR run: Harness's name is not
# something this repo can know in advance.
#
# enforce_admins=false keeps you (the owner) able to push to main directly for repo maintenance. Set it to
# true to make the rule binding for everyone.
set -euo pipefail
CHECK="${1:?usage: $0 <status-check-name> [--apply]}"
REPO="nanda13kumar/harness-demo"
BODY=$(cat <<JSON
{
  "required_status_checks": { "strict": false, "contexts": ["${CHECK}"] },
  "enforce_admins": false,
  "required_pull_request_reviews": null,
  "restrictions": null
}
JSON
)
echo "Branch protection for ${REPO}@main:"; echo "${BODY}"
if [[ "${2:-}" == "--apply" ]]; then
  echo "${BODY}" | gh api -X PUT "repos/${REPO}/branches/main/protection" --input - >/dev/null && echo "applied"
else
  echo "(dry run: add --apply to send it)"
fi
