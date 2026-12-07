# LIVE - Policy 2 of 3: no mutable or unversioned image tags.
#
# Why it matters: `:latest` (or an untagged image) means two deployments of "the same" release can
# run different code, which breaks rollback, audit and incident forensics. Releases must be
# traceable to a semantic version or a commit SHA.
#
# Harness Policy Set: entity = Pipeline, events = On Save + On Run, severity = Error and Exit.
#
# Accepted tags: semver (1.4.2, v1.4.2, 1.4.2-rc.1, 1.4.2-12-ubuntu) or a 7-40 char commit SHA.
# Run-time expressions (<+...>) are resolved later by Harness, so they are checked through the
# pipeline variable that feeds them: `release_version`.
package pipeline

governed { input.pipeline.tags.policy == "golden" }

semver_re := `^v?[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.+-]+)?$`

sha_re := `^[0-9a-f]{7,40}$`

valid_tag(t) { regex.match(semver_re, t) }

valid_tag(t) { regex.match(sha_re, t) }

# every string anywhere in the pipeline
all_strings[s] { walk(input.pipeline, [_, s]); is_string(s) }

# 1. a literal `latest` tag, e.g. "nginx:latest" or a tag field set to "latest"
deny[msg] {
	governed
	s := all_strings[_]
	endswith(lower(s), ":latest")
	msg := sprintf("Mutable image reference '%s': ':latest' is not allowed.", [s])
}

deny[msg] {
	governed
	walk(input.pipeline, [path, v])
	path[count(path) - 1] == "tag"
	lower(v) == "latest"
	msg := "Mutable image tag 'latest' is not allowed."
}

# 2. the release version feeding the image tag must be a semver.
# On Save the value is still an unresolved run-time input ("<+input>..."), so only concrete values
# are judged; On Run the real value is present and is checked.
deny[msg] {
	governed
	v := input.pipeline.variables[_]
	v.name == "release_version"
	not contains(v.value, "<+")
	not valid_tag(v.value)
	msg := sprintf("release_version '%s' is not a semantic version (x.y.z) or commit SHA.", [v.value])
}

# 3. literal image references must carry a pinned tag (no tag = implicit latest)
deny[msg] {
	governed
	img := input.pipeline.stages[_].stage.spec.execution.steps[_].step.spec.image
	is_string(img)
	not contains(img, "<+")
	parts := split(img, ":")
	count(parts) < 2
	msg := sprintf("Image '%s' has no tag (implicit :latest). Pin a version.", [img])
}

deny[msg] {
	governed
	img := input.pipeline.stages[_].stage.spec.execution.steps[_].step.spec.image
	is_string(img)
	not contains(img, "<+")
	parts := split(img, ":")
	count(parts) >= 2
	not valid_tag(parts[count(parts) - 1])
	msg := sprintf("Image '%s' is not pinned to a semantic version or commit SHA.", [img])
}
