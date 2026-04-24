# =============================================================================
# Import Block for perf01 - Import existing EKS Node Group
# =============================================================================
# This is the modern OpenTofu way to handle imports (OpenTofu 1.5+)
# The import block is idempotent - safe to run multiple times
# =============================================================================

import {
  to = module.eks.aws_eks_node_group.main
  id = "perf01-riai-eks:perf01-riai-eks-nodes"
}
