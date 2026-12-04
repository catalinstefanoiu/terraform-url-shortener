# AWS provider for the global root. Applied only from this laptop, with my own credentials (~/.aws).
provider "aws" {
  region = var.aws_region # eu-north-1

  # Tags applied automatically to every resource created here
  default_tags {
    tags = local.common_tags
  }
}
