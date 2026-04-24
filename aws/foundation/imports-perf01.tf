# =============================================================================
# Temporary Import Configuration for perf01 Environment ONLY
# =============================================================================
# This file contains import blocks to reconcile existing AWS resources with
# OpenTofu state for the perf01 environment.
#
# ⚠️ CRITICAL INSTRUCTIONS:
# 1. This file should ONLY be present during the perf01 deployment
# 2. For other environments: DELETE this file before running tofu plan/apply
# 3. After successful perf01 import: COMMIT the deletion of this file
# 4. Import blocks will fail if run against other environments (resource doesn't exist)
#
# Pipeline Integration:
# - Add a pre-plan step: if [ "$ENV" != "perf01" ]; then rm imports-perf01.tf; fi
# =============================================================================

# Import existing EKS Node Group that was created outside of OpenTofu state
# Error: NodeGroup already exists with name perf01-riai-eks-nodes and cluster name perf01-riai-eks
#
# Import syntax: <cluster-name>:<node-group-name>
import {
  to = module.eks.aws_eks_node_group.main
  id = "perf01-riai-eks:perf01-riai-eks-nodes"
}
