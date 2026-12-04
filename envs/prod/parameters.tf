# Values kept in AWS Systems Manager Parameter Store instead of in local files (stage 8).

# Alert email addresses, stored encrypted as a JSON map: {"main": "name@example.com"}.
data "aws_ssm_parameter" "alert_emails" {
  name = "/${var.project_name}/${var.environment}/alert-emails" # /url-shortener/prod/alert-emails
}
