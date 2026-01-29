# Workflow Pattern Audit

This document provides an audit of all GitHub Actions workflows, identifying duplicated patterns
and categorizing them for extraction into reusable composite actions.

## Audit Date

2026-01-29

## Workflows Analyzed

| Workflow | File | Lines |
|----------|------|-------|
| OT Foundation | `ot_foundation_aws_deployment.yml` | ~560 |
| OT Aurora | `ot_aurora_aws_deployment.yml` | ~562 |
| OT Keycloak | `ot_keycloak_aws_deployment.yml` | ~696 |
| OT Temporal | `ot_temporal_aws_deployment.yml` | ~698 |
| OT Milvus | `ot_milvus_aws_deployment.yml` | ~647 |
| OT OPA | `ot_opa_aws_deployment.yml` | ~644 |

---

## Identified Patterns

### 1. Environment Validation

**Location:** All workflows, `validate-environment` job

**Pattern:** Check GitHub Environment exists via API

**Occurrences:** 6/6 workflows

**Lines per occurrence:** ~35-50 lines

**Status:** ✅ Extracted to `validate-environment` action

---

### 2. OpenTofu Installation

**Location:** All workflows, plan and apply jobs

**Pattern:**
```bash
curl -L .../tofu_${VERSION}_linux_amd64.zip -o opentofu.zip
unzip opentofu.zip -d /tmp
sudo mv /tmp/tofu /usr/local/bin/
sudo chmod +x /usr/local/bin/tofu
tofu --version
```

**Occurrences:** 12 (2 per workflow - plan and apply jobs)

**Lines per occurrence:** ~10 lines

**Status:** ✅ Extracted to `setup-opentofu` action

---

### 3. AWS OIDC Authentication

**Location:** All workflows, plan and apply jobs

**Pattern:**
```yaml
- uses: ./.github/actions/aws-oidc-auth
  with:
    aws-account-id: ${{ vars.AWS_ACCOUNT_ID }}
    aws-region: ${{ vars.AWS_REGION }}
    environment: ${{ inputs.environment }}
```

**Occurrences:** 12 (2 per workflow)

**Status:** ✅ Already a composite action

---

### 4. tfvars File Selection

**Location:** All workflows, plan and apply jobs

**Pattern:**
```bash
case "$ENV_TYPE" in
  sandbox) TF_VARS_FILE="tfvars/sandbox.tfvars" ;;
  development) TF_VARS_FILE="tfvars/development.tfvars" ;;
  test) TF_VARS_FILE="tfvars/test.tfvars" ;;
  performance) TF_VARS_FILE="tfvars/performance.tfvars" ;;
  production) TF_VARS_FILE="tfvars/production.tfvars" ;;
  *) TF_VARS_FILE="tfvars/sandbox.tfvars" ;;
esac
```

**Occurrences:** 12 (2 per workflow)

**Lines per occurrence:** ~15 lines

**Status:** ✅ Integrated into `opentofu-plan` action

---

### 5. OpenTofu Init with S3 Backend

**Location:** All workflows, plan and apply jobs

**Pattern:**
```bash
tofu init \
  -backend-config="bucket=${BUCKET}" \
  -backend-config="key=${APP}_${ENV}.tfstate" \
  -backend-config="region=${REGION}" \
  -backend-config="encrypt=true"
tofu validate
```

**Occurrences:** 12 (2 per workflow)

**Lines per occurrence:** ~20 lines

**Status:** ✅ Extracted to `opentofu-init` action

---

### 6. OpenTofu Plan Arguments

**Location:** All workflows, plan job

**Pattern:**
```bash
PLAN_ARGS=(
  -var-file="tfvars/base.tfvars"
  -var-file="${TF_VARS_FILE}"
  -var="environment_name=${ENV}"
  -var="aws_region=${REGION}"
  -var="client_id=${CLIENT_ID}"
  -var="product=${PRODUCT}"
  -var="owner=${OWNER}"
)
tofu plan "${PLAN_ARGS[@]}"
```

**Occurrences:** 6

**Lines per occurrence:** ~30-50 lines

**Status:** ✅ Extracted to `opentofu-plan` action

---

### 7. OpenTofu Apply

**Location:** All workflows, apply job

**Pattern:**
```bash
# Fix provider permissions
find .terraform/providers -type f -name "terraform-provider-*" -exec chmod +x {} \;
# Apply
tofu apply tfplan
```

**Occurrences:** 6

**Lines per occurrence:** ~15 lines

**Status:** ✅ Extracted to `opentofu-apply` action

---

### 8. Read EKS from SSM

**Location:** Keycloak, Temporal, Milvus, OPA workflows

**Pattern:**
```bash
EKS_CLUSTER_NAME=$(aws ssm get-parameter \
  --name "/${ENV}/riai/eks/cluster_name" \
  --query 'Parameter.Value' \
  --output text)
```

**Occurrences:** 8 (4 workflows × 2 jobs)

**Lines per occurrence:** ~10 lines

**Status:** ✅ Extracted to `setup-eks-access` and `ssm-parameters` actions

---

### 9. Update kubeconfig

**Location:** Keycloak, Temporal, Milvus, OPA workflows

**Pattern:**
```bash
aws eks update-kubeconfig \
  --name ${EKS_CLUSTER} \
  --region ${REGION}
```

**Occurrences:** 8 (4 workflows × 2 jobs)

**Lines per occurrence:** ~5 lines

**Status:** ✅ Integrated into `setup-eks-access` action

---

### 10. EKS IP Whitelisting

**Location:** Keycloak, Temporal, Milvus, OPA workflows

**Pattern:**
```yaml
- uses: ./.github/actions/eks-ip-whitelist
  with:
    action: add
    eks_cluster_name: ${CLUSTER}
    aws_region: ${REGION}
```

**Occurrences:** 8 (4 workflows × 2 jobs)

**Status:** ✅ Already a composite action, integrated into `setup-eks-access`

---

### 11. Upload/Download Plan Artifacts

**Location:** All workflows

**Pattern:**
```yaml
- uses: actions/upload-artifact@v4
  with:
    name: tofu-plan-${{ github.run_number }}
    path: ${WORKING_DIR}
```

**Occurrences:** 12 (2 per workflow)

**Status:** ⏸️ Keeping inline (GitHub maintained action)

---

## Summary

### Lines Saved Per Workflow

| Pattern | Lines/Occurrence | Total Occurrences | Lines Saved |
|---------|-----------------|-------------------|-------------|
| Environment Validation | 40 | 6 | 240 |
| OpenTofu Installation | 10 | 12 | 120 |
| tfvars Selection | 15 | 12 | 180 |
| OpenTofu Init | 20 | 12 | 240 |
| OpenTofu Plan Args | 40 | 6 | 240 |
| OpenTofu Apply | 15 | 6 | 90 |
| Read EKS from SSM | 10 | 8 | 80 |
| Update kubeconfig | 5 | 8 | 40 |
| **Total** | - | - | **~1,230** |

### New Composite Actions Created

| Action | Purpose | Replaces |
|--------|---------|----------|
| `setup-opentofu` | Install OpenTofu CLI | OpenTofu installation script |
| `validate-environment` | Validate GitHub Environment | Environment check job |
| `opentofu-init` | Initialize with S3 backend | Backend config + validate |
| `opentofu-plan` | Generate execution plan | tfvars selection + plan args |
| `opentofu-apply` | Apply plan | Provider fix + apply |
| `setup-eks-access` | Configure kubectl | SSM read + kubeconfig + whitelist |
| `ssm-parameters` | Read SSM parameters | Individual SSM calls |

### Existing Actions

| Action | Purpose |
|--------|---------|
| `aws-oidc-auth` | AWS OIDC authentication |
| `eks-ip-whitelist` | Manage EKS public access CIDRs |

---

## Next Steps

1. ✅ Create reusable actions (T-02.4 through T-02.10)
2. ⬜ Refactor workflows to use new actions (T-02.11 through T-02.17)
3. ⬜ Test refactored workflows (T-02.18, T-02.19)
4. ✅ Document reusable actions (T-02.20)
