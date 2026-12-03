# Input variables of the global root.

variable "aws_region" {
  description = "AWS region of the provider (IAM itself is global)"
  type        = string
  default     = "eu-north-1"
}

variable "project_name" {
  description = "Short project name, used in role names and tags"
  type        = string
  default     = "url-shortener"
}

variable "github_sub_prefix" {
  description = "Start of the OIDC sub claim for this repo (immutable format: owner@id/repo@id)" # see NOTES.md, 8B
  type        = string
  default     = "repo:catalinstefanoiu@126771145/terraform-url-shortener@1455251711" # from: gh api repos/<owner>/<repo>/actions/oidc/customization/sub

  validation {
    condition     = startswith(var.github_sub_prefix, "repo:") # every GitHub sub claim starts with repo:
    error_message = "github_sub_prefix must start with \"repo:\"."
  }
}
