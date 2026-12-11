# Unit tests for the url-shortener module: `terraform test`, run from modules/url-shortener.
# Mock providers: no AWS account, no credentials, nothing is created.
# Each `run` block is one test; they run in order, top to bottom.

mock_provider "aws" {
  # The fake provider invents 8-character strings; IAM needs real JSON, so give it a minimal policy.
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" # empty but valid policy
    }
  }

  # A real-looking account ID, so the boundary ARN is valid and predictable.
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }
}

mock_provider "archive" {} # the zip is never built, so app/dist/index.js does not need to exist

# Inputs shared by every run below; a run can override some of them.
variables {
  project_name       = "url-shortener"
  environment        = "dev"
  alert_emails       = { main = "alerts@example.com" } # example.com: a domain reserved for examples
  lambda_source_file = "dist/index.js"                 # never read (archive is mocked)
  lambda_zip_file    = "build/lambda.zip"              # never written
}

# Resource names follow the <project>-<environment>-<purpose> pattern.
run "names_use_project_and_environment" {
  command = plan # plan is enough: these values come straight from the configuration

  assert {
    condition     = aws_dynamodb_table.links.name == "url-shortener-dev-links"
    error_message = "Table name must be <project>-<environment>-links."
  }

  assert {
    condition     = aws_lambda_function.api.function_name == "url-shortener-dev-api"
    error_message = "Function name must be <project>-<environment>-api."
  }
}


# The Lambda role must always carry the project's permissions boundary (stage 9E).
run "lambda_role_has_permissions_boundary" {
  command = plan

  assert {
    condition     = aws_iam_role.lambda.permissions_boundary == "arn:aws:iam::123456789012:policy/url-shortener-lambda-boundary"
    error_message = "The Lambda role must use the url-shortener-lambda-boundary permissions boundary."
  }
}

# enable_duration_alarm is not set here, so its default (false) applies.
run "duration_alarm_off_by_default" {
  command = plan

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.lambda_duration) == 0 # count = 0
    error_message = "The duration alarm must not exist unless enable_duration_alarm is true."
  }

  assert {
    condition     = output.duration_alarm_name == null # tests can read module outputs too
    error_message = "duration_alarm_name must be null when the alarm is off."
  }
}

run "duration_alarm_at_80_percent_of_timeout" {
  command = plan

  variables {
    enable_duration_alarm = true # only for this run
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.lambda_duration[0].threshold == 4000 # 5 s x 1000 x 0.8
    error_message = "Duration alarm threshold must be 80% of the 5 s timeout (4000 ms)."
  }
}

run "one_subscription_per_email" {
  command = plan

  variables {
    alert_emails = { main = "a@example.com", backup = "b@example.com" } # two test addresses
  }

  assert {
    condition     = length(aws_sns_topic_subscription.email) == 2 # for_each: one per entry
    error_message = "There must be one email subscription per entry in alert_emails."
  }
}

# Guards the stage 9B fix (Trivy AWS-0001) and the stage 6 throttling.
run "api_stage_has_access_logs_and_throttling" {
  command = plan

  assert {
    # The log group ARN is only known after apply, so check the format we wrote instead.
    condition     = length(aws_apigatewayv2_stage.default.access_log_settings) == 1 && strcontains(aws_apigatewayv2_stage.default.access_log_settings[0].format, "$context.requestId")
    error_message = "The API stage must write JSON access logs that include the request ID."
  }

  assert {
    condition     = aws_apigatewayv2_stage.default.default_route_settings[0].throttling_rate_limit == 5
    error_message = "The API stage must be throttled to 5 requests per second."
  }
}

# Negative tests: bad input must be rejected by the variable validations.
run "rejects_unknown_environment" {
  command = plan

  variables {
    environment = "staging" # neither dev nor prod
  }

  expect_failures = [var.environment] # passes only if this validation rejects the value
}

run "rejects_invalid_email" {
  command = plan

  variables {
    alert_emails = { main = "not-an-email" } # no @
  }

  expect_failures = [var.alert_emails] # passes only if the email validation rejects the value
}
