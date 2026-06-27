provider "aws" {
  region     = var.aws_region
  access_key = var.deploy_to_cloud ? null : "mock_key"
  secret_key = var.deploy_to_cloud ? null : "mock_key"

  # Bypasses AWS validation checks when running locally
  skip_credentials_validation = !var.deploy_to_cloud
  skip_metadata_api_check     = !var.deploy_to_cloud
  skip_requesting_account_id  = !var.deploy_to_cloud

  # Point Terraform to localhost only if deploy_to_cloud is false
  dynamic "endpoints" {
    for_each = var.deploy_to_cloud ? [] : [1]
    content {
      s3             = "http://localhost:4566"
      lambda         = "http://localhost:4566"
      dynamodb       = "http://localhost:4566"
      sns            = "http://localhost:4566"
      cloudwatch     = "http://localhost:4566"
      events         = "http://localhost:4566"
      iam            = "http://localhost:4566"
    }
  }
}
