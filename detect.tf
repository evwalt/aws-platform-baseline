# Detective controls: AWS Config records resource configuration and evaluates
# managed rules; GuardDuty watches for threats; Security Hub aggregates findings
# against the AWS Foundational Security Best Practices standard.

resource "aws_s3_bucket" "config" {
  #checkov:skip=CKV_AWS_18:Access logs for the log bucket would need a third bucket
  #checkov:skip=CKV_AWS_144:Single-region lab; cross-region replication is a production DR choice
  #checkov:skip=CKV2_AWS_62:No consumer for object events
  bucket        = "${local.prefix}-config"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "config" {
  bucket                  = aws_s3_bucket.config.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "config" {
  bucket = aws_s3_bucket.config.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.logs.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_versioning" "config" {
  bucket = aws_s3_bucket.config.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "config" {
  bucket = aws_s3_bucket.config.id
  rule {
    id     = "expire-history"
    status = "Enabled"
    filter {}
    expiration {
      days = 365
    }
    noncurrent_version_expiration {
      noncurrent_days = 30
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

data "aws_iam_policy_document" "config_bucket" {
  statement {
    sid       = "ConfigAclCheck"
    actions   = ["s3:GetBucketAcl", "s3:ListBucket"]
    resources = [aws_s3_bucket.config.arn]
    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "AWS:SourceAccount"
      values   = [local.account_id]
    }
  }
  statement {
    sid       = "ConfigWrite"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.config.arn}/AWSLogs/${local.account_id}/Config/*"]
    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
    condition {
      test     = "StringEquals"
      variable = "AWS:SourceAccount"
      values   = [local.account_id]
    }
  }
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.config.arn, "${aws_s3_bucket.config.arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "config" {
  bucket     = aws_s3_bucket.config.id
  policy     = data.aws_iam_policy_document.config_bucket.json
  depends_on = [aws_s3_bucket_public_access_block.config]
}

resource "aws_iam_service_linked_role" "config" {
  aws_service_name = "config.amazonaws.com"
}

resource "aws_config_configuration_recorder" "main" {
  name     = "${var.name}-recorder"
  role_arn = aws_iam_service_linked_role.config.arn
  recording_group {
    all_supported                 = true
    include_global_resource_types = true
  }
}

resource "aws_config_delivery_channel" "main" {
  name           = "${var.name}-delivery"
  s3_bucket_name = aws_s3_bucket.config.id
  s3_kms_key_arn = aws_kms_key.logs.arn
  depends_on     = [aws_config_configuration_recorder.main, aws_s3_bucket_policy.config]
}

resource "aws_config_configuration_recorder_status" "main" {
  name       = aws_config_configuration_recorder.main.name
  is_enabled = true
  depends_on = [aws_config_delivery_channel.main]
}

# Managed rules chosen to match the controls this baseline sets, plus account
# settings an administrator is expected to keep compliant.
locals {
  config_rules = {
    "cloudtrail-enabled"                     = "CLOUD_TRAIL_ENABLED"
    "cloudtrail-log-file-validation-enabled" = "CLOUD_TRAIL_LOG_FILE_VALIDATION_ENABLED"
    "cloudtrail-encryption-enabled"          = "CLOUD_TRAIL_ENCRYPTION_ENABLED"
    "s3-account-level-public-access-blocks"  = "S3_ACCOUNT_LEVEL_PUBLIC_ACCESS_BLOCKS_PERIODIC"
    "s3-bucket-ssl-requests-only"            = "S3_BUCKET_SSL_REQUESTS_ONLY"
    "ec2-ebs-encryption-by-default"          = "EC2_EBS_ENCRYPTION_BY_DEFAULT"
    "ec2-imdsv2-check"                       = "EC2_IMDSV2_CHECK"
    "ec2-instance-no-public-ip"              = "EC2_INSTANCE_NO_PUBLIC_IP"
    "ec2-instance-managed-by-ssm"            = "EC2_INSTANCE_MANAGED_BY_SSM"
    "ec2-managedinstance-patch-compliance"   = "EC2_MANAGEDINSTANCE_PATCH_COMPLIANCE_STATUS_CHECK"
    "vpc-flow-logs-enabled"                  = "VPC_FLOW_LOGS_ENABLED"
    "vpc-default-security-group-closed"      = "VPC_DEFAULT_SECURITY_GROUP_CLOSED"
    "dynamodb-pitr-enabled"                  = "DYNAMODB_PITR_ENABLED"
    "dynamodb-in-backup-plan"                = "DYNAMODB_IN_BACKUP_PLAN"
    "iam-password-policy"                    = "IAM_PASSWORD_POLICY"
    "iam-root-access-key-check"              = "IAM_ROOT_ACCESS_KEY_CHECK"
    "root-account-mfa-enabled"               = "ROOT_ACCOUNT_MFA_ENABLED"
    "iam-user-mfa-enabled"                   = "IAM_USER_MFA_ENABLED"
    "access-keys-rotated"                    = "ACCESS_KEYS_ROTATED"
    "guardduty-enabled-centralized"          = "GUARDDUTY_ENABLED_CENTRALIZED"
    "securityhub-enabled"                    = "SECURITYHUB_ENABLED"
    "cloudwatch-log-group-encrypted"         = "CLOUDWATCH_LOG_GROUP_ENCRYPTED"
  }
}

resource "aws_config_config_rule" "managed" {
  for_each = local.config_rules
  name     = each.key
  source {
    owner             = "AWS"
    source_identifier = each.value
  }
  input_parameters = each.key == "access-keys-rotated" ? jsonencode({ maxAccessKeyAge = "90" }) : null
  depends_on       = [aws_config_configuration_recorder_status.main]
}

resource "aws_guardduty_detector" "main" {
  #checkov:skip=CKV2_AWS_3:Single-account lab; a delegated administrator applies with member accounts
  enable                       = true
  finding_publishing_frequency = "FIFTEEN_MINUTES"
}

resource "aws_securityhub_account" "main" {
  enable_default_standards  = false
  control_finding_generator = "SECURITY_CONTROL"
}

resource "aws_securityhub_standards_subscription" "fsbp" {
  standards_arn = "arn:${data.aws_partition.current.partition}:securityhub:${local.region}::standards/aws-foundational-security-best-practices/v/1.0.0"
  depends_on    = [aws_securityhub_account.main]
}
