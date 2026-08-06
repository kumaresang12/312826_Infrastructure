# =============================================================================
# Runtime Secrets — auto-generated on first deploy
# =============================================================================
# These SSM SecureString parameters are consumed by the ECS task definitions
# via the `secrets` block (valueFrom ARN). They persist across deploys;
# Terraform won't regenerate them unless the resource is tainted/destroyed.
#
# Reference: vendor install.md §4

resource "tls_private_key" "jwt" {
  count     = local.is_full_mode ? 1 : 0
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "random_password" "oauth_encryption_key" {
  count   = local.is_full_mode ? 1 : 0
  length  = 32
  special = false
}

resource "random_password" "token_encryption_key" {
  count            = local.is_full_mode ? 1 : 0
  length           = 32
  special          = false
  upper            = false
  lower            = true
  numeric          = true
  override_special = ""
}

resource "random_password" "admin_token" {
  count            = local.is_full_mode ? 1 : 0
  length           = 32
  special          = false
  upper            = false
  lower            = true
  numeric          = true
  override_special = ""
}

locals {
  # URL-encode the DocumentDB password for the connection string
  docdb_password_encoded = urlencode(random_password.docdb_master.result)

  mongodb_uri = join("", [
    "mongodb://${var.docdb_master_username}:${local.docdb_password_encoded}",
    "@${aws_docdb_cluster.this.endpoint}:${aws_docdb_cluster.this.port}",
    "/?tls=true&tlsCAFile=/app/global-bundle.pem",
    "&replicaSet=rs0&readPreference=secondaryPreferred",
    "&retryWrites=false&authMechanism=SCRAM-SHA-1&authSource=admin"
  ])

  # token-encryption-key MUST be 64 hex chars (32 bytes as hex)
  token_encryption_key_hex = local.is_full_mode ? sha256(random_password.token_encryption_key[0].result) : ""

  # admin-token: 64 hex chars
  admin_token_hex = local.is_full_mode ? sha256(random_password.admin_token[0].result) : ""

  runtime_secrets = local.is_full_mode ? {
    "runtime/mongodb-uri"          = local.mongodb_uri
    "runtime/oauth-encryption-key" = base64encode(random_password.oauth_encryption_key[0].result)
    "runtime/token-encryption-key" = local.token_encryption_key_hex
    "runtime/admin-token"          = local.admin_token_hex
    "runtime/jwt-public-key"       = tls_private_key.jwt[0].public_key_pem
    "runtime/jwt-private-key"      = tls_private_key.jwt[0].private_key_pem
  } : {}
}

resource "aws_ssm_parameter" "runtime_secret" {
  for_each = local.runtime_secrets

  name        = "${local.ssm_prefix}/${each.key}"
  description = "Pinkfish runtime secret: ${each.key}"
  type        = "SecureString"
  value       = each.value

  lifecycle {
    ignore_changes = [value]
  }
}
