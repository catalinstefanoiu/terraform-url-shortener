# Values computed inside the module from its inputs.
locals {
  name_prefix = "${var.project_name}-${var.environment}" # url-shortener-dev
}
