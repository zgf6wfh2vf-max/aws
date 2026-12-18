# Permissions for the EC2 server, with no access keys stored on it.
# The server gets temporary credentials from this role instead.

# The trust policy says who can use the role: only the EC2 service, on behalf
# of an instance.
resource "aws_iam_role" "server" {
  name = "learning-server"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })
}

# AWS managed policy that lets the Session Manager agent register the
# instance and open sessions. This is what replaces SSH.
resource "aws_iam_role_policy_attachment" "server_ssm" {
  role       = aws_iam_role.server.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# An instance cannot use a role directly. The instance profile is the
# container that attaches the role to the instance.
resource "aws_iam_instance_profile" "server" {
  name = "learning-server"
  role = aws_iam_role.server.name
}
