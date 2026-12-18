# Network for the learning environment: one VPC, two public subnets in
# different availability zones, and a route to the internet.
# There is no NAT gateway, to stay on the Free plan. Anything that needs the
# internet therefore runs in a public subnet with a public IP address.

# The VPC is the private network that everything else sits in. DNS hostnames
# are on so that instances and EKS nodes get names that resolve.
resource "aws_vpc" "main" {
  cidr_block           = "10.20.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "learning-vpc"
  }
}

# First public subnet, in eu-north-1a. Instances launched here get a public
# IP address automatically, so they can reach AWS services without a NAT
# gateway.
resource "aws_subnet" "public_a" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.20.1.0/24"
  availability_zone       = "eu-north-1a"
  map_public_ip_on_launch = true

  tags = {
    Name = "learning-public-a"
  }
}

# The VPC's connection to the internet. Without it, nothing in the VPC can
# reach the internet, even with a public IP address.
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "learning-igw"
  }
}

# Sends all traffic that is not for the VPC itself (0.0.0.0/0) to the
# internet gateway. Traffic inside the VPC is routed by a local route that
# AWS adds to every route table.
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name = "learning-public-rt"
  }
}

# A subnet uses the VPC's main route table, which has no internet route,
# until it is associated with another one. This makes public_a public.
resource "aws_route_table_association" "public_a" {
  subnet_id      = aws_subnet.public_a.id
  route_table_id = aws_route_table.public.id
}

# Second public subnet, in eu-north-1b. EKS requires subnets in at least two
# availability zones, and the nodes are spread across both.
resource "aws_subnet" "public_b" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.20.2.0/24"
  availability_zone       = "eu-north-1b"
  map_public_ip_on_launch = true

  tags = {
    Name = "learning-public-b"
  }
}

# Makes public_b public, in the same way as public_a.
resource "aws_route_table_association" "public_b" {
  subnet_id      = aws_subnet.public_b.id
  route_table_id = aws_route_table.public.id
}
