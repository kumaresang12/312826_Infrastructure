resource "aws_subnet" "subnets" {
  for_each = var.subnets

  vpc_id                  = var.vpc_id
  cidr_block              = each.value.cidr_block
  availability_zone       = each.value.availability_zone
  map_public_ip_on_launch = each.value.map_public_ip_on_launch

  tags = merge(
    var.common_tags,
    each.value.tags,
    {
      Name = var.subnet_names[each.key]
      Type = each.value.type
    },
    # Add Kubernetes tags for EKS subnets if cluster name is provided
    var.eks_cluster_name != "" && each.value.type == "Gateway" ? {
      "kubernetes.io/role/elb" = "1"
      "kubernetes.io/cluster/${var.eks_cluster_name}" = "shared"
    } : {},
    var.eks_cluster_name != "" && each.value.type == "EKS" ? {
      "kubernetes.io/role/internal-elb" = "1"
      "kubernetes.io/cluster/${var.eks_cluster_name}" = "shared"
    } : {}
  )
}