provider "aws" {
  region              = "eu-north-1"
  allowed_account_ids = ["800437751234"]

  default_tags {
    tags = {
      Project     = "cdebite"
      Environment = "dev"
      ManagedBy   = "terraform"
    }
  }
}

provider "snowflake" {
  organization_name = "KWZGAMH"
  account_name      = "XI46687"
  user              = "SVC_TERRAFORM"
  role              = "CDEBITE_TERRAFORM"
  authenticator     = "SNOWFLAKE_JWT"

  private_key = file(pathexpand("~/.snowflake/keys/terraform.p8"))
}