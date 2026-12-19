locals {
  catalog_dir  = "${path.module}/../../catalog"
  teams        = { for t in yamldecode(file("${local.catalog_dir}/teams.yaml")).teams : t.name => t }
  repositories = { for r in yamldecode(file("${local.catalog_dir}/repositories.yaml")).repositories : r.name => r }

  template_dir = "${path.module}/../../templates/golden-path"
  # Only source files: never local build or cache output from someone's laptop.
  template_files = toset([
    for f in fileset(local.template_dir, "**") : f
    if !strcontains(f, "__pycache__") && !strcontains(f, ".pytest_cache") && !endswith(f, ".pyc")
  ])
}

# ---------------------------------------------------------------------------
# Organization baseline: nobody creates repositories by hand, members see
# nothing by default, and new repositories get the security features on.
# ---------------------------------------------------------------------------
resource "github_organization_settings" "this" {
  billing_email = var.billing_email
  description   = "Demo organization managed entirely by Terraform (paved-road)."

  default_repository_permission           = "none"
  members_can_create_repositories         = false
  members_can_create_public_repositories  = false
  members_can_create_private_repositories = false
  members_can_create_pages                = false
  members_can_create_public_pages         = false
  members_can_create_private_pages        = false
  members_can_fork_private_repositories   = false
  web_commit_signoff_required             = true

  dependency_graph_enabled_for_new_repositories                = true
  dependabot_alerts_enabled_for_new_repositories               = true
  dependabot_security_updates_enabled_for_new_repositories     = true
  secret_scanning_enabled_for_new_repositories                 = true
  secret_scanning_push_protection_enabled_for_new_repositories = true
}

# Only GitHub's own actions, the platform's workflows and a short reviewed
# allow-list may run, and GitHub itself rejects any reference that is not a
# full commit SHA.
resource "github_actions_organization_permissions" "this" {
  enabled_repositories = "all"
  allowed_actions      = "selected"
  sha_pinning_required = true

  allowed_actions_config {
    github_owned_allowed = true
    verified_allowed     = false
    patterns_allowed = [
      "${var.platform_repository}/*",
      "anchore/sbom-action@*",
      "aws-actions/configure-aws-credentials@*",
    ]
  }
}

# GITHUB_TOKEN is read-only unless a workflow asks for more, job by job.
resource "github_actions_organization_workflow_permissions" "this" {
  organization_slug                = var.organization
  default_workflow_permissions     = "read"
  can_approve_pull_request_reviews = false
}

resource "github_organization_custom_properties" "classification" {
  count = var.enable_custom_properties ? 1 : 0

  property_name  = "classification"
  value_type     = "single_select"
  allowed_values = ["open", "internal", "restricted"]
  required       = true
  default_value  = "internal"
  description    = "Information classification; drives visibility and review rules."
}

resource "github_organization_custom_properties" "owner_team" {
  count = var.enable_custom_properties ? 1 : 0

  property_name = "owner-team"
  value_type    = "string"
  description   = "Team accountable for the repository."
}

# ---------------------------------------------------------------------------
# Teams
# ---------------------------------------------------------------------------
resource "github_team" "this" {
  for_each = local.teams

  name        = each.key
  description = each.value.description
  privacy     = "closed"
}

# ---------------------------------------------------------------------------
# The golden-path template repository
# ---------------------------------------------------------------------------
resource "github_repository" "template" {
  name        = "golden-path-template"
  description = "Template every new repository starts from. Managed by Terraform; do not edit by hand."
  visibility  = "public"
  is_template = true
  auto_init   = true

  has_issues             = false
  has_wiki               = false
  has_projects           = false
  allow_merge_commit     = false
  allow_rebase_merge     = false
  delete_branch_on_merge = true
}

resource "github_repository_vulnerability_alerts" "template" {
  repository = github_repository.template.name
  enabled    = true
}

resource "github_repository_file" "template" {
  for_each = local.template_files

  repository = github_repository.template.name
  branch     = "main"
  file       = each.value
  content = replace(
    replace(file("${local.template_dir}/${each.value}"), "__PLATFORM_REPO__", var.platform_repository),
    "__PLATFORM_SHA__", var.platform_sha,
  )
  commit_message      = "platform: sync ${each.value} from paved-road@${substr(var.platform_sha, 0, 7)}"
  overwrite_on_create = true
}

resource "github_team_repository" "template_platform" {
  team_id    = github_team.this["platform"].id
  repository = github_repository.template.name
  permission = "maintain"
}

# ---------------------------------------------------------------------------
# One golden-path repository per catalog entry
# ---------------------------------------------------------------------------
module "repository" {
  source   = "./modules/golden-repo"
  for_each = local.repositories

  name           = each.key
  description    = each.value.description
  visibility     = each.value.visibility
  classification = each.value.classification
  owner_team     = each.value.owner_team
  owner_team_id  = github_team.this[each.value.owner_team].id
  reader_team_ids = {
    for t in try(each.value.readers, []) : t => github_team.this[t].id
  }
  platform_team_id = github_team.this["platform"].id
  organization     = var.organization

  template_owner = var.organization
  template_repo  = github_repository.template.name

  plan                     = var.plan
  required_approvals       = each.value.classification == "restricted" ? max(2, var.required_approvals) : var.required_approvals
  require_code_scanning    = var.require_code_scanning
  platform_app_id          = var.platform_app_id
  enable_custom_properties = var.enable_custom_properties

  aws_deploy      = try(each.value.aws_deploy, false) && var.aws_account_id != ""
  aws_role_arn    = "arn:aws:iam::${var.aws_account_id}:role/gh-deploy-${each.key}"
  artifact_bucket = var.artifact_bucket

  # The template must contain the files before a repository is generated from it.
  depends_on = [github_repository_file.template, github_organization_custom_properties.classification]
}
