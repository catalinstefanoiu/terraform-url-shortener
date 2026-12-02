# Outputs: values printed after `apply` and readable with `terraform output`.

output "account_id" {
  description = "AWS account ID Terraform deploys into" # shown by `terraform output`
  value       = local.account_id                        # from the data source in locals.tf
}

output "table_name" {
  description = "Name of the DynamoDB table that stores short links" # shown by `terraform output`
  value       = module.app.table_name                                # passed up from the module
}

output "function_name" {
  description = "Name of the Lambda function" # shown by `terraform output`
  value       = module.app.function_name      # passed up from the module
}

output "api_url" {
  description = "Base URL of the HTTP API" # shown by `terraform output`
  value       = module.app.api_url         # passed up from the module
}

output "duration_alarm_name" {
  description = "Name of the optional duration alarm, or null when it is turned off" # shown by `terraform output`
  value       = module.app.duration_alarm_name                                       # passed up from the module
}
