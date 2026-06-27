variable "aws_region" {
  type        = string
  default     = "us-east-1"
  description = "Target deployment region"
}

variable "environment" {
  type        = string
  default     = "live-v1"
  description = "Target deployment environment tag"
}

variable "raw_data_bucket_name" {
  type        = string
  default     = "enterprise-raw-data-storage-bucket"
  description = "Globally unique name for the protected data storage layer"
}

variable "ledger_table_name" {
  type        = string
  default     = "enterprise-compliance-remediation-history-live-v1" # <-- Suffix added here to avoid collisions!
  description = "Name of the secure database tracking ledger"
}
