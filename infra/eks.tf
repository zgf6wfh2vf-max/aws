resource "aws_eks_cluster" "main" {
  name     = "learning-eks"
  role_arn = aws_iam_role.eks_cluster.arn
  version  = "1.37"

  vpc_config {
    subnet_ids = [aws_subnet.public_a.id, aws_subnet.public_b.id]
  }

  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = true
  }

  upgrade_policy {
    support_type = "STANDARD"
  }

  depends_on = [aws_iam_role_policy_attachment.eks_cluster]
}
