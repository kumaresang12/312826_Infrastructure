# =============================================================================
# BuildKit Base Configuration
# =============================================================================
# Shared across all environment types. Override in environment-specific tfvars.
# =============================================================================

buildkit_namespace       = "agent-builds"
buildkit_service_account = "buildkit"
ecr_repo_name            = "reinvention-ai/agent-source-code"

# TODO: Set these to the namespace/ServiceAccount of the new agent-builder service once named
# job_creator_namespace         = ""
# job_creator_service_account   = ""
