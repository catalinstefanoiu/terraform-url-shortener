# Remote state for the global root: same bucket as dev and prod, its own key.
# Backend blocks cannot use variables or locals, so every value is written literally.
terraform {
  backend "s3" {
    bucket       = "url-shortener-tfstate-145050022460" # created by bootstrap/
    key          = "global/terraform.tfstate"           # separate state: dev and prod never touch it
    region       = "eu-north-1"                         # region of the state bucket
    encrypt      = true                                 # encrypt the state file in S3
    use_lockfile = true                                 # S3-native state locking (Terraform 1.10+)
  }
}
