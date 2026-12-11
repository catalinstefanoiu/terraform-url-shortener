# Public HTTP API in front of the Lambda function: turns HTTP requests into Lambda events.

resource "aws_apigatewayv2_api" "http" {
  name          = "${local.name_prefix}-http-api" # url-shortener-dev-http-api
  protocol_type = "HTTP"                          # HTTP API (simpler and cheaper than REST API)
}

# Where the routes send their requests: the Lambda function.
resource "aws_apigatewayv2_integration" "lambda" {
  api_id                 = aws_apigatewayv2_api.http.id       # part of the API above
  integration_type       = "AWS_PROXY"                        # whole request in, function's response out unchanged
  integration_method     = "POST"                             # API Gateway calls Lambda's Invoke API, always a POST
  integration_uri        = aws_lambda_function.api.invoke_arn # invoke_arn, not arn (see Attribute Reference)
  payload_format_version = "2.0"                              # event format handler.ts expects; default is 1.0
}

/*resource "aws_apigatewayv2_route" "create_link" {
  api_id    = aws_apigatewayv2_api.http.id                             # part of the API above
  route_key = "POST /links"                                            # becomes event.routeKey
  target    = "integrations/${aws_apigatewayv2_integration.lambda.id}" # send to the Lambda integration
}

resource "aws_apigatewayv2_route" "redirect" {
  api_id    = aws_apigatewayv2_api.http.id                             # part of the API above
  route_key = "GET /{code}"                                            # {code} -> event.pathParameters.code
  target    = "integrations/${aws_apigatewayv2_integration.lambda.id}" # same integration
}*/

# One route per entry in local.route_keys, all sent to the same Lambda integration.
resource "aws_apigatewayv2_route" "routes" {
  for_each = local.route_keys # one instance per route key

  api_id    = aws_apigatewayv2_api.http.id                             # part of the API above
  route_key = each.key                                                 # "POST /links" or "GET /{code}"
  target    = "integrations/${aws_apigatewayv2_integration.lambda.id}" # send to the Lambda integration
}

# $default stage: the API is served at the root URL, with no stage name in the path.
resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.http.id # stage of the API above
  name        = "$default"                   # special name: no stage name in the URL
  auto_deploy = true                         # route and integration changes go live automatically

  # Public endpoint: cap the traffic so a flood of requests cannot run up the bill.
  default_route_settings {
    throttling_rate_limit  = 5  # requests per second, on average
    throttling_burst_limit = 10 # short spikes allowed above the average
  }

  # Access logs: one JSON line per request, written to the log group below.
  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api_access.arn
    format = jsonencode({
      requestId        = "$context.requestId"
      requestTime      = "$context.requestTime"
      httpMethod       = "$context.httpMethod"
      routeKey         = "$context.routeKey"
      status           = "$context.status"
      responseLength   = "$context.responseLength"
      latencyMs        = "$context.responseLatency"
      integrationError = "$context.integrationErrorMessage"
    })
  }
}

# Resource-based policy on the function: lets this API, and only this API, invoke it.
resource "aws_lambda_permission" "apigw" {
  statement_id  = "AllowInvokeFromApiGateway"                    # label of this rule in the policy
  action        = "lambda:InvokeFunction"                        # the right to run the function
  function_name = aws_lambda_function.api.function_name          # on our function
  principal     = "apigateway.amazonaws.com"                     # granted to the API Gateway service
  source_arn    = "${aws_apigatewayv2_api.http.execution_arn}/*" # but only when the call comes from this API
}

# Log group for the API's access logs (stage 7D: created by hand in dev, then imported).
resource "aws_cloudwatch_log_group" "api_access" {
  name              = "/aws/apigateway/${local.name_prefix}-access" # /aws/apigateway/url-shortener-dev-access
  retention_in_days = 14                                            # same as the Lambda logs
}
