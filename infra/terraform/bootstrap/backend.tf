terraform {
  backend "s3" {
    bucket              = "cdebite-tfstate-800437751234"
    key                 = "bootstrap/terraform.tfstate"
    region              = "eu-north-1"
    encrypt             = true
    use_lockfile        = true
    allowed_account_ids = ["800437751234"]
  }
}