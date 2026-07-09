# =============================================================================
# Tools State Address Migration (root -> module.tools)
# =============================================================================
# These moved blocks preserve existing resource state while ownership is moved
# from root-level tools files to module "tools".
# =============================================================================

moved {
  from = keycloak_role.tools_admin[0]
  to   = module.tools[0].keycloak_role.tools_admin
}

moved {
  from = keycloak_group.tools_admin[0]
  to   = module.tools[0].keycloak_group.tools_admin
}

moved {
  from = keycloak_group_roles.tools_admin[0]
  to   = module.tools[0].keycloak_group_roles.tools_admin
}

moved {
  from = keycloak_custom_identity_provider_mapper.tools_admin[0]
  to   = module.tools[0].keycloak_custom_identity_provider_mapper.tools_admin[0]
}

moved {
  from = keycloak_role.tools_executor[0]
  to   = module.tools[0].keycloak_role.tools_executor
}

moved {
  from = keycloak_group.tools_executor[0]
  to   = module.tools[0].keycloak_group.tools_executor
}

moved {
  from = keycloak_group_roles.tools_executor[0]
  to   = module.tools[0].keycloak_group_roles.tools_executor
}

moved {
  from = keycloak_custom_identity_provider_mapper.tools_executor[0]
  to   = module.tools[0].keycloak_custom_identity_provider_mapper.tools_executor[0]
}

moved {
  from = keycloak_openid_client.tools_backend[0]
  to   = module.tools[0].keycloak_openid_client.tools_backend
}

moved {
  from = keycloak_role.tools_backend_manager[0]
  to   = module.tools[0].keycloak_role.tools_backend_manager
}

moved {
  from = keycloak_role.tools_backend_viewer[0]
  to   = module.tools[0].keycloak_role.tools_backend_viewer
}

moved {
  from = aws_ssm_parameter.tools_backend_client_id[0]
  to   = module.tools[0].aws_ssm_parameter.tools_backend_client_id
}

moved {
  from = aws_ssm_parameter.tools_backend_client_secret[0]
  to   = module.tools[0].aws_ssm_parameter.tools_backend_client_secret
}

moved {
  from = random_password.tools_db_passwords
  to   = module.tools[0].random_password.tools_db_passwords
}

moved {
  from = kubernetes_namespace.tools[0]
  to   = module.tools[0].kubernetes_namespace.tools
}

moved {
  from = kubectl_manifest.tools_db_init_script
  to   = module.tools[0].kubectl_manifest.tools_db_init_script
}

moved {
  from = kubectl_manifest.tools_db_admin_secret[0]
  to   = module.tools[0].kubectl_manifest.tools_db_admin_secret
}

moved {
  from = kubectl_manifest.tools_db_init_job
  to   = module.tools[0].kubectl_manifest.tools_db_init_job
}

moved {
  from = null_resource.wait_for_tools_db_init
  to   = module.tools[0].null_resource.wait_for_tools_db_init
}

moved {
  from = aws_ssm_parameter.tools_db_user
  to   = module.tools[0].aws_ssm_parameter.tools_db_user
}

moved {
  from = aws_ssm_parameter.tools_db_password
  to   = module.tools[0].aws_ssm_parameter.tools_db_password
}

moved {
  from = aws_ssm_parameter.tools_db_name
  to   = module.tools[0].aws_ssm_parameter.tools_db_name
}
