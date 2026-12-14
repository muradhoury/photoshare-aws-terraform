resource "aws_s3_bucket" "photoshare" {
  bucket_prefix = "photoshare-project2-"
  force_destroy = false

  tags = {
    Name    = "photoshare-storage"
    Project = "PhotoShare"
  }
}

resource "aws_s3_bucket_public_access_block" "photoshare" {
  bucket = aws_s3_bucket.photoshare.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "photoshare" {
  bucket = aws_s3_bucket.photoshare.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "photoshare" {
  bucket = aws_s3_bucket.photoshare.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = var.kms_key_arn
    }

    bucket_key_enabled = true
  }
}

output "s3_bucket_name" {
  value = aws_s3_bucket.photoshare.bucket
}