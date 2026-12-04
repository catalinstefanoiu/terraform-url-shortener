# Look up the account Terraform runs in.
data "aws_caller_identity" "current" {}

locals {
  account_id   = data.aws_caller_identity.current.account_id       # 145050022460
  state_bucket = "${var.project_name}-tfstate-${local.account_id}" # same name bootstrap/ gave the bucket
  environments = ["dev", "prod"]                                   # the environments CI may plan and apply
  region_acct  = "${var.aws_region}:${local.account_id}"           # eu-north-1:145050022460, the middle of most ARNs

  common_tags = {
    Project     = var.project_name
    Environment = "global" # shared by every environment
    ManagedBy   = "terraform"
  }
}
