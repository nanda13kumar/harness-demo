# LIVE - Policy 1 of 3: mandatory, non-bypassable security scan.
#
# Why it matters: a security gate that a developer can skip is not a gate. This policy denies a
# pipeline unless every CI stage contains a real STO scan step that (a) always runs, (b) cannot be
# ignored on failure, and (c) fails the build on a severity threshold.
#
# Harness Policy Set: entity = Pipeline, events = On Save + On Run, severity = Error and Exit.
# Input: the pipeline YAML as JSON, i.e. input.pipeline.{tags, variables, stages[]...}.
#
# Opt-in scope (DEMO ONLY): only pipelines tagged `policy: golden` are governed, so the existing
# baseline pipelines in this account keep working. In a real enterprise rollout, delete the
# `governed` line and let the policy set apply to every pipeline in the account/org.
package pipeline

import future.keywords.in

governed { input.pipeline.tags.policy == "golden" }

# STO scanner step types shipped with Harness Security Testing Orchestration
sto_types := {
	"AquaTrivy", "Snyk", "Semgrep", "Sonarqube", "Grype", "OsvScanner", "Mend", "Gitleaks",
	"Checkmarx", "CheckmarxOne", "Veracode", "Fossa", "BlackDuck", "Checkov", "Wiz", "Security",
}

# severities that count as a real gate (anything else, including a missing value, is a bypass)
gating_severities := {"critical", "high", "medium", "low"}

# every step, whether top-level, inside a parallel block, or inside a step group
all_steps[s] { s := input.pipeline.stages[_].stage.spec.execution.steps[_].step }
all_steps[s] { s := input.pipeline.stages[_].stage.spec.execution.steps[_].parallel[_].step }
all_steps[s] { s := input.pipeline.stages[_].stage.spec.execution.steps[_].stepGroup.steps[_].step }

sto_steps[s] { s := all_steps[_]; s.type in sto_types }

ci_stages[st] { st := input.pipeline.stages[_].stage; st.type == "CI" }

stage_has_sto(st) {
	some i
	st.spec.execution.steps[i].step.type in sto_types
}
stage_has_sto(st) {
	some i
	st.spec.execution.steps[i].parallel[_].step.type in sto_types
}
stage_has_sto(st) {
	some i
	st.spec.execution.steps[i].stepGroup.steps[_].step.type in sto_types
}

# 1. a CI stage with no STO scan at all
deny[msg] {
	governed
	st := ci_stages[_]
	not stage_has_sto(st)
	msg := sprintf("CI stage '%s' has no security scan step (STO). Add a scanner such as AquaTrivy.", [st.identifier])
}

# 2. the scan can be skipped through a run-time condition (e.g. a security_scan=false input)
deny[msg] {
	governed
	s := sto_steps[_]
	s.when.condition
	msg := sprintf("Security scan '%s' has a run condition and can be bypassed. Remove `when`.", [s.identifier])
}

# 3. the scan failing is swallowed
deny[msg] {
	governed
	s := sto_steps[_]
	some j
	s.failureStrategies[j].onFailure.action.type in {"Ignore", "MarkAsSuccess"}
	msg := sprintf("Security scan '%s' ignores failures (%s).", [s.identifier, s.failureStrategies[j].onFailure.action.type])
}

# 4. no failure threshold, so findings never fail the build
deny[msg] {
	governed
	s := sto_steps[_]
	not lower(object.get(s, ["spec", "advanced", "fail_on_severity"], "none")) in gating_severities
	msg := sprintf("Security scan '%s' has no fail_on_severity threshold (critical/high/...).", [s.identifier])
}

# 5. the whole CI stage (and with it the scan) can be skipped by a stage-level run condition
deny[msg] {
	governed
	st := ci_stages[_]
	st.when.condition
	msg := sprintf("CI stage '%s' has a run condition and can be skipped, which would bypass the security scan.", [st.identifier])
}

# 6. selective stage execution lets a user run only later stages (for example production) and skip the
# scan and the approval entirely
deny[msg] {
	governed
	input.pipeline.allowStageExecutions == true
	msg := "allowStageExecutions must be false: running a single stage would skip the security scan and the approval gate."
}
