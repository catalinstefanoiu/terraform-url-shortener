# Terraform and provider version constraints for the global root (no archive provider needed here).
terraform {
  required_version = ">= 1.10" # S3-native state locking needs 1.10+

  required_providers {
    aws = {
      source  = "hashicorp/aws" # official AWS provider from the Terraform Registry
      version = "~> 6.0"        # any 6.x release, never 7.0
    }
  }
}
