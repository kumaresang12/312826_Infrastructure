# =============================================================================
# Agent Builder Base Configuration
# =============================================================================
# Shared across all environment types. Override in environment-specific tfvars.
# =============================================================================

namespace            = "agent-builds"
service_account_name = "agent-builder"
# ecr_repo_name        = "reinvention-ai/agent-source-code"
ecr_repo_name      = "reinvention-ai/construct-adaptive-agent-images"  


# Assume Construct Adaptive Agents will be the first consumer of this service, 
 
job_creator_namespace       = "construct-adaptive-agents"
job_creator_service_account = "construct-adaptive-agents-build-service"