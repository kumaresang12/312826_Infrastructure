# Changelog - dynatrace

> Auto-generated from git history on 2026-07-03 08:43:21
> 
> Total commits: 6

---
## 2026-06-15 - feat: extract Dynatrace into standalone aws/dynatrace product

- **Commit:** `dbc4beeb`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

    Move all Dynatrace resources (operator, DynKube, RUM listener rules,
    S3 log forwarder) from aws/foundation into a new aws/dynatrace product
    with dependency on foundation via SSM parameters.
  
    - Create aws/dynatrace/ with full product structure
    - Add ALB logs bucket SSM outputs to foundation
    - Remove dynatrace module, variables, outputs from foundation
    - Keep S3 EventBridge notification in foundation (bucket concern)
    - Add deployment workflow (ot_dynatrace_aws_deployment.yml)
    - Add state migration script (scripts/migrate-dynatrace-state.sh)
    - Restore mirror workflow (util_mirror_dt_s3_forwarder.yml)
  
  ---
## 2026-04-22 - feat: RIAI-3842 Clean unused Dynatrace module

- **Commit:** `ba0b0bb3`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-21 - Add feature flag to enable only performance and production

- **Commit:** `08cfb717`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-21 - Address dynkube PR comments

- **Commit:** `4a80036c`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-21 - Remove unused ssm outputs

- **Commit:** `f0195655`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-21 - feat: RIAI-3842 add aws/dynatrace module for DynKube operator deployment

- **Commit:** `ea23b6e6`
- **Author:** test <test@test.com>
- **Full message:**

    Deploy Dynatrace Operator and DynKube CR to EKS via Helm, replacing
    the current manual installation. Configures cloudNativeFullStack mode
    with ActiveGate (routing, k8s-monitoring, dynatrace-api), log
    monitoring, and metadata enrichment.
  
    - Tokens passed as sensitive vars from GitHub secrets
    - kubectl_manifest for CRD-safe first-apply
    - EKS cluster name resolved via SSM (consistent with other modules)
    - Env-specific tfvars: sandbox, performance, production
  
  ---
