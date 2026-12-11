# Permissions boundary for the Lambda execution roles that CI creates (url-shortener-<env>-lambda).
# A boundary grants nothing by itself: it is an upper limit. Effective permissions = role policy AND boundary.

data "aws_iam_policy_document" "lambda_boundary" {
  # Data in the project's DynamoDB tables (the app uses GetItem and PutItem today).
  statement {
    sid       = "LinksTableData"
    actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem", "dynamodb:Query"]
    resources = ["arn:aws:dynamodb:${local.region_acct}:table/${var.project_name}-*"]
  }

  # Write logs to the project's Lambda log groups only.
  statement {
    sid       = "OwnLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["arn:aws:logs:${local.region_acct}:log-group:/aws/lambda/${var.project_name}-*:*"]
  }
}

resource "aws_iam_policy" "lambda_boundary" {
  name        = "${var.project_name}-lambda-boundary" # url-shortener-lambda-boundary
  description = "Upper limit for the Lambda execution roles of ${var.project_name}"
  policy      = data.aws_iam_policy_document.lambda_boundary.json
}
