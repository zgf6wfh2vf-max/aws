# EKS add-ons: cluster software that AWS installs and keeps up to date.

# The VPC CNI gives each pod an IP address from the subnet. EKS installs it
# by default, but without network policy enforcement. Managing it here turns
# enforcement on, so NetworkPolicy objects are applied and not only accepted.
# OVERWRITE replaces the default settings when the add-on is first created.
resource "aws_eks_addon" "vpc_cni" {
  cluster_name                = aws_eks_cluster.main.name
  addon_name                  = "vpc-cni"
  resolve_conflicts_on_create = "OVERWRITE"

  configuration_values = jsonencode({
    enableNetworkPolicy = "true"
  })
}

# metrics-server collects CPU and memory use from the nodes. kubectl top and
# the HorizontalPodAutoscaler need it. It is not installed by default.
# It runs as normal pods, so it waits for the node group.
resource "aws_eks_addon" "metrics_server" {
  cluster_name = aws_eks_cluster.main.name
  addon_name   = "metrics-server"

  depends_on = [aws_eks_node_group.main]
}
