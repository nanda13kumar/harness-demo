# LIVE - Policy 3 of 3: production deployments need a prior manual approval by Release Managers.
#
# Why it matters: separation of duties. The person (or pipeline) that builds a release must not
# be able to push it to production without an independent sign-off. This policy refuses to even
# start a pipeline whose production stage is not preceded by an approval stage that names the
# Release_Managers user group.
#
# Harness Policy Set: entity = Pipeline, events = On Save + On Run, severity = Error and Exit.
#
# Deployment FREEZE windows are not part of the pipeline YAML: Harness evaluates them itself at
# run time, per scope (Account Settings -> Deployment Freeze). A frozen window blocks the run
# regardless of this policy; only a user with the override permission (SRE / Release Manager
# role, see platform-rbac.md) can proceed during a freeze.
package pipeline

import future.keywords.in

governed { input.pipeline.tags.policy == "golden" }

# Naming convention that marks a production environment (prod, us_east_prod, prod_eu_west ...)
prod_env_re := `(^|[_-])prod($|[_-])`

approval_types := {"HarnessApproval", "JiraApproval", "ServiceNowApproval", "CustomApproval"}

required_group := "Release_Managers"

# index of every stage that deploys to production
prod_stage_index[i] {
	st := input.pipeline.stages[i].stage
	st.type == "Deployment"
	regex.match(prod_env_re, st.spec.environment.environmentRef)
}

# an approval step that names Release_Managers (account.Release_Managers also counts)
approval_stage_index[i] {
	step := input.pipeline.stages[i].stage.spec.execution.steps[_].step
	step.type in approval_types
	group := step.spec.approvers.userGroups[_]
	endswith(group, required_group)
	object.get(step.spec.approvers, "minimumCount", 0) >= 1
}

deny[msg] {
	governed
	p := prod_stage_index[_]
	not has_prior_approval(p)
	msg := sprintf("Production stage '%s' is not preceded by an approval step for %s.", [input.pipeline.stages[p].stage.identifier, required_group])
}

has_prior_approval(p) {
	a := approval_stage_index[_]
	a < p
}
