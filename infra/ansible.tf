# S3 bucket that Ansible uses to copy files to the server. Session Manager
# carries commands but not files, so the Ansible connection plugin uploads
# each module here and the server downloads it.

# force_destroy lets tofu destroy delete the bucket even if files are left
# in it.
resource "aws_s3_bucket" "ansible" {
  bucket        = "richspokes-ansible-xfer-k7q2"
  force_destroy = true

  tags = {
    Name = "learning-ansible-transfer"
  }
}

# Blocks every form of public access to the bucket.
resource "aws_s3_bucket_public_access_block" "ansible" {
  bucket = aws_s3_bucket.ansible.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Deletes any file older than one day. Ansible normally cleans up after
# itself; this catches anything left by a failed run.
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

# Printed after apply. The same name is set in ansible/group_vars/servers.yml.
output "ansible_bucket" {
  value = aws_s3_bucket.ansible.bucket
}
