# ==========================================
# 1. ENCRYPTION LAYER (AWS KMS)
# ==========================================
resource "aws_kms_key" "pipeline_key" {
  description             = "Encryption key for CloudOps governance pipeline data"
  deletion_window_in_days = 7
  enable_key_rotation     = true # Enterprise best practice
}

# ==========================================
# 2. RESILIENCY LAYER (SQS DEAD LETTER QUEUE)
# ==========================================
resource "aws_sqs_queue" "janitor_dlq" {
  name                      = "cloudops-janitor-dlq"
  message_retention_seconds = 1209600 # Keep failed events for 14 days
  kms_master_key_id         = aws_kms_key.pipeline_key.id
}

# ==========================================
# 3. CORE SERVICES WITH ENCRYPTION AT REST
# ==========================================
resource "aws_sns_topic" "ops_alerts" {
  name              = "cloudops-system-alerts"
  kms_master_key_id = "alias/aws/sns" # Encrypt notifications
}

resource "aws_s3_bucket" "target_storage" {
  bucket        = "dev-unoptimized-raw-data-bucket"
  force_destroy = false # Prevent accidental deletion in production
}

resource "aws_s3_bucket_server_side_encryption_configuration" "s3_encryption" {
  bucket = aws_s3_bucket.target_storage.id
  rule {
    apply_server_side_encryption_by_default {
      kms_master_key_id = aws_kms_key.pipeline_key.arn
      sse_algorithm     = "aws:kms"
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
  name         = "cloudops-remediation-history"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "RemediationId"
  
  attribute {
    name = "RemediationId"
    type = "S"
  }

  server_side_encryption {
    enabled     = true
    kms_key_arn = aws_kms_key.pipeline_key.arn # Strict encryption mapping
  }
}

# ==========================================
# 4. COMPUTE LAYER & LEAST-PRIVILEGE SECURITY
# ==========================================
data "archive_file" "lambda_zip" {
  type        = "zip"
  source_file = "${path.module}/lambda/janitor.py"
  output_path = "${path.module}/lambda/janitor.zip"
}

resource "aws_iam_role" "lambda_role" {
  name = "cloudops-janitor-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

# Zero Wildcards Policy: Grant explicitly defined resource privileges only
resource "aws_iam_role_policy" "lambda_strict_policy" {
  name = "cloudops-janitor-strict-permissions"
  role = aws_iam_role.lambda_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:GetBucketVersioning", "s3:PutBucketVersioning"]
        Resource = aws_s3_bucket.target_storage.arn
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
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Decrypt", "kms:GenerateDataKey*"]
        Resource = aws_kms_key.pipeline_key.arn
      }
    ]
  })
}

resource "aws_lambda_function" "janitor_lambda" {
  filename         = data.archive_file.lambda_zip.output_path
  function_name    = "cloudops-environment-janitor"
  role             = aws_iam_role.lambda_role.arn
  handler          = "janitor.lambda_handler"
  runtime          = "python3.9"
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256
  publish          = true

  # Attach the Dead Letter Queue to intercept failure events
  dead_letter_config {
    target_arn = aws_sqs_queue.janitor_dlq.arn
  }

  environment {
    variables = {
      SNS_TOPIC_ARN = aws_sns_topic.ops_alerts.arn
      LEDGER_TABLE  = "cloudops-remediation-history"
    }
  }
}

resource "aws_lambda_alias" "canary_alias" {
  name             = "live"
  description      = "Production traffic router"
  function_name    = aws_lambda_function.janitor_lambda.function_name
  function_version = "1"
}

resource "aws_lambda_permission" "allow_s3_to_call_janitor" {
  statement_id  = "AllowExecutionFromS3Bucket"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.janitor_lambda.function_name
  principal     = "s3.amazonaws.com"
  source_arn    = aws_s3_bucket.target_storage.arn
  qualifier     = aws_lambda_alias.canary_alias.name
}

resource "aws_s3_bucket_notification" "bucket_notification" {
  bucket = aws_s3_bucket.target_storage.id
  lambda_function {
    lambda_function_arn = aws_lambda_alias.canary_alias.arn
    events              = ["s3:ObjectCreated:*"]
  }
  depends_on = [aws_lambda_permission.allow_s3_to_call_janitor]
}
