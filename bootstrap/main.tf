# The S3 bucket that holds the OpenTofu state for the other stacks.

# prevent_destroy makes tofu refuse any plan that would delete the bucket.
resource "aws_s3_bucket" "state" {
  bucket = "richspokes-tofu-state-k7q2"

  lifecycle {
    prevent_destroy = true
  }
}

# Keeps old versions of each state file, so a damaged state can be restored.
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}
# State can hold secrets, so all public access is blocked.
resource "aws_s3_bucket_public_access_block" "state" {
  bucket = aws_s3_bucket.state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

output "state_bucket" {
  value = aws_s3_bucket.state.bucket
}
