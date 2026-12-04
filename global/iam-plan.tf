# Role "plan": read-only access for `terraform plan` on pull requests.

# Trust policy: who may assume the role. Only pull request jobs of this repo.
data "aws_iam_policy_document" "plan_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"] # trade a GitHub OIDC token for temporary AWS keys

    principals {
      type        = "Federated"                                  # an external identity provider, not an AWS user
      identifiers = [aws_iam_openid_connect_provider.github.arn] # the GitHub provider from oidc.tf
    }

    condition {
      test     = "StringEquals"                            # exact match, no wildcards
      variable = "token.actions.githubusercontent.com:aud" # audience of the token
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub" # identity of the job
      values   = ["${var.github_sub_prefix}:pull_request"] # only pull request jobs of this repo
    }
  }
}

resource "aws_iam_role" "plan" {
  name               = "github-actions-${var.project_name}-plan" # github-actions-*, not url-shortener-*: the apply role may only touch url-shortener-* roles
  description        = "GitHub Actions: terraform plan on pull requests (read-only)"
  assume_role_policy = data.aws_iam_policy_document.plan_assume.json
}

# AWS managed policy: read (Get/List/Describe) on every service, no changes.
resource "aws_iam_role_policy_attachment" "plan_read_only" {
  role       = aws_iam_role.plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

# plan takes the state lock: it writes, then deletes, a small .tflock file next to each state.
data "aws_iam_policy_document" "plan_state_lock" {
  statement {
    sid       = "StateLockFiles"
    effect    = "Allow"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = [for env in local.environments : "arn:aws:s3:::${local.state_bucket}/${env}/terraform.tfstate.tflock"] # dev and prod lock files only
  }
}

resource "aws_iam_role_policy" "plan_state_lock" {
  name   = "state-lock"
  role   = aws_iam_role.plan.id
  policy = data.aws_iam_policy_document.plan_state_lock.json
}
