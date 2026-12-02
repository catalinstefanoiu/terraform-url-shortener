# Outputs of the module: the only values the caller can read (module.app.<name>).

output "table_name" {
  description = "Name of the DynamoDB table that stores short links" # url-shortener-dev-links
  value       = aws_dynamodb_table.links.name                        # read by the root outputs.tf
}

output "function_name" {
  description = "Name of the Lambda function"         # url-shortener-dev-api
  value       = aws_lambda_function.api.function_name # used with `aws lambda invoke`
}

output "api_url" {
  description = "Base URL of the HTTP API"             # https://<id>.execute-api.eu-north-1.amazonaws.com
  value       = aws_apigatewayv2_api.http.api_endpoint # used with curl
}

output "duration_alarm_name" {
  description = "Name of the optional duration alarm, or null when it is turned off" # url-shortener-dev-lambda-duration
  value       = one(aws_cloudwatch_metric_alarm.lambda_duration[*].alarm_name)       # [*] = 0 or 1 names; one() = that name or null
}
