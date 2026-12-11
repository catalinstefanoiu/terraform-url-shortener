# Providers this module needs. No provider block here: the module uses the
# aws provider configured in the root module (region, default tags).
terraform {
  required_version = ">= 1.10" # same minimum as the root modules
  required_providers {
    aws = {
      source  = "hashicorp/aws" # same provider as the root module
      version = "~> 6.0"        # any 6.x release
    }

    archive = {
      source  = "hashicorp/archive" # zips the Lambda code (lambda.tf)
      version = "~> 2.8"            # any 2.x release from 2.8 on
    }
  }
}
