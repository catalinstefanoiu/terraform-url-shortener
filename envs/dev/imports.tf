# Resources created by hand in the AWS console, adopted by Terraform without recreating them.

# Stage 7D: log group created in the console, now managed by the module.
import {
  to = module.app.aws_cloudwatch_log_group.api_access # address of the resource block inside the module
  id = "/aws/apigateway/url-shortener-dev-access"     # the log group name is its ID in AWS
}
