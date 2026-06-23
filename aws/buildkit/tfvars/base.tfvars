# =============================================================================
# BuildKit Base Configuration
# =============================================================================
# Shared across all environment types. Override in environment-specific tfvars.
# =============================================================================

buildkit_namespace       = "agent-builds"
buildkit_service_account = "buildkit"
ecr_repo_name            = "reinvention-ai/agent-source-code"
canvas_namespace         = "canvas"
canvas_service_account   = "canvas-backend"
