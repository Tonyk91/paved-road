# Guardrails for the repository catalog.
#
# Every pull request that touches catalog/ is evaluated against these rules
# before Terraform ever runs. A violation blocks the merge (required status
# check), so a repository that breaks policy is never created in the first
# place: "secure by default" is enforced at the front door, not audited later.
#
#   opa eval -d policy/ -i catalog.json 'data.catalog.deny'
package catalog

name_pattern := `^[a-z][a-z0-9-]{2,39}$`

classifications := {"open", "internal", "restricted"}

visibilities := {"public", "private"}

team_names := {t.name | some t in input.teams}

repo_names := [r.name | some r in input.repositories]

deny contains msg if {
	some r in input.repositories
	not regex.match(name_pattern, r.name)
	msg := sprintf("%s: name must be 3-40 lowercase letters, digits or dashes", [r.name])
}

deny contains msg if {
	some name in {n | some n in repo_names}
	count([n | some n in repo_names; n == name]) > 1
	msg := sprintf("%s: listed more than once", [name])
}

deny contains msg if {
	some r in input.repositories
	not r.description
	msg := sprintf("%s: description is required", [r.name])
}

deny contains msg if {
	some r in input.repositories
	not r.owner_team in team_names
	msg := sprintf("%s: owner_team %v is not a known team", [r.name, r.owner_team])
}

deny contains msg if {
	some r in input.repositories
	some reader in object.get(r, "readers", [])
	not reader in team_names
	msg := sprintf("%s: reader team %v is not a known team", [r.name, reader])
}

deny contains msg if {
	some r in input.repositories
	not r.classification in classifications
	msg := sprintf("%s: classification must be one of open, internal, restricted", [r.name])
}

deny contains msg if {
	some r in input.repositories
	not r.visibility in visibilities
	msg := sprintf("%s: visibility must be public or private", [r.name])
}

# Only open code may be public. Internal and restricted code stay private.
deny contains msg if {
	some r in input.repositories
	r.visibility == "public"
	r.classification != "open"
	msg := sprintf("%s: %s code must not be public", [r.name, r.classification])
}

# Restricted workloads do not use the shared AWS deploy path; they go through
# a separately accredited pipeline (see docs/design.md).
deny contains msg if {
	some r in input.repositories
	r.classification == "restricted"
	object.get(r, "aws_deploy", false) == true
	msg := sprintf("%s: restricted repositories cannot use the shared AWS deploy role", [r.name])
}
