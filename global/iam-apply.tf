# Role "apply": runs `terraform apply` for dev and prod after a merge, limited to this project's resources.

# Trust policy: only jobs of this repo that use the GitHub environment "dev" or "prod".
data "aws_iam_policy_document" "apply_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"] # trade a GitHub OIDC token for temporary AWS keys

    principals {
      type        = "Federated"                                  # an external identity provider
      identifiers = [aws_iam_openid_connect_provider.github.arn] # the GitHub provider from oidc.tf
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud" # audience of the token
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"                                       # identity of the job
      values   = [for env in local.environments : "${var.github_sub_prefix}:environment:${env}"] # ...:environment:dev OR ...:environment:prod
    }
  }
}

resource "aws_iam_role" "apply" {
  name               = "github-actions-${var.project_name}-apply" # github-actions-*, so the role/url-shortener-* rules below never match it
  description        = "GitHub Actions: terraform apply for dev and prod (this project only)"
  assume_role_policy = data.aws_iam_policy_document.apply_assume.json
}

# What the role may do: only resources whose names start with the project name.
data "aws_iam_policy_document" "apply_permissions" {
  # Terraform state: list the bucket, then read, write and lock dev/* and prod/*. Never global/*.
  statement {
    sid       = "StateBucketList"
    actions   = ["s3:ListBucket"]
    resources = ["arn:aws:s3:::${local.state_bucket}"]
  }

  statement {
    sid       = "StateFiles"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = [for env in local.environments : "arn:aws:s3:::${local.state_bucket}/${env}/*"] # state + .tflock of dev and prod
  }

  statement {
    sid       = "DynamoDbTables"
    actions   = ["dynamodb:*"]
    resources = ["arn:aws:dynamodb:${local.region_acct}:table/${var.project_name}-*"] # url-shortener-dev-links, url-shortener-prod-links
  }

  statement {
    sid       = "LambdaFunctions"
    actions   = ["lambda:*"]
    resources = ["arn:aws:lambda:${local.region_acct}:function:${var.project_name}-*"] # url-shortener-dev-api, url-shortener-prod-api
  }

  # The execution role of each Lambda function: url-shortener-dev-lambda, url-shortener-prod-lambda.
  statement {
    sid = "LambdaExecutionRoles"
    actions = [
      "iam:DeleteRole", "iam:GetRole", "iam:UpdateRole", "iam:UpdateAssumeRolePolicy",
      "iam:TagRole", "iam:UntagRole", "iam:ListRoleTags",
      "iam:GetRolePolicy", "iam:DeleteRolePolicy", "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole",
    ]
    resources = ["arn:aws:iam::${local.account_id}:role/${var.project_name}-*"]
  }

  # Create a role, or change its policy, only when the role carries the project's boundary:
  # whatever policy CI writes, the role can never do more than the boundary allows.
  statement {
    sid       = "LambdaRolesOnlyWithBoundary"
    actions   = ["iam:CreateRole", "iam:PutRolePolicy", "iam:PutRolePermissionsBoundary"]
    resources = ["arn:aws:iam::${local.account_id}:role/${var.project_name}-*"]

    condition {
      test     = "StringEquals"
      variable = "iam:PermissionsBoundary"
      values   = [aws_iam_policy.lambda_boundary.arn]
    }
  }

  # Hand those roles to the Lambda service only, never to another service.
  statement {
    sid       = "PassRoleToLambdaOnly"
    actions   = ["iam:PassRole"]
    resources = ["arn:aws:iam::${local.account_id}:role/${var.project_name}-*"]

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["lambda.amazonaws.com"]
    }
  }

  # API IDs are random (fh757p7x9c), so the scope is every HTTP API in this region.
  statement {
    sid     = "HttpApis"
    actions = ["apigateway:*"]
    resources = [
      "arn:aws:apigateway:${var.aws_region}::/apis",
      "arn:aws:apigateway:${var.aws_region}::/apis/*",
      "arn:aws:apigateway:${var.aws_region}::/tags/*",
    ]
  }

  statement {
    sid     = "LogGroups"
    actions = ["logs:*"]
    resources = [
      "arn:aws:logs:${local.region_acct}:log-group:/aws/lambda/${var.project_name}-*",     # Lambda logs
      "arn:aws:logs:${local.region_acct}:log-group:/aws/apigateway/${var.project_name}-*", # API access logs
    ]
  }

  statement {
    sid       = "SnsTopics"
    actions   = ["sns:*"]
    resources = ["arn:aws:sns:${local.region_acct}:${var.project_name}-*"] # topics and their subscriptions
  }

  statement {
    sid       = "Alarms"
    actions   = ["cloudwatch:*"]
    resources = ["arn:aws:cloudwatch:${local.region_acct}:alarm:${var.project_name}-*"]
  }

  statement {
    sid       = "Parameters"
    actions   = ["ssm:GetParameter", "ssm:GetParameters"]
    resources = ["arn:aws:ssm:${local.region_acct}:parameter/${var.project_name}/*"] # /url-shortener/dev/alert-emails, /url-shortener/prod/...
  }

  # API Gateway access logs: CloudWatch Logs "log delivery" calls, which AWS does not let us limit by resource.
  statement {
    sid = "ApiAccessLogDelivery"
    actions = [
      "logs:CreateLogDelivery", "logs:GetLogDelivery", "logs:UpdateLogDelivery",
      "logs:DeleteLogDelivery", "logs:ListLogDeliveries",
      "logs:PutResourcePolicy", "logs:DescribeResourcePolicies",
    ]
    resources = ["*"]
  }

  # Read-only calls that AWS does not let us limit by resource name.
  statement {
    sid       = "DescribeWithoutResourceScope"
    actions   = ["logs:DescribeLogGroups", "cloudwatch:DescribeAlarms"]
    resources = ["*"]
  }
}

# Inline policy: belongs to the apply role only.
resource "aws_iam_role_policy" "apply" {
  name   = "deploy-${var.project_name}"
  role   = aws_iam_role.apply.id
  policy = data.aws_iam_policy_document.apply_permissions.json
}
