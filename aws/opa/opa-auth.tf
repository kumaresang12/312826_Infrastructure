# =============================================================================
# OPA Authentication - Single shared bearer token
# =============================================================================
# The bearer token is read from SSM Parameter Store (provisioned externally).
# OPA validates the token via its built-in authentication mechanism and the
# system.authz policy grants access to any authenticated identity.
# =============================================================================

# -----------------------------------------------------------------------------
# Read token from SSM Parameter Store
# -----------------------------------------------------------------------------
data "aws_ssm_parameter" "opa_bearer_token" {
  name = "${local.ssm_prefix}/opa/bearer_token"
}

# -----------------------------------------------------------------------------
# Kubernetes Secret - Token file mounted into OPA pod at /auth/tokens.json
# -----------------------------------------------------------------------------
resource "kubectl_manifest" "opa_auth_secret" {
  yaml_body = templatefile("${path.module}/opa-config/opa-auth-secret.yaml", {
    namespace        = kubernetes_namespace.opa.metadata[0].name
    opa_bearer_token = data.aws_ssm_parameter.opa_bearer_token.value
  })

  sensitive_fields = ["stringData"]

  depends_on = [kubernetes_namespace.opa]
}
