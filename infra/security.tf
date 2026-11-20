resource "aws_security_group" "server" {
  name        = "learning-server"
  description = "Server reached by Session Manager only, no inbound"
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = "learning-server"
  }
}

resource "aws_vpc_security_group_egress_rule" "server_https" {
  security_group_id = aws_security_group.server.id
  description       = "HTTPS out for Session Manager and package updates"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}
