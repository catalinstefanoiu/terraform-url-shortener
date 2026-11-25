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

variable "alert_email" {
  description = "Email address that receives the alarm notifications" # used in monitoring.tf
  type        = string                                                # plain text
  sensitive   = true                                                  # stays hidden inside the module too

  validation {
    condition     = can(regex("^[^@ ]+@[^@ ]+[.][^@ ]+$", var.alert_email)) # something@something.something
    error_message = "alert_email must look like an email address, e.g. name@example.com."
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
