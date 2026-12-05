# AWS rules only. Runs in CI (Linux); on Windows, Smart App Control blocks the unsigned plugin.
tflint {
  required_version = ">= 0.66"
}

config {
  call_module_type = "local"
}

plugin "terraform" {
  enabled = false # Terraform language rules live in .tflint.hcl
}

plugin "aws" {
  enabled = true
  version = "0.50.0"
  source  = "github.com/terraform-linters/tflint-ruleset-aws"
}