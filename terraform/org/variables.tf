variable "organization" {
  description = "GitHub organization this stack manages."
  type        = string
}

variable "billing_email" {
  description = "Billing e-mail of the organization (required by the organization settings API)."
  type        = string
  sensitive   = true
}

variable "plan" {
  description = "GitHub plan: free, team or enterprise. Decides which features can be applied."
  type        = string
  default     = "free"

  validation {
    condition     = contains(["free", "team", "enterprise"], var.plan)
    error_message = "plan must be free, team or enterprise."
  }
}

variable "platform_repository" {
  description = "owner/name of the repository hosting the reusable workflows."
  type        = string
  default     = "Tonyk91/paved-road"
}

variable "platform_sha" {
  description = "Commit of platform_repository that golden-path repositories pin to."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{40}$", var.platform_sha))
    error_message = "platform_sha must be a full 40-character commit SHA (tags and branches can be moved)."
  }
}

variable "platform_app_id" {
  description = "Numeric ID of the platform GitHub App; allowed to bypass rulesets so Terraform can manage files. null = none."
  type        = number
  default     = null
}

variable "required_approvals" {
  description = "Approvals required on main (restricted repositories get at least 2)."
  type        = number
  default     = 1
}

variable "require_code_scanning" {
  description = "Block merges while CodeQL reports high-severity alerts."
  type        = bool
  default     = true
}

variable "enable_custom_properties" {
  description = "Tag repositories with classification/owner-team custom properties."
  type        = bool
  default     = true
}

variable "aws_account_id" {
  description = "AWS account hosting the deploy roles from terraform/aws-oidc. Empty = no AWS wiring."
  type        = string
  default     = ""
}

variable "artifact_bucket" {
  description = "S3 bucket from terraform/aws-oidc that deploy jobs upload to."
  type        = string
  default     = ""
}
