# =============================================================================
# Neptune Analytics VPC Endpoint (Native Terraform) - REMOVED
# =============================================================================
# This file has been replaced by neptune-analytics-private-graph-endpoint-cf.tf
# which uses the Private Graph Endpoint approach.
#
# The resources below have been REMOVED from Terraform management.
# If you still see them in your state, run:
#   tofu state rm 'module.enterprise_memory[0].aws_vpc_endpoint.neptune_analytics'
#   tofu state rm 'module.enterprise_memory[0].aws_security_group.neptune_vpc_endpoint'
#   tofu state rm 'module.enterprise_memory[0].aws_vpc_security_group_ingress_rule.neptune_vpce_https_from_eks'
#   tofu state rm 'module.enterprise_memory[0].aws_vpc_security_group_ingress_rule.neptune_vpce_graph_from_eks'
#
# To re-enable this approach:
# 1. Rename neptune-analytics-private-graph-endpoint-cf.tf to .tf.disabled
# 2. Uncomment all resources below
# 3. Move security group resources to this file
# =============================================================================

# All resources have been moved to neptune-analytics-private-graph-endpoint-cf.tf
# or removed entirely. This file is kept for documentation purposes only.

