# Values the GitHub workflows need (stage 8C). Role ARNs are not secret.

output "oidc_provider_arn" {
  description = "ARN of the GitHub OIDC provider"
  value       = aws_iam_openid_connect_provider.github.arn
}

output "plan_role_arn" {
  description = "Role assumed by the pull request workflow"
  value       = aws_iam_role.plan.arn
}

output "apply_role_arn" {
  description = "Role assumed by the deploy workflow (environments dev and prod)"
  value       = aws_iam_role.apply.arn
}
