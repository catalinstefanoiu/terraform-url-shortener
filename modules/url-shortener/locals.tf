# Values computed inside the module from its inputs.
locals {
  name_prefix = "${var.project_name}-${var.environment}" # url-shortener-dev

  # Every route of the HTTP API; to add a route, add a line here.
  route_keys = toset([
    "POST /links", # create a short link
    "GET /{code}", # redirect to the long URL
  ])
}
