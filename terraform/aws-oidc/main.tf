# GitHub Actions -> AWS without stored keys.
#
# AWS trusts GitHub's OIDC issuer. Each repository that asks for deploys in the
# catalog gets its OWN role, and the role can only be assumed by a token whose
# subject is exactly that repository's "production" environment. A workflow in
# another repository, on another branch or outside the gated environment gets
# "AccessDenied" from STS, even inside the same organization.

terraform {
  required_version = ">= 1.9"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
  default_tags {
    tags = {
      managed-by = "paved-road"
      stack      = "aws-oidc"
    }
  }
}

variable "aws_region" {
  type    = string
  default = "eu-north-1"
}

variable "github_organization" {
  description = "GitHub organization whose repositories may deploy."
  type        = string
}

data "aws_caller_identity" "current" {}

locals {
  issuer = "token.actions.githubusercontent.com"

  catalog = yamldecode(file("${path.module}/../../catalog/repositories.yaml")).repositories

  # Same rule as policy/catalog.rego: restricted code never uses this path.
  deployers = {
    for r in local.catalog : r.name => r
    if try(r.aws_deploy, false) && r.classification != "restricted"
  }
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://${local.issuer}"
  client_id_list = ["sts.amazonaws.com"]
}

# --- Artifact bucket: private, encrypted, versioned, TLS only --------------
resource "aws_s3_bucket" "artifacts" {
  bucket = "paved-road-artifacts-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket_public_access_block" "artifacts" {
  bucket                  = aws_s3_bucket.artifacts.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "aws:kms"
    }
    bucket_key_enabled = true
  }
}

data "aws_iam_policy_document" "tls_only" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.artifacts.arn, "${aws_s3_bucket.artifacts.arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  policy = data.aws_iam_policy_document.tls_only.json
}

# --- One role per deploying repository ---------------------------------------
data "aws_iam_policy_document" "trust" {
  for_each = local.deployers

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.issuer}:aud"
      values   = ["sts.amazonaws.com"]
    }
    # Exact match, no wildcards: this repository, production environment only.
    condition {
      test     = "StringEquals"
      variable = "${local.issuer}:sub"
      values   = ["repo:${var.github_organization}/${each.key}:environment:production"]
    }
  }
}

data "aws_iam_policy_document" "deploy" {
  for_each = local.deployers

  statement {
    sid       = "WriteOwnArtifactsOnly"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.artifacts.arn}/artifacts/${each.key}/*"]
  }
}

resource "aws_iam_role" "deploy" {
  for_each = local.deployers

  name                 = "gh-deploy-${each.key}"
  description          = "Assumed by ${var.github_organization}/${each.key} (environment: production) via GitHub OIDC."
  assume_role_policy   = data.aws_iam_policy_document.trust[each.key].json
  max_session_duration = 3600
}

resource "aws_iam_role_policy" "deploy" {
  for_each = local.deployers

  name   = "deploy"
  role   = aws_iam_role.deploy[each.key].id
  policy = data.aws_iam_policy_document.deploy[each.key].json
}

output "artifact_bucket" {
  value = aws_s3_bucket.artifacts.bucket
}

output "aws_account_id" {
  value = data.aws_caller_identity.current.account_id
}

output "deploy_roles" {
  value = { for name, role in aws_iam_role.deploy : name => role.arn }
}
