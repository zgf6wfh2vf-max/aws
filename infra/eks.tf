# The EKS cluster: the Kubernetes control plane, run and managed by AWS.
# The worker nodes are in eks-nodes.tf.
resource "aws_eks_cluster" "main" {
  name     = "learning-eks"
  role_arn = aws_iam_role.eks_cluster.arn
  version  = "1.37"

  # EKS places its network interfaces in both subnets, one per availability
  # zone. The API endpoint is public, which is listed as a known limitation.
  vpc_config {
    subnet_ids = [aws_subnet.public_a.id, aws_subnet.public_b.id]
  }

  # "API" means access to the cluster is controlled by EKS access entries,
  # not by the older aws-auth ConfigMap. The identity that creates the
  # cluster is given cluster admin, so kubectl works straight after apply.
  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = true
  }

  # STANDARD support only. The default is EXTENDED, which charges extra per
  # hour once the Kubernetes version leaves standard support.
  upgrade_policy {
    support_type = "STANDARD"
  }

  # The cluster needs its policy before it is created, and must be deleted
  # before the policy is removed. depends_on gives that order both ways.
  depends_on = [aws_iam_role_policy_attachment.eks_cluster]
}
