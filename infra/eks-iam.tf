# Roles for EKS. The cluster and the nodes each have their own role, with
# separate permissions.

# Role used by the EKS control plane to manage AWS resources for the cluster,
# such as network interfaces. Only the EKS service can use it.
resource "aws_iam_role" "eks_cluster" {
  name = "learning-eks-cluster"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { Service = "eks.amazonaws.com" }
        Action    = "sts:AssumeRole"
      }
    ]
  })
}

# AWS managed policy with the permissions the control plane needs.
resource "aws_iam_role_policy_attachment" "eks_cluster" {
  role       = aws_iam_role.eks_cluster.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}

# Role used by the worker nodes. The nodes are EC2 instances, so the EC2
# service is the one trusted to use it.
resource "aws_iam_role" "eks_node" {
  name = "learning-eks-node"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { Service = "ec2.amazonaws.com" }
        Action    = "sts:AssumeRole"
      }
    ]
  })
}

# The three policies a node needs:
# - AmazonEKSWorkerNodePolicy: join the cluster.
# - AmazonEC2ContainerRegistryPullOnly: pull images for system pods.
# - AmazonEKS_CNI_Policy: let the VPC CNI give pods IP addresses from the
#   subnet. Every pod on the node can use these credentials, which is listed
#   as a known limitation in the README.
resource "aws_iam_role_policy_attachment" "eks_node" {
  for_each = toset([
    "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy",
    "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryPullOnly",
    "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy",
  ])

  role       = aws_iam_role.eks_node.name
  policy_arn = each.value
}
