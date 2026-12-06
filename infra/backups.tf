# Where CloudNativePG archives WAL and base backups. Old backups are deleted by the cluster's
# 14-day retention policy; versioning keeps deleted objects recoverable for 30 more days.
resource "aws_s3_bucket" "backups" {
  bucket = var.backup_bucket
}

resource "aws_s3_bucket_versioning" "backups" {
  bucket = aws_s3_bucket.backups.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "backups" {
  bucket = aws_s3_bucket.backups.id

  rule {
    id     = "expire-deleted-backups"
    status = "Enabled"
    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 30
    }
  }
}

# Lightsail has no instance role, so the cluster uses this user's access key. The key itself is
# created by hand (see README) so that it never lands in Terraform state.
resource "aws_iam_user" "backups" {
  name = "overprovisioned-backups"
}

# No permission to delete object versions: a leaked key can't destroy the backups for good.
resource "aws_iam_user_policy" "backups" {
  name = "backup-bucket"
  user = aws_iam_user.backups.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = "s3:ListBucket", Resource = aws_s3_bucket.backups.arn },
      { Effect = "Allow", Action = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"], Resource = "${aws_s3_bucket.backups.arn}/*" },
    ]
  })
}
