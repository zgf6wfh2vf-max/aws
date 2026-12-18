# One small EC2 server, managed by Ansible over Session Manager.

# Looks up the newest Amazon Linux 2023 image published by Amazon, so the
# image ID does not have to be written in by hand. The Session Manager agent
# is already installed on it.
data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

# t3.micro is covered by the Free plan. It uses the security group and
# instance profile above, so it has no inbound ports and no stored keys.
resource "aws_instance" "server" {
  ami                    = data.aws_ami.al2023.id
  instance_type          = "t3.micro"
  subnet_id              = aws_subnet.public_a.id
  vpc_security_group_ids = [aws_security_group.server.id]
  iam_instance_profile   = aws_iam_instance_profile.server.name

  # Requires IMDSv2, the token-based version of the instance metadata service.
  # This makes it harder for a compromised application to steal the role's
  # credentials through a forged request.
  metadata_options {
    http_tokens = "required"
  }

  # Encrypts the disk at rest.
  root_block_device {
    encrypted = true
  }

  # t3 instances default to "unlimited", which bills for CPU used above the
  # baseline. "standard" throttles the CPU instead, so there is no extra cost.
  credit_specification {
    cpu_credits = "standard"
  }

  tags = {
    Name = "learning-server"
  }
}

# Printed after apply, for use with aws ssm start-session.
output "server_id" {
  value = aws_instance.server.id
}
