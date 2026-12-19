terraform {
  required_version = ">= 1.9"

  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.13"
    }
  }

  # State is local for the demo. In production: a remote backend with locking
  # (S3 + native lock file, or HCP Terraform), configured with
  #   terraform init -backend-config=backend.hcl
  # so CI plan/apply and the drift job all see the same state.
}

# Authentication comes from the environment, never from this code:
#   local:  GITHUB_TOKEN=$(gh auth token)   (needs admin:org)
#   CI:     a short-lived GitHub App installation token (platform.yml)
provider "github" {
  owner = var.organization
}
