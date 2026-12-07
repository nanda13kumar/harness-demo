# Unit tests for the three governance policies. Run: opa test golden/policies -v
package pipeline

good := {"pipeline": {
	"tags": {"policy": "golden"},
	"variables": [{"name": "release_version", "type": "String", "value": "1.4.2"}],
	"stages": [
		{"stage": {"identifier": "Build", "type": "CI", "spec": {"execution": {"steps": [
			{"step": {"identifier": "Unit", "type": "Run", "spec": {"image": "maven:3.9.11-eclipse-temurin-21"}}},
			{"parallel": [{"step": {"identifier": "Scan", "type": "AquaTrivy", "spec": {"advanced": {"fail_on_severity": "critical"}}}}]},
		]}}}},
		{"stage": {"identifier": "Staging", "type": "Deployment", "spec": {
			"environment": {"environmentRef": "staging"},
			"execution": {"steps": [{"step": {"identifier": "Approve", "type": "HarnessApproval", "spec": {"approvers": {"userGroups": ["account.Release_Managers"], "minimumCount": 1}}}}]}}}},
		{"stage": {"identifier": "Prod", "type": "Deployment", "spec": {"environment": {"environmentRef": "prod"}, "execution": {"steps": []}}}},
	],
}}

# ---------- policy 1: mandatory security scan
test_good_pipeline_has_no_violations { count(deny) == 0 with input as good }

test_missing_sto_is_denied {
	bad := json.patch(good, [{"op": "remove", "path": "/pipeline/stages/0/stage/spec/execution/steps/1"}])
	count(deny) > 0 with input as bad
}

test_conditional_scan_is_denied {
	bad := json.patch(good, [{"op": "add", "path": "/pipeline/stages/0/stage/spec/execution/steps/1/parallel/0/step/when", "value": {"condition": "<+pipeline.variables.security_scan> == \"true\""}}])
	count(deny) > 0 with input as bad
}

test_scan_without_threshold_is_denied {
	bad := json.patch(good, [{"op": "replace", "path": "/pipeline/stages/0/stage/spec/execution/steps/1/parallel/0/step/spec/advanced/fail_on_severity", "value": "none"}])
	count(deny) > 0 with input as bad
}

test_scan_that_ignores_failure_is_denied {
	bad := json.patch(good, [{"op": "add", "path": "/pipeline/stages/0/stage/spec/execution/steps/1/parallel/0/step/failureStrategies", "value": [{"onFailure": {"errors": ["AllErrors"], "action": {"type": "MarkAsSuccess"}}}]}])
	count(deny) > 0 with input as bad
}

# ---------- policy 2: immutable tags
test_latest_release_version_is_denied {
	bad := json.patch(good, [{"op": "replace", "path": "/pipeline/variables/0/value", "value": "latest"}])
	count(deny) > 0 with input as bad
}

test_literal_latest_image_is_denied {
	bad := json.patch(good, [{"op": "replace", "path": "/pipeline/stages/0/stage/spec/execution/steps/0/step/spec/image", "value": "nginx:latest"}])
	count(deny) > 0 with input as bad
}

test_untagged_image_is_denied {
	bad := json.patch(good, [{"op": "replace", "path": "/pipeline/stages/0/stage/spec/execution/steps/0/step/spec/image", "value": "nginx"}])
	count(deny) > 0 with input as bad
}

test_commit_sha_tag_is_allowed {
	ok := json.patch(good, [{"op": "replace", "path": "/pipeline/variables/0/value", "value": "a1b2c3d4e5f6"}])
	count(deny) == 0 with input as ok
}

test_unresolved_runtime_input_is_allowed_on_save {
	ok := json.patch(good, [{"op": "replace", "path": "/pipeline/variables/0/value", "value": "<+input>.default(1.0.0)"}])
	count(deny) == 0 with input as ok
}

# ---------- policy 3: production approval
test_prod_without_approval_is_denied {
	bad := json.patch(good, [{"op": "remove", "path": "/pipeline/stages/1"}])
	count(deny) > 0 with input as bad
}

test_approval_by_wrong_group_is_denied {
	bad := json.patch(good, [{"op": "replace", "path": "/pipeline/stages/1/stage/spec/execution/steps/0/step/spec/approvers/userGroups", "value": ["account.Developers"]}])
	count(deny) > 0 with input as bad
}

# ---------- opt-in scope
test_untagged_pipelines_are_not_governed {
	other := json.patch(good, [{"op": "replace", "path": "/pipeline/tags", "value": {}}, {"op": "remove", "path": "/pipeline/stages/1"}])
	count(deny) == 0 with input as other
}
