package catalog_test

import data.catalog

teams := [{"name": "platform"}, {"name": "radar"}, {"name": "security"}]

repo(overrides) := object.union(
	{
		"name": "radar-service",
		"description": "d",
		"owner_team": "radar",
		"visibility": "public",
		"classification": "open",
		"aws_deploy": false,
		"readers": ["security"],
	},
	overrides,
)

denied(repos) := result if {
	result := catalog.deny with input as {"teams": teams, "repositories": repos}
}

test_valid_catalog_has_no_violations if {
	count(denied([repo({}), repo({"name": "other-service"})])) == 0
}

test_bad_name if {
	"Radar_Service: name must be 3-40 lowercase letters, digits or dashes" in denied([repo({"name": "Radar_Service"})])
}

test_duplicate_name if {
	"radar-service: listed more than once" in denied([repo({}), repo({})])
}

test_missing_description if {
	"radar-service: description is required" in denied([object.remove(repo({}), ["description"])])
}

test_unknown_owner_team if {
	"radar-service: owner_team ghost is not a known team" in denied([repo({"owner_team": "ghost"})])
}

test_unknown_reader_team if {
	"radar-service: reader team ghost is not a known team" in denied([repo({"readers": ["ghost"]})])
}

test_bad_classification if {
	"radar-service: classification must be one of open, internal, restricted" in denied([repo({"classification": "secret"})])
}

test_bad_visibility if {
	"radar-service: visibility must be public or private" in denied([repo({"visibility": "internal"})])
}

test_restricted_must_not_be_public if {
	"radar-service: restricted code must not be public" in denied([repo({"classification": "restricted"})])
}

test_internal_must_not_be_public if {
	"radar-service: internal code must not be public" in denied([repo({"classification": "internal"})])
}

test_restricted_private_is_allowed if {
	count(denied([repo({"classification": "restricted", "visibility": "private"})])) == 0
}

test_restricted_cannot_use_shared_aws_role if {
	"radar-service: restricted repositories cannot use the shared AWS deploy role" in denied([repo({"classification": "restricted", "visibility": "private", "aws_deploy": true})])
}
