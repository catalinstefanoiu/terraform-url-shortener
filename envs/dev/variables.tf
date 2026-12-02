# Input variables: values that can change without editing the code.

variable "aws_region" {
  description = "AWS region where all resources are created"
  type        = string
  default     = "eu-north-1"
}

variable "project_name" {
  description = "Short project name, used as a prefix for resource names and in tags"
  type        = string
  default     = "url-shortener"

  validation {
    # S3 bucket names allow only lowercase letters, digits and hyphens
    condition     = can(regex("^[a-z0-9-]+$", var.project_name))
    error_message = "project_name may contain only lowercase letters, digits and hyphens."
  }
}

variable "environment" {
  description = "Deployment environment"
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be either \"dev\" or \"prod\"."
  }
}

variable "alert_emails" {
  description = "Email addresses that receive the alarm notifications, keyed by a short label" # e.g. { main = "..." }
  type        = map(string)                                                                    # label => email address
  sensitive   = true                                                                           # addresses stay hidden in plan output

  validation {
    condition     = alltrue([for email in values(var.alert_emails) : can(regex("^[^@ ]+@[^@ ]+[.][^@ ]+$", email))]) # every value looks like an email
    error_message = "Every value in alert_emails must look like an email address, e.g. name@example.com."
  }
}

variable "enable_duration_alarm" {
  description = "Create an extra alarm when the function gets close to its timeout" # optional resource
  type        = bool                                                                # true or false
  default     = false                                                               # off unless turned on in terraform.tfvars
}
