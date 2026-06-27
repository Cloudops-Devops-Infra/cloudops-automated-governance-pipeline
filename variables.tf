variable "deploy_to_cloud" {
  type        = bool
  default     = false
  description = "Set to true to deploy to real AWS, false for local emulation"
}

variable "aws_region" {
  type        = string
  default     = "us-east-1"
  description = "The target AWS region for deployment"
}
