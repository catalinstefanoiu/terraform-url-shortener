# Monitoring: an email when the Lambda function starts failing.

# A mailbox where the alerts are published, each subscriber receives a copy.
resource "aws_sns_topic" "alerts" {
  name = "${local.name_prefix}-alerts" # url-shortener-dev-alerts
}

# One email subscriber per entry in var.alert_emails; each one must click the confirmation link.
resource "aws_sns_topic_subscription" "email" {
  # for_each cannot use sensitive values, so it loops over the labels only (they are not secret).
  for_each = nonsensitive(toset(keys(var.alert_emails))) # e.g. ["main"]

  topic_arn = aws_sns_topic.alerts.arn   # subscribe to the topic above
  protocol  = "email"                    # deliver as a plain email
  endpoint  = var.alert_emails[each.key] # the address for this label, still sensitive
}

# Alarm: watches the function's Errors metric and notifies the topic.
resource "aws_cloudwatch_metric_alarm" "lambda_errors" {
  alarm_name        = "${local.name_prefix}-lambda-errors"               # url-shortener-dev-lambda-errors
  alarm_description = "The API Lambda function threw at least one error" # shown in the email

  namespace   = "AWS/Lambda" # metrics that Lambda publishes by itself
  metric_name = "Errors"     # invocations that ended in an error (not 400/404 responses)
  dimensions = {
    FunctionName = aws_lambda_function.api.function_name # only our function
  }

  statistic           = "Sum"                           # add up the errors in each period
  period              = 60                              # period length, in seconds
  evaluation_periods  = 1                               # one bad period is enough
  comparison_operator = "GreaterThanOrEqualToThreshold" # Sum >= threshold
  threshold           = 1                               # at least 1 error
  treat_missing_data  = "notBreaching"                  # no traffic = OK, not "insufficient data"

  alarm_actions = [aws_sns_topic.alerts.arn] # email when it goes into ALARM
  ok_actions    = [aws_sns_topic.alerts.arn] # email when it is back to OK
}

# Optional alarm: the function is getting close to its timeout (created only when enabled).
resource "aws_cloudwatch_metric_alarm" "lambda_duration" {
  count = var.enable_duration_alarm ? 1 : 0 # 1 = create it, 0 = no alarm at all

  alarm_name        = "${local.name_prefix}-lambda-duration"            # url-shortener-dev-lambda-duration
  alarm_description = "The API Lambda function is close to its timeout" # shown in the email

  namespace   = "AWS/Lambda" # metrics that Lambda publishes by itself
  metric_name = "Duration"   # time spent per invocation, in milliseconds
  dimensions = {
    FunctionName = aws_lambda_function.api.function_name # only our function
  }

  statistic           = "Maximum"                                    # the slowest invocation in each period
  period              = 60                                           # period length, in seconds
  evaluation_periods  = 1                                            # one slow period is enough
  comparison_operator = "GreaterThanOrEqualToThreshold"              # Maximum >= threshold
  threshold           = aws_lambda_function.api.timeout * 1000 * 0.8 # 80% of the timeout: 5 s -> 4000 ms
  treat_missing_data  = "notBreaching"                               # no traffic = OK

  alarm_actions = [aws_sns_topic.alerts.arn] # email when it goes into ALARM
  ok_actions    = [aws_sns_topic.alerts.arn] # email when it is back to OK
}
