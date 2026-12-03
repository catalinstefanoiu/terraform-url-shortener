# The whole prod environment, created by one call to the url-shortener module.
module "app" {
  source = "../../modules/url-shortener" # two levels up: envs/dev -> project root -> modules/

  project_name          = var.project_name                                      # url-shortener
  environment           = var.environment                                       # prod
  alert_emails          = jsondecode(data.aws_ssm_parameter.alert_emails.value) # from Parameter Store, decrypted
  enable_duration_alarm = var.enable_duration_alarm                             # false by default

  # The code lives in the project root (app/), shared by every environment.
  lambda_source_file = "${path.module}/../../app/dist/index.js" # ../../app/dist/index.js
  lambda_zip_file    = "${path.module}/build/lambda.zip"        # envs/prod/build/lambda.zip, one zip per environment
}
