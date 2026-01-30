# Workflow Validation Test Guide

This document describes the workflow validation test suite and how to use it for validating the refactored workflows and ot_riai_all master workflow.

## Overview

The `test_workflow_validation.yml` workflow provides comprehensive validation for:

1. **Composite Action Validation** - Ensures all reusable actions have correct syntax and interfaces
2. **Workflow Syntax Validation** - Uses actionlint to validate YAML syntax
3. **Execution Order Validation** - Verifies ot_riai_all dependencies are correct
4. **Error Handling Validation** - Confirms graceful failure handling patterns
5. **Integration Testing** - Optional dry-run testing with actual AWS authentication

## Related Tasks

| Task ID | Description | Coverage |
|---------|-------------|----------|
| T-02.18 | Test refactored workflows in dev environment | ✅ Covered by syntax validation and integration test |
| T-02.19 | Verify all workflows execute successfully | ✅ Covered by actionlint and composite action validation |
| T-03.15 | Test ot_riai_all in dev environment | ✅ Covered by execution order and integration tests |
| T-03.16 | Verify correct execution order | ✅ Covered by dependency analysis job |
| T-03.17 | Test error handling scenarios | ✅ Covered by error handling validation job |

## Usage

### Running the Validation Workflow

1. Navigate to **Actions** → **Test Workflow Validation Suite**
2. Click **Run workflow**
3. Configure options:
   - **Environment**: Target environment (default: `devops03`)
   - **Test Mode**: 
     - `syntax-only` - No AWS access needed, validates syntax only
     - `dry-run` - Includes AWS authentication test
     - `integration` - Full integration testing
   - **Run Order Test**: Enable/disable master workflow dependency validation
   - **Run Error Handling Test**: Enable/disable error pattern validation

### Test Modes

#### Syntax Only (Default)

```bash
# No AWS credentials needed
# Validates:
# - Composite action YAML syntax
# - Action interface compatibility
# - Workflow YAML syntax (actionlint)
# - Master workflow dependencies
# - Error handling patterns
```

Best for: Quick validation after making changes to workflows or actions.

#### Dry Run

```bash
# Requires AWS OIDC authentication
# Validates everything in syntax-only, plus:
# - OIDC role assumption
# - OpenTofu installation
# - Environment configuration
```

Best for: Pre-deployment validation to ensure AWS connectivity works.

#### Integration

```bash
# Full integration test
# All dry-run tests plus extended validation
```

Best for: Complete validation before production deployments.

## Validation Details

### 1. Composite Action Validation

Validates all composite actions in `.github/actions/`:

| Action | Required Inputs | Validated |
|--------|-----------------|-----------|
| `setup-opentofu` | version | ✅ |
| `validate-environment` | environment, github-token | ✅ |
| `opentofu-init` | working-directory, application-name, environment, aws-account-type | ✅ |
| `opentofu-plan` | working-directory, environment | ✅ |
| `opentofu-apply` | working-directory, environment | ✅ |
| `aws-oidc-auth` | role-to-assume, aws-region | ✅ |
| `setup-eks-access` | cluster-name, aws-region | ✅ |
| `ssm-parameters` | parameters | ✅ |

### 2. Workflow Syntax Validation

Uses `actionlint` to validate workflow YAML files:

- `ot_foundation_aws_deployment.yml`
- `ot_aurora_aws_deployment.yml`
- `ot_keycloak_aws_deployment.yml`
- `ot_temporal_aws_deployment.yml`
- `ot_milvus_aws_deployment.yml`
- `ot_opa_aws_deployment.yml`
- `ot_riai_all.yml`

### 3. Execution Order Validation

Verifies ot_riai_all dependencies match the expected order:

```
Phase 0: Network
├── network (no dependencies)

Phase 1 (Parallel, after Network):
├── foundation (needs: network)
└── aurora (needs: network)

Manual Approval:
└── dns-approval (needs: foundation, aurora)

Phase 2 (After Approval):
├── keycloak (needs: foundation, aurora, dns-approval)
├── temporal (needs: foundation, aurora, keycloak, dns-approval)
├── milvus (needs: foundation, dns-approval)
└── opa (needs: foundation, dns-approval)

Summary:
└── summary (needs: all)
```

### 4. Error Handling Validation

Checks for these patterns:

- `always()` conditions for graceful failure handling
- `skipped` status handling for optional dependencies
- `success` status checks for required dependencies
- Failure detection in summary job

## Interpreting Results

### GitHub Step Summary

After running, check the **Summary** tab for a formatted report:

```markdown
# 🧪 Workflow Validation Test Report

## Test Results

| Test Suite | Status |
|------------|--------|
| Composite Actions Validation | ✅ Passed |
| Workflow Syntax Validation | ✅ Passed |
| Execution Order Validation | ✅ Passed |
| Error Handling Validation | ✅ Passed |
```

### Common Issues

#### Composite Action Issues

| Error | Solution |
|-------|----------|
| Missing action.yml | Create action.yml in the action directory |
| Invalid YAML syntax | Fix YAML formatting issues |
| Missing required input | Add the input to the action's inputs section |
| Not a composite action | Set `runs.using: composite` |

#### Workflow Issues

| Error | Solution |
|-------|----------|
| actionlint error | Check the specific syntax issue reported |
| Missing composite action usage | Update workflow to use the reusable action |

#### Dependency Issues

| Error | Solution |
|-------|----------|
| Missing dependency | Add the job to the `needs` array |
| Wrong dependency order | Reorder jobs in ot_riai_all |

## Manual Verification

For additional manual testing, you can verify workflows individually:

### Test Individual Workflow

```bash
# Using GitHub CLI
gh workflow run ot_foundation_aws_deployment.yml \
  -f environment=devops03 \
  -f stage=plan
```

### Test Master Workflow

```bash
# Dry run with plan only
gh workflow run ot_riai_all.yml \
  -f environment=devops03 \
  -f stage=plan \
  -f deploy_keycloak=true
```

### Test Error Handling

To test error handling, you can:

1. Run ot_riai_all with an invalid configuration
2. Verify dependent jobs are properly skipped/failed
3. Check summary job reports failures correctly

## Continuous Integration

Consider adding this workflow to your CI process:

```yaml
# .github/workflows/ci.yml
name: CI

on:
  pull_request:
    paths:
      - '.github/actions/**'
      - '.github/workflows/ot_*.yml'

jobs:
  validate-workflows:
    uses: ./.github/workflows/test_workflow_validation.yml
    with:
      environment: devops03
      test_mode: syntax-only
      run_order_test: true
      run_error_handling_test: true
```

## Related Documentation

- [Reusable Actions Guide](.github/docs/reusable-actions.md)
- [Master Workflow Documentation](.github/docs/workflow-dependency-map.md)
- [Security Model](.github/docs/security-model.md)
