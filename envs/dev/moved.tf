# The resources moved into module "app": same objects in AWS, new addresses in the state.
# Without these blocks Terraform would destroy the old addresses and create new ones.

# From dynamodb.tf
moved {
  from = aws_dynamodb_table.links            # old address, in the root module
  to   = module.app.aws_dynamodb_table.links # new address, inside module "app"
}

# From iam.tf
moved {
  from = aws_iam_role.lambda            # old address, in the root module
  to   = module.app.aws_iam_role.lambda # new address, inside module "app"
}
moved {
  from = aws_iam_role_policy.lambda            # old address, in the root module
  to   = module.app.aws_iam_role_policy.lambda # new address, inside module "app"
}

# From lambda.tf
moved {
  from = aws_cloudwatch_log_group.lambda            # old address, in the root module
  to   = module.app.aws_cloudwatch_log_group.lambda # new address, inside module "app"
}
moved {
  from = aws_lambda_function.api            # old address, in the root module
  to   = module.app.aws_lambda_function.api # new address, inside module "app"
}

# From apigateway.tf
moved {
  from = aws_apigatewayv2_api.http            # old address, in the root module
  to   = module.app.aws_apigatewayv2_api.http # new address, inside module "app"
}
moved {
  from = aws_apigatewayv2_integration.lambda            # old address, in the root module
  to   = module.app.aws_apigatewayv2_integration.lambda # new address, inside module "app"
}
moved {
  from = aws_apigatewayv2_route.create_link            # old address, in the root module
  to   = module.app.aws_apigatewayv2_route.create_link # new address, inside module "app"
}
moved {
  from = aws_apigatewayv2_route.redirect            # old address, in the root module
  to   = module.app.aws_apigatewayv2_route.redirect # new address, inside module "app"
}
moved {
  from = aws_apigatewayv2_stage.default            # old address, in the root module
  to   = module.app.aws_apigatewayv2_stage.default # new address, inside module "app"
}
moved {
  from = aws_lambda_permission.apigw            # old address, in the root module
  to   = module.app.aws_lambda_permission.apigw # new address, inside module "app"
}

# From monitoring.tf
moved {
  from = aws_sns_topic.alerts            # old address, in the root module
  to   = module.app.aws_sns_topic.alerts # new address, inside module "app"
}
moved {
  from = aws_sns_topic_subscription.email            # old address, in the root module
  to   = module.app.aws_sns_topic_subscription.email # new address, inside module "app"
}
moved {
  from = aws_cloudwatch_metric_alarm.lambda_errors            # old address, in the root module
  to   = module.app.aws_cloudwatch_metric_alarm.lambda_errors # new address, inside module "app"
}
