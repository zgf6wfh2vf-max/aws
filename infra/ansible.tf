resource "aws_s3_bucket" "ansible" {
  bucket        = "richspokes-ansible-xfer-k7q2"
  force_destroy = true

  tags = {
    Name = "learning-ansible-transfer"
  }
}

resource "aws_s3_bucket_public_access_block" "ansible" {
  bucket = aws_s3_bucket.ansible.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "ansible" {
  bucket = aws_s3_bucket.ansible.id

  rule {
    id     = "expire-leftovers"
    status = "Enabled"

    filter {}

    expiration {
      days = 1
    }
  }
}

output "ansible_bucket" {
  value = aws_s3_bucket.ansible.bucket
}
