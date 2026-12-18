# Firewall for the EC2 server. It has no inbound rules at all, so nothing can
# connect to it from outside, SSH included. Access is through Session Manager,
# where the agent on the server connects out to AWS.
resource "aws_security_group" "server" {
  name        = "learning-server"
  description = "Server reached by Session Manager only, no inbound"
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = "learning-server"
  }
}

# The only outbound rule: HTTPS. The Session Manager agent and the package
# manager both use it. A security group is stateful, so responses to these
# connections are allowed back in without an inbound rule.
resource "aws_vpc_security_group_egress_rule" "server_https" {
  security_group_id = aws_security_group.server.id
  description       = "HTTPS out for Session Manager and package updates"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}
