# Policy 4 of 4: team concurrency tiers cannot be bypassed.
#
# Why it matters: with 10 teams sharing one pipeline template, the build capacity each team may use is a
# fairness and cost control. If a team could edit its own pipeline to raise the cap, the control is
# decorative. This policy checks that (a) the pipeline declares a known tier, (b) the cap it configures
# does not exceed that tier's ceiling, (c) it still passes through the mandatory queue gate, and
# (d) no matrix fans out wider than the per-execution limit.
#
# Tiers:   Dev      = priority teams, up to 15 concurrent builds
#          Standard = every other team, up to 5 concurrent builds (regardless of team size)
#
# Opt-in scope: only pipelines that carry a `team_tier` tag are checked, so the earlier baseline
# pipelines keep working. For production rollout make the tag mandatory (see the last rule).
#
# Harness Policy Set: entity = Pipeline, events = On Save + On Run, severity = Error and Exit.
package pipeline

import future.keywords.in

tier_caps := {"Dev": 15, "Standard": 5}

# per-execution fan-out limit for any matrix (brief: maxConcurrency 3 per pipeline execution);
# a 2-region production matrix is fine
max_matrix_concurrency := 3

tiered { input.pipeline.tags.team_tier }

cap_variable_value = v {
	var := input.pipeline.variables[_]
	var.name == "concurrency_cap"
	v := var.value
}

# 1. unknown tier
deny[msg] {
	tiered
	not input.pipeline.tags.team_tier in object.keys(tier_caps)
	msg := sprintf("Unknown team_tier '%s'. Allowed: Dev, Standard.", [input.pipeline.tags.team_tier])
}

# 2. cap above the tier ceiling (concrete values only; "<+input>" placeholders are judged on run)
deny[msg] {
	tiered
	tier := input.pipeline.tags.team_tier
	ceiling := tier_caps[tier]
	cap := to_number(cap_variable_value)
	cap > ceiling
	msg := sprintf("concurrency_cap %v exceeds the %s tier limit of %v concurrent builds.", [cap, tier, ceiling])
}

deny[msg] {
	tiered
	cap := cap_variable_value
	not contains(cap, "<+")
	not regex.match(`^[1-9][0-9]*$`, cap)
	msg := sprintf("concurrency_cap '%s' must be a positive integer.", [cap])
}

deny[msg] {
	tiered
	not cap_variable_value
	msg := "A tiered pipeline must define the concurrency_cap variable."
}

# 3. the queue gate (a Queue step in a Custom stage) must be present: it is what makes extra builds wait
has_queue_gate {
	st := input.pipeline.stages[_].stage
	st.type == "Custom"
	st.spec.execution.steps[_].step.type == "Queue"
}

deny[msg] {
	tiered
	not has_queue_gate
	msg := "The concurrency queue gate (Queue step in a Custom stage) is missing; builds would not wait for a free slot."
}

# 4. matrix fan-out per execution
deny[msg] {
	tiered
	walk(input.pipeline, [path, mc])
	path[count(path) - 1] == "maxConcurrency"
	to_number(mc) > max_matrix_concurrency
	msg := sprintf("A matrix strategy sets maxConcurrency %v; the per-execution limit is %v.", [mc, max_matrix_concurrency])
}
