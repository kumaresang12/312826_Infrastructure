# =============================================================================
# Milvus Dedicated EKS Node Group
# =============================================================================
# Creates a dedicated node group with labels so Milvus workloads are scheduled
# on these nodes via nodeSelector.
# =============================================================================

# =============================================================================
# Launch Template for Milvus Nodes
# =============================================================================
# This Launch Template is required to apply EC2 instance tags to the nodes.
# Without it, tags on aws_eks_node_group only apply to the Node Group resource,
# not to the individual EC2 instances.
# =============================================================================
resource "aws_launch_template" "milvus_nodes" {
  name_prefix = "${var.environment_name}-${var.client_id}-milvus-node-"
  description = "Launch template for Milvus EKS nodes with required EC2 instance tags"

  # Block device mapping (disk configuration)
  block_device_mappings {
    device_name = "/dev/xvda"

    ebs {
      volume_size           = var.node_group_disk_size
      volume_type           = "gp3"
      delete_on_termination = true
      encrypted             = true
    }
  }

  # Metadata options (IMDSv2)
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required" # Enforce IMDSv2
    http_put_response_hop_limit = 2
  }

  # Tag specifications for EC2 instances
  tag_specifications {
    resource_type = "instance"

    tags = merge(
      local.common_tags,
      {
        Name                 = "${var.environment_name}-${var.client_id}-milvus-node"
        nodeclass            = "milvus"
        isto_containers      = "aws_eks"
        isto_iaas_containers = "TRUE"  # Required tag for ISTO compliance
      }
    )
  }

  tags = merge(local.common_tags, {
    nodeclass = "milvus"
  })
}

resource "aws_eks_node_group" "milvus" {
  cluster_name    = local.eks_cluster_name
  # Use name_prefix for graceful replacements when launch_template changes
  node_group_name_prefix = "${var.environment_name}-${var.client_id}-milvus-"
  node_role_arn   = local.eks_node_role_arn
  subnet_ids      = local.eks_subnet_ids

  capacity_type  = "ON_DEMAND"
  instance_types = var.node_group_instance_types
  ami_type       = "AL2023_x86_64_STANDARD"
  # disk_size is now configured in launch_template

  labels = {
    nodeclass = "milvus"
  }

  scaling_config {
    desired_size = var.node_group_desired_size
    max_size     = var.node_group_max_size
    min_size     = var.node_group_min_size
  }

  update_config {
    max_unavailable = 1
  }

  # Use launch template for EC2 instance tags
  launch_template {
    id      = aws_launch_template.milvus_nodes.id
    version = "$Latest"
  }

  # Lifecycle rule to allow graceful replacement:
  # Create new node group before destroying old one
  lifecycle {
    create_before_destroy = true
    # Ignore launch template version drift:
    # AWS stores concrete version number (e.g., "1") but we use "$Latest"
    # This prevents unnecessary updates on every plan
    ignore_changes = [launch_template[0].version]
  }

  tags = merge(local.common_tags, {
    nodeclass       = "milvus"
    isto_containers = "aws_eks"
  })
}
