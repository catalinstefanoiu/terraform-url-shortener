# Refactorings inside the module: same API routes in AWS, new addresses in the state.

# Stage 6B: the two route resources became one resource with for_each.
moved {
  from = aws_apigatewayv2_route.create_link           # old address: a separate resource
  to   = aws_apigatewayv2_route.routes["POST /links"] # new address: the instance with this key
}
moved {
  from = aws_apigatewayv2_route.redirect              # old address: a separate resource
  to   = aws_apigatewayv2_route.routes["GET /{code}"] # new address: the instance with this key
}

# Stage 6C: the single subscription became one instance per label in var.alert_emails.
moved {
  from = aws_sns_topic_subscription.email         # old address: one subscription
  to   = aws_sns_topic_subscription.email["main"] # new address: the instance labelled "main"
}
