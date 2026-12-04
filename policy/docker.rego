# Stage 7 policy: Dockerfile rules.
#   conftest test Dockerfile --namespace docker
#
# Rules (from the project plan):
#   1. no base image referenced as :latest (explicitly or by omitting the tag)
#   2. every external base image pinned by @sha256 digest
#   3. the final stage does not run as root
package docker

import rego.v1

# Conftest wraps a Dockerfile's instructions in an outer list; accept both
# shapes so the rules also work with plain `opa eval`.
instrs := input[0] if is_array(input[0])

else := input

# Names given with `FROM ... AS <name>`; a later `FROM <name>` is not a pull.
stage_aliases contains lower(i.Value[2]) if {
	some i in instrs
	i.Cmd == "from"
	count(i.Value) >= 3
	lower(i.Value[1]) == "as"
}

external_from contains img if {
	some i in instrs
	i.Cmd == "from"
	img := i.Value[0]
	not lower(img) in stage_aliases
	img != "scratch"
}

pinned(img) if contains(img, "@sha256:")

# Tag = text after ':' in the last path segment, ignoring any digest. A ':'
# earlier in the path is a registry port, not a tag.
tag(img) := t if {
	name := split(img, "@")[0]
	segments := split(name, "/")
	last := segments[count(segments) - 1]
	contains(last, ":")
	t := split(last, ":")[1]
}

deny contains msg if {
	some img in external_from
	tag(img) == "latest"
	msg := sprintf("base image %q uses the :latest tag", [img])
}

deny contains msg if {
	some img in external_from
	not tag(img)
	not pinned(img)
	msg := sprintf("base image %q has no tag, so it means :latest", [img])
}

deny contains msg if {
	some img in external_from
	not pinned(img)
	msg := sprintf("base image %q is not pinned by @sha256 digest", [img])
}

final_stage := max({i.Stage | some i in instrs})

final_user_indexes := [k |
	some k, i in instrs
	i.Cmd == "user"
	i.Stage == final_stage
]

deny contains "final stage has no USER instruction, so the container runs as root" if {
	count(final_user_indexes) == 0
}

deny contains msg if {
	count(final_user_indexes) > 0
	last := instrs[max(final_user_indexes)]
	user := split(last.Value[0], ":")[0]
	user in {"root", "0"}
	msg := sprintf("final USER is %q; the container must not run as root", [last.Value[0]])
}
