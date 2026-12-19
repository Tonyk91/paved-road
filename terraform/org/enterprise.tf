# ---------------------------------------------------------------------------
# Enterprise path (not applied on the demo organization)
#
# On GitHub Free, rulesets exist per repository, so modules/golden-repo puts
# one on every repository. On GitHub Enterprise Cloud the same intent is one
# organization ruleset that targets repositories by custom property, plus a
# REQUIRED WORKFLOW: the platform guardrails run in every repository whether
# or not the team's own ci.yml calls them, and a team cannot delete them.
#
# This is written, validated by `terraform validate`, and switched off by
# default because the demo organization runs on the Free plan.
# ---------------------------------------------------------------------------
data "github_repository" "platform" {
  count     = var.plan == "enterprise" ? 1 : 0
  full_name = var.platform_repository
}

resource "github_organization_ruleset" "restricted_code" {
  count = var.plan == "enterprise" ? 1 : 0

  name        = "restricted-code"
  target      = "branch"
  enforcement = "active"

  conditions {
    ref_name {
      include = ["~DEFAULT_BRANCH"]
      exclude = []
    }
    repository_property {
      include {
        name            = "classification"
        property_values = ["restricted"]
      }
    }
  }

  rules {
    deletion                = true
    non_fast_forward        = true
    required_linear_history = true
    required_signatures     = true

    pull_request {
      required_approving_review_count   = 2
      require_code_owner_review         = true
      require_last_push_approval        = true
      dismiss_stale_reviews_on_push     = true
      required_review_thread_resolution = true
    }

    required_workflows {
      required_workflow {
        repository_id = data.github_repository.platform[0].repo_id
        path          = ".github/workflows/reusable-guardrails.yml"
        ref           = var.platform_sha
      }
    }
  }
}
