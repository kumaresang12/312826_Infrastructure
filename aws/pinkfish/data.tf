data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

# ---------------------------------------------------------------------------
# Release selectors — only read in full deployment mode.
# Bootstrap mode creates ECR/KMS/network without requiring published images.
# ---------------------------------------------------------------------------

data "aws_ssm_parameter" "bundle_version" {
  count = var.deployment_mode == "full" ? 1 : 0
  name  = "${local.release_prefix}/bundle_version"
}

data "aws_ssm_parameter" "pinkconnect_image_uri" {
  count = var.deployment_mode == "full" ? 1 : 0
  name  = "${local.release_prefix}/pinkconnect_image_uri"
}

data "aws_ssm_parameter" "pinkconnect_image_digest" {
  count = var.deployment_mode == "full" ? 1 : 0
  name  = "${local.release_prefix}/pinkconnect_image_digest"
}

data "aws_ssm_parameter" "mcpfarm_image_uri" {
  count = var.deployment_mode == "full" ? 1 : 0
  name  = "${local.release_prefix}/mcpfarm_image_uri"
}

data "aws_ssm_parameter" "mcpfarm_image_digest" {
  count = var.deployment_mode == "full" ? 1 : 0
  name  = "${local.release_prefix}/mcpfarm_image_digest"
}

check "release_digests" {
  assert {
    condition     = var.deployment_mode == "bootstrap" || (can(regex("^sha256:[0-9a-f]{64}$", local.pinkconnect_digest)) && can(regex("^sha256:[0-9a-f]{64}$", local.mcpfarm_digest)))
    error_message = "Release selector digests must be sha256 followed by 64 lowercase hexadecimal characters."
  }
}
