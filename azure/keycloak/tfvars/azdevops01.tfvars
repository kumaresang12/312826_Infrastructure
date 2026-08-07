# =============================================================================
# Keycloak Module - azdevops01 environment override
# =============================================================================
# Loaded automatically AFTER base.tfvars and sandbox.tfvars.
#
# Backend end-to-end TLS (azure-362, Option B). Keycloak serves native HTTPS on
# 8443 (cert sourced from the handover Key Vault, published by foundation) and
# the AGIC ingress is annotated backend-protocol=https. Names must match
# foundation's app_gateway_backend_trusted_root_cert_name / _common_name.
# Requires foundation azdevops01.tfvars app_gateway_enable_backend_https=true
# applied first. Flip TOGETHER with temporal (azure-362 is all-or-nothing).
enable_backend_https                 = true
appgw_backend_trusted_root_cert_name = "backend-e2e-tls"
appgw_backend_hostname               = "backend.internal"
