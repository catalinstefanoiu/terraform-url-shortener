# The whole application, created by one call to the url-shortener module.
module "app" {
  source = "./modules/url-shortener" # local folder with the module's .tf files

  project_name          = var.project_name          # url-shortener
  environment           = var.environment           # dev
  alert_emails          = var.alert_emails          # from terraform.tfvars (not in Git)
  enable_duration_alarm = var.enable_duration_alarm # false by default

  # Paths are relative to the root module, where app/ and build/ live.
  lambda_source_file = "${path.module}/app/dist/index.js" # ./app/dist/index.js, same as before
  lambda_zip_file    = "${path.module}/build/lambda.zip"  # ./build/lambda.zip, same as before
}
