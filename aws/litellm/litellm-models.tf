# =============================================================================
# LiteLLM Model Secrets from AWS Secrets Manager (Legacy Mode)
# =============================================================================
# This file implements the LEGACY approach for reading secrets at Terraform
# apply time. When enable_secrets_csi = true (default), this code is skipped
# and secrets are instead mounted via the Secrets Store CSI Driver (ASCP).
# See litellm-secrets-csi.tf for the CSI-based implementation.
#
# Legacy mode (enable_secrets_csi = false):
# - Reads API keys from AWS Secrets Manager at `tofu apply` time
# - Injects them as environment variables via Helm set_sensitive
# - Secrets appear in Terraform state (encrypted) and Helm history
# - Requires redeploy when secrets change
#
# Secrets are referenced in the LiteLLM config via os.environ/VAR_NAME.
# For example, if litellm_model_secrets = { OPENAI_API_KEY = { secret_name = "riai/openai-api-key" } },
# then the model config can use: api_key = "os.environ/OPENAI_API_KEY"
#
# Supports two secret formats:
# - Plain text secrets: secret_key = "" (default)
# - JSON secrets: secret_key = "api_key" (extracts a specific key from JSON)
# =============================================================================

# Read secrets from AWS Secrets Manager (legacy mode only)
# When enable_secrets_csi = true, secrets are mounted via CSI driver instead
data "aws_secretsmanager_secret_version" "model_secrets" {
  for_each  = var.enable_secrets_csi ? {} : var.litellm_model_secrets
  secret_id = each.value.secret_name
}

locals {
  # Resolve secret values (legacy mode only)
  # When CSI is enabled, this map is empty - secrets come via envFrom instead
  # - Plain text secrets: use the secret string directly
  # - JSON secrets: extract the specified key from the JSON
  resolved_model_secrets = {
    for env_var, config in (var.enable_secrets_csi ? {} : var.litellm_model_secrets) :
    env_var => (
      config.secret_key != ""
      ? jsondecode(data.aws_secretsmanager_secret_version.model_secrets[env_var].secret_string)[config.secret_key]
      : data.aws_secretsmanager_secret_version.model_secrets[env_var].secret_string
    )
  }
}
