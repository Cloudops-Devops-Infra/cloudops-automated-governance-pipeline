terraform {
  required_version = ">= 1.0.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# Real AWS Provider Configuration - No local endpoints allowed
provider "aws" {
  region = var.aws_region
}

resource "aws_sqs_queue" "janitor_dlq" {
  name                      = "cloudops-janitor-dlq-${var.environment}"
  message_retention_seconds = 1209600
}

resource "aws_sns_topic" "ops_alerts" {
  name = "cloudops-system-alerts-${var.environment}"
}

resource "aws_s3_bucket" "target_storage" {
  bucket        = "${var.raw_data_bucket_name}-${var.environment}"
  force_destroy = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "s3_encryption" {
  bucket = aws_s3_bucket.target_storage.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "target_storage_versioning" {
  bucket = aws_s3_bucket.target_storage.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_dynamodb_table" "compliance_ledger" {
  name         = var.ledger_table_name
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "RemediationId"
  
  attribute {
    name = "RemediationId"
    type = "S"
  }
}

data "archive_file" "lambda_zip" {
  type        = "zip"
  source_file = "${path.module}/lambda/janitor.py"
  output_path = "${path.module}/lambda/janitor.zip"
}

resource "aws_iam_role" "lambda_role" {
  name = "cloudops-janitor-lambda-role-${var.environment}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy" "lambda_strict_policy" {
  name = "cloudops-janitor-strict-permissions-${var.environment}"
  role = aws_iam_role.lambda_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = [
          "s3:GetBucketVersioning", 
          "s3:PutBucketVersioning",
          "s3:GetObjectAcl",
          "s3:PutObjectAcl"
        ]
        Resource = [
          aws_s3_bucket.target_storage.arn,
          "${aws_s3_bucket.target_storage.arn}/*"
        ]
      },
      {
        Effect   = "Allow"
        Action   = ["dynamodb:PutItem", "dynamodb:Scan"]
        Resource = aws_dynamodb_table.compliance_ledger.arn
      },
      {
        Effect   = "Allow"
        Action   = ["sns:Publish"]
        Resource = aws_sns_topic.ops_alerts.arn
      },
      {
        Effect   = "Allow"
        Action   = ["sqs:SendMessage"]
        Resource = aws_sqs_queue.janitor_dlq.arn
      }
    ]
  })
}

resource "aws_lambda_function" "janitor_lambda" {
  filename         = data.archive_file.lambda_zip.output_path
  function_name    = "cloudops-environment-janitor-${var.environment}"
  role             = aws_iam_role.lambda_role.arn
  handler          = "janitor.lambda_handler"
  runtime          = "python3.9"
  timeout          = 10
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256

  dead_letter_config {
    target_arn = aws_sqs_queue.janitor_dlq.arn
  }

  environment {
    variables = {
      SNS_TOPIC_ARN = aws_sns_topic.ops_alerts.arn
      LEDGER_TABLE  = var.ledger_table_name
      TARGET_BUCKET = "${var.raw_data_bucket_name}-${var.environment}"
    }
  }
}

resource "aws_lambda_permission" "allow_s3_to_call_janitor" {
  statement_id  = "AllowExecutionFromS3Bucket"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.janitor_lambda.function_name
  principal     = "s3.amazonaws.com"
  source_arn    = aws_s3_bucket.target_storage.arn
}

resource "aws_s3_bucket_notification" "bucket_notification" {
  bucket = aws_s3_bucket.target_storage.id
  lambda_function {
    lambda_function_arn = aws_lambda_function.janitor_lambda.arn
    events              = ["s3:ObjectCreated:*"]
  }
  depends_on = [aws_lambda_permission.allow_s3_to_call_janitor]
}
