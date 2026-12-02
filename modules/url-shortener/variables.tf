# Inputs of the module: the values the caller passes in `module "app" { ... }`.

variable "project_name" {
  description = "Short project name, used as a prefix for resource names" # shown in docs and errors
  type        = string                                                    # plain text

  validation {
    condition     = can(regex("^[a-z0-9-]+$", var.project_name)) # lowercase letters, digits, hyphens
    error_message = "project_name may contain only lowercase letters, digits and hyphens."
  }
}

variable "environment" {
  description = "Deployment environment, e.g. dev or prod" # becomes part of every name
  type        = string                                     # plain text

  validation {
    condition     = contains(["dev", "prod"], var.environment) # only these two values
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

variable "lambda_source_file" {
  description = "Path to the bundled Lambda code (app/dist/index.js)" # built by `npm run build`
  type        = string                                                # a file path
}

variable "lambda_zip_file" {
  description = "Path where the zip uploaded to Lambda is written" # git-ignored build/ folder
  type        = string                                             # a file path
}

variable "enable_duration_alarm" {
  description = "Create an extra alarm when the function gets close to its timeout" # optional resource
  type        = bool                                                                # true or false
  default     = false                                                               # off unless turned on in terraform.tfvars
}
