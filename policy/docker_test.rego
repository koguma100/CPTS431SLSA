package docker_test

import rego.v1

import data.docker

digest := "sha256:f57c4c23b985d95deea5bc5249e2f9c8a512b4cc9d5d3fd31900cbd2f5f0a604"

from(img, stage) := {"Cmd": "from", "Stage": stage, "Value": [img]}

from_as(img, name, stage) := {"Cmd": "from", "Stage": stage, "Value": [img, "AS", name]}

user(u, stage) := {"Cmd": "user", "Stage": stage, "Value": [u]}

good := [[
	from_as(concat("@", ["python:3.14-slim", digest]), "builder", 0),
	from(concat("@", ["python:3.14-slim", digest]), 1),
	user("10001:10001", 1),
]]

test_good_dockerfile_passes if {
	count(docker.deny) == 0 with input as good
}

test_flat_input_shape_also_works if {
	count(docker.deny) == 0 with input as good[0]
}

# T5
test_latest_tag_denied if {
	some msg in docker.deny with input as [[from("python:latest", 0), user("app", 0)]]
	contains(msg, ":latest tag")
}

test_missing_tag_denied if {
	some msg in docker.deny with input as [[from("python", 0), user("app", 0)]]
	contains(msg, "no tag")
}

test_tag_without_digest_denied if {
	some msg in docker.deny with input as [[from("python:3.14-slim", 0), user("app", 0)]]
	contains(msg, "not pinned")
}

test_registry_port_is_not_a_tag if {
	img := concat("@", ["registry.local:5000/python", digest])
	count(docker.deny) == 0 with input as [[from(img, 0), user("app", 0)]]
}

test_stage_alias_is_not_a_pull if {
	inp := [[
		from_as(concat("@", ["python:3.14-slim", digest]), "builder", 0),
		from("builder", 1),
		user("app", 1),
	]]
	count(docker.deny) == 0 with input as inp
}

# T4
test_no_user_denied if {
	some msg in docker.deny with input as [[from(concat("@", ["python:3.14-slim", digest]), 0)]]
	contains(msg, "no USER")
}

test_user_in_builder_only_denied if {
	inp := [[
		from_as(concat("@", ["python:3.14-slim", digest]), "builder", 0),
		user("app", 0),
		from(concat("@", ["python:3.14-slim", digest]), 1),
	]]
	some msg in docker.deny with input as inp
	contains(msg, "no USER")
}

test_switch_back_to_root_denied if {
	inp := [[from(concat("@", ["python:3.14-slim", digest]), 0), user("app", 0), user("0:0", 0)]]
	some msg in docker.deny with input as inp
	contains(msg, "must not run as root")
}
