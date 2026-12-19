terraform {
  required_providers {
    github = {
      source = "integrations/github"
    }
  }
}

locals {
  public = var.visibility == "public"

  # On GitHub Free, rulesets and secret scanning only work on public
  # repositories. Team/Enterprise unlock them for private ones too.
  rulesets_supported = local.public || var.plan != "free"
}

resource "github_repository" "this" {
  name        = var.name
  description = var.description
  visibility  = var.visibility
  topics      = ["paved-road", "classification-${var.classification}", "team-${var.owner_team}"]

  template {
    owner      = var.template_owner
    repository = var.template_repo
  }

  has_issues             = true
  has_wiki               = false
  has_projects           = false
  allow_merge_commit     = false
  allow_rebase_merge     = false
  allow_squash_merge     = true
  allow_auto_merge       = true
  allow_update_branch    = true
  delete_branch_on_merge = true

  # Restricted code may not leave the organization through forks.
  allow_forking = var.classification == "open"

  dynamic "security_and_analysis" {
    for_each = local.public ? [1] : []
    content {
      secret_scanning {
        status = "enabled"
      }
      secret_scanning_push_protection {
        status = "enabled"
      }
    }
  }

  lifecycle {
    # Created from the template once; later template changes reach existing
    # repositories through Dependabot pins, not by re-creating them.
    ignore_changes = [template]
  }
}

resource "github_repository_vulnerability_alerts" "this" {
  repository = github_repository.this.name
  enabled    = true
}

resource "github_repository_dependabot_security_updates" "this" {
  repository = github_repository.this.name
  enabled    = true

  # Security updates need vulnerability alerts switched on first.
  depends_on = [github_repository_vulnerability_alerts.this]
}

# --- Access: the owner team maintains, the platform team administers,
# --- reader teams can read. Nobody gets access as an individual.
resource "github_team_repository" "owner" {
  team_id    = var.owner_team_id
  repository = github_repository.this.name
  permission = "maintain"
}

resource "github_team_repository" "platform" {
  team_id    = var.platform_team_id
  repository = github_repository.this.name
  permission = "admin"
}

resource "github_team_repository" "readers" {
  for_each = var.reader_team_ids

  team_id    = each.value
  repository = github_repository.this.name
  permission = "pull"
}

resource "github_repository_file" "codeowners" {
  repository          = github_repository.this.name
  branch              = "main"
  file                = ".github/CODEOWNERS"
  content             = <<-EOT
    # Managed by the platform (paved-road). Changes here are overwritten.
    *                     @${var.organization}/${var.owner_team}
    /.github/             @${var.organization}/platform
  EOT
  commit_message      = "platform: set CODEOWNERS"
  overwrite_on_create = true
}

resource "github_repository_custom_property" "classification" {
  count = var.enable_custom_properties ? 1 : 0

  repository     = github_repository.this.name
  property_name  = "classification"
  property_type  = "single_select"
  property_value = [var.classification]
}

resource "github_repository_custom_property" "owner_team" {
  count = var.enable_custom_properties ? 1 : 0

  repository     = github_repository.this.name
  property_name  = "owner-team"
  property_type  = "string"
  property_value = [var.owner_team]
}

# --- Ruleset on the default branch ------------------------------------------
resource "github_repository_ruleset" "main" {
  count = local.rulesets_supported ? 1 : 0

  name        = "main-protection"
  repository  = github_repository.this.name
  target      = "branch"
  enforcement = "active"

  conditions {
    ref_name {
      include = ["~DEFAULT_BRANCH"]
      exclude = []
    }
  }

  # Repository admins (the platform team) may merge a PR without waiting for
  # checks in an emergency, but never push directly. Every bypass is logged.
  bypass_actors {
    actor_id    = 5
    actor_type  = "RepositoryRole"
    bypass_mode = "pull_request"
  }

  # The platform GitHub App keeps CODEOWNERS and template files in sync.
  dynamic "bypass_actors" {
    for_each = var.platform_app_id == null ? [] : [var.platform_app_id]
    content {
      actor_id    = bypass_actors.value
      actor_type  = "Integration"
      bypass_mode = "always"
    }
  }

  rules {
    deletion                = true
    non_fast_forward        = true
    required_linear_history = true

    pull_request {
      required_approving_review_count   = var.required_approvals
      require_code_owner_review         = true
      dismiss_stale_reviews_on_push     = true
      require_last_push_approval        = var.classification == "restricted"
      required_review_thread_resolution = true
      allowed_merge_methods             = ["squash"]
    }

    required_status_checks {
      strict_required_status_checks_policy = false
      do_not_enforce_on_create             = true

      dynamic "required_check" {
        for_each = var.required_checks
        content {
          context = required_check.value
        }
      }
    }

    dynamic "required_code_scanning" {
      for_each = var.require_code_scanning ? [1] : []
      content {
        required_code_scanning_tool {
          tool                      = "CodeQL"
          alerts_threshold          = "errors"
          security_alerts_threshold = "high_or_higher"
        }
      }
    }
  }

  # CODEOWNERS is written before the rules lock the branch.
  depends_on = [github_repository_file.codeowners]
}

# Tags: only the platform (or the App) may create or move release tags.
resource "github_repository_ruleset" "release_tags" {
  count = local.rulesets_supported ? 1 : 0

  name        = "release-tags"
  repository  = github_repository.this.name
  target      = "tag"
  enforcement = "active"

  conditions {
    ref_name {
      include = ["refs/tags/v*"]
      exclude = []
    }
  }

  bypass_actors {
    actor_id    = 5
    actor_type  = "RepositoryRole"
    bypass_mode = "always"
  }

  rules {
    update           = true
    deletion         = true
    non_fast_forward = true
  }
}

# --- Deploys: an environment with a human gate, wired to the AWS role ------
resource "github_repository_environment" "production" {
  count = var.aws_deploy ? 1 : 0

  repository          = github_repository.this.name
  environment         = "production"
  prevent_self_review = true
  can_admins_bypass   = false

  reviewers {
    teams = [tonumber(var.platform_team_id)]
  }

  deployment_branch_policy {
    protected_branches     = true
    custom_branch_policies = false
  }
}

resource "github_actions_variable" "role_arn" {
  count = var.aws_deploy ? 1 : 0

  repository    = github_repository.this.name
  variable_name = "AWS_DEPLOY_ROLE_ARN"
  value         = var.aws_role_arn
}

resource "github_actions_variable" "bucket" {
  count = var.aws_deploy ? 1 : 0

  repository    = github_repository.this.name
  variable_name = "ARTIFACT_BUCKET"
  value         = var.artifact_bucket
}
