# =============================================================================
# Temporary Import Blocks - dev01 state drift fix
# REMOVE THIS FILE after successful apply.
# =============================================================================

import {
  to = module.marketplace[0].aws_kms_alias.marketplace_secrets
  id = "alias/dev01-riai-marketplace-secrets"
}
