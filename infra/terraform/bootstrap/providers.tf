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