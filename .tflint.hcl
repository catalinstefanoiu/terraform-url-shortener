# TFLint configuration, shared by every Terraform folder (run with --recursive).
tflint {
  required_version = ">= 0.66"
}

config {
  call_module_type = "local" # also check modules/url-shortener with the values envs/ pass to it
}

# AWS rules live in .tflint-aws.hcl (CI only: Smart App Control blocks the unsigned plugin on Windows).
plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

# Extra rules, not in the "recommended" preset.
rule "terraform_documented_variables" {
  enabled = true
}

rule "terraform_documented_outputs" {
  enabled = true
}

rule "terraform_naming_convention" {
  enabled = true
}

rule "terraform_unused_required_providers" {
  enabled = true
}