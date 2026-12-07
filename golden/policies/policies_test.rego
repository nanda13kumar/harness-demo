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

# ---------- policy 4: team concurrency caps
tiered_a := json.patch(good, [
	{"op": "replace", "path": "/pipeline/tags", "value": {"policy": "golden", "team_tier": "Dev"}},
	{"op": "add", "path": "/pipeline/variables/-", "value": {"name": "concurrency_cap", "type": "String", "value": "15"}},
	{"op": "add", "path": "/pipeline/stages/0", "value": {"stage": {"identifier": "Admission", "type": "Custom", "spec": {"execution": {"steps": [{"step": {"identifier": "Slot", "type": "Queue", "spec": {"key": "k", "scope": "Pipeline"}}}]}}}}},
])

test_dev_team_at_its_ceiling_is_allowed { count(deny) == 0 with input as tiered_a }

test_standard_team_cannot_claim_the_dev_cap {
	bad := json.patch(tiered_a, [{"op": "replace", "path": "/pipeline/tags/team_tier", "value": "Standard"}])
	count(deny) > 0 with input as bad
}

test_standard_team_at_five_is_allowed {
	ok := json.patch(tiered_a, [{"op": "replace", "path": "/pipeline/tags/team_tier", "value": "Standard"}, {"op": "replace", "path": "/pipeline/variables/1/value", "value": "5"}])
	count(deny) == 0 with input as ok
}

test_dev_team_cannot_exceed_fifteen {
	bad := json.patch(tiered_a, [{"op": "replace", "path": "/pipeline/variables/1/value", "value": "16"}])
	count(deny) > 0 with input as bad
}

test_unknown_tier_is_denied {
	bad := json.patch(tiered_a, [{"op": "replace", "path": "/pipeline/tags/team_tier", "value": "Platinum"}])
	count(deny) > 0 with input as bad
}

test_missing_queue_gate_is_denied {
	bad := json.patch(tiered_a, [{"op": "remove", "path": "/pipeline/stages/0"}])
	count(deny) > 0 with input as bad
}

test_wide_matrix_is_denied {
	bad := json.patch(tiered_a, [{"op": "add", "path": "/pipeline/stages/1/stage/spec/execution/steps/0/step/strategy", "value": {"matrix": {"module": ["a", "b"], "maxConcurrency": 10}}}])
	count(deny) > 0 with input as bad
}

test_non_integer_cap_is_denied {
	bad := json.patch(tiered_a, [{"op": "replace", "path": "/pipeline/variables/1/value", "value": "lots"}])
	count(deny) > 0 with input as bad
}

test_tier_checks_do_not_apply_to_pipelines_without_a_tier {
	count(deny) == 0 with input as good
}

# ---------- bypass paths closed after review
test_selective_stage_execution_is_denied {
	bad := json.patch(good, [{"op": "add", "path": "/pipeline/allowStageExecutions", "value": true}])
	count(deny) > 0 with input as bad
}

test_stage_execution_explicitly_off_is_allowed {
	ok := json.patch(good, [{"op": "add", "path": "/pipeline/allowStageExecutions", "value": false}])
	count(deny) == 0 with input as ok
}

test_conditional_ci_stage_is_denied {
	bad := json.patch(good, [{"op": "add", "path": "/pipeline/stages/0/stage/when", "value": {"pipelineStatus": "Success", "condition": "<+pipeline.variables.skip> == \"no\""}}])
	count(deny) > 0 with input as bad
}
