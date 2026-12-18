# Managed node group: the EC2 instances that run the pods. EKS creates an
# Auto Scaling group for it. The instances are not in OpenTofu state, so
# after a destroy they are checked separately (see the README).
resource "aws_eks_node_group" "main" {
  cluster_name    = aws_eks_cluster.main.name
  node_group_name = "learning-nodes"
  node_role_arn   = aws_iam_role.eks_node.arn
  subnet_ids      = [aws_subnet.public_a.id, aws_subnet.public_b.id]

  # t3.small has 2 GB of memory and fits at most 11 pods, because each pod
  # takes an IP address from the node's network interfaces.
  instance_types = ["t3.small"]
  ami_type       = "AL2023_x86_64_STANDARD"
  capacity_type  = "ON_DEMAND"

  # Fixed at two nodes, one in each subnet. min, max and desired are equal,
  # so the node count, and the cost, cannot grow.
  scaling_config {
    desired_size = 2
    min_size     = 2
    max_size     = 2
  }

  # Nodes cannot join the cluster without the node policies.
  depends_on = [aws_iam_role_policy_attachment.eks_node]
}
