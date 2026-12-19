variable "name" { type = string }
variable "description" { type = string }
variable "organization" { type = string }

variable "visibility" {
  type = string
  validation {
    condition     = contains(["public", "private"], var.visibility)
    error_message = "visibility must be public or private."
  }
}

variable "classification" {
  type = string
  validation {
    condition     = contains(["open", "internal", "restricted"], var.classification)
    error_message = "classification must be open, internal or restricted."
  }
}

variable "owner_team" { type = string }
variable "owner_team_id" { type = string }
variable "platform_team_id" { type = string }

variable "reader_team_ids" {
  description = "Extra teams with read access, name => id."
  type        = map(string)
  default     = {}
}

variable "template_owner" { type = string }
variable "template_repo" { type = string }

variable "plan" { type = string }
variable "required_approvals" { type = number }
variable "require_code_scanning" { type = bool }
variable "enable_custom_properties" { type = bool }

variable "platform_app_id" {
  type    = number
  default = null
}

variable "aws_deploy" {
  type    = bool
  default = false
}

variable "aws_role_arn" {
  type    = string
  default = ""
}

variable "artifact_bucket" {
  type    = string
  default = ""
}

variable "required_checks" {
  description = "Status checks that must pass on main (job names from the golden-path ci.yml)."
  type        = list(string)
  default = [
    "ci / lint",
    "ci / test",
    "guardrails / pinned-actions",
    "codeql / analyze",
  ]
}
