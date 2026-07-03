# Changelog - aurora

> Auto-generated from git history on 2026-07-03 08:43:21
> 
> Total commits: 24

---
## 2026-07-01 - Feat/riai 5780 decoupling url name01 (#487)

- **Commit:** `749cc701`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * feat: Implement subdomain configuration for external URLs across multiple services
  
  - Added new SSM parameter for subdomain name in aws/minio, aws/opa, aws/products, and aws/temporal.
  - Updated URL construction in outputs and locals to utilize the new subdomain parameter instead of environment name.
  - Enhanced documentation for LiteLLM URL subdomain implementation and migration analysis.
  - Ensured backward compatibility by defaulting to environment name if subdomain is not set.
  
  * feat: Mark sensitive output variables in multiple modules
  
  * feat(foundation): Add SUBDOMAIN_NAME support to Foundation deployment workflow
  
  - Read SUBDOMAIN_NAME from GitHub Environment Variable
  - Pass to OpenTofu as -var=subdomain_name in all 3 jobs (plan, apply, destroy)
  - Enables decoupling external URLs from environment_name
  - Supports Blue-Green deployments (e.g., devops20 -> devops20-bg)
  - Foundation will write updated base_url to SSM Parameter Store
  
  This allows Foundation to write:
  /devops20/riai/environment/subdomain_name = devops20-bg
  /devops20/riai/environment/base_url = https://devops20-bg.reinventionai.accenture.com
  
  * feat: Add lifecycle block to SSM parameters to ignore changes to insecure_value
  
  * feat: Update MinIO console redirect to use dynamic subdomain in ingress annotations
  
  * feat: update subdomain_name handling for backwards compatibility in SSM parameters
  
  * Potential fix for pull request finding
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  
  * Potential fix for pull request finding
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  
  * Potential fix for pull request finding
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  
  * Potential fix for pull request finding
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  
  ---------
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-06-02 - Reduce resource allocations for performance testing

- **Commit:** `56e81f8c`
- **Author:** Pranat Chachere <pranat.s.chachere@accenture.com>
- **Full message:**

  Lowered CPU, memory, and storage requests/limits across Aurora, Kafka, Keycloak, Litellm, OPA, Redis, Temporal, and TimescaleDB in performance.tfvars. Reduced Kafka broker replicas from 5 to 3 and downgraded Aurora instance class. These changes optimize resource usage and cost for performance testing environments.
  
  ---
## 2026-05-20 - Feat/riai 4522 4875 devops11 (#344)

- **Commit:** `ba309f06`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * Update Aurora engine version to 16.11
  
  * Update performance.tfvars
  
  * Update Aurora engine version to 16.11
  
  * Update sandbox.tfvars
  
  * Update test.tfvars
  
  * Update ot_kafka_aws_deployment.yml
  
  * Modify gp2 storage class patch for server-side apply
  
  Updated the gp2 storage class patch to use server-side apply for annotation modification.
  
  * Potential fix for pull request finding
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  
  ---------
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-05-13 - Remove EnvironmentType from common tags and update AWS provider to ignore this tag across multiple modules (#326)

- **Commit:** `ed6ca915`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  
  ---
## 2026-04-28 - Feat/riai 4000 4010 air id tag (#267)

- **Commit:** `4aea57c3`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * Add airid local variable with value "312826" for naming consistency
  
  * Add airid tag with value "312826" to multiple resources for consistency
  
  * Add airid tag with value "312826" to Aurora RDS cluster for consistency
  
  * Add airid variable for cost allocation tagging across resources
  ---
## 2026-04-16 - Feat/riai 3457 tfvarsproduction01 (#226)

- **Commit:** `1840454e`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * update: Refactor production.tfvars for performance environments across multiple services
  
  * update: Increase desired size of EKS nodes from 4 to 5 for performance environment
  
  * update: Change environment type from performance to production across multiple tfvars files
  
  * update: Clarify PDB status in production.tfvars for review
  ---
## 2026-04-14 - Merge branch 'dev' of https://github.com/Accenture-NEU/312826_Infrastructure into feat/RIAI-3295-EKS-Rightsizing

- **Commit:** `9ae2d0ed`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-04-14 - Feat/riai 3457 3458 update tf vars (#207)

- **Commit:** `8baaa564`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * Update EKS desired and minimum node sizes for development environment
  
  * Update performance.tfvars files to reflect development environment configurations
  
  * Update performance.tfvars files to configure environments for performance testing
  
  * Update aws/kafka/tfvars/performance.tfvars
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  
  ---------
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-04-13 - feat: overprovision demo01 performance environment for 25-node cluster

- **Commit:** `3e40343a`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  - Scale EKS to 25 min/desired, 50 max nodes (r6i.2xlarge)
  - Upgrade Aurora to db.r6g.2xlarge (8 vCPU / 64 GiB)
  - Overprovision resource limits for Kafka, Milvus, LiteLLM, Keycloak,
    Temporal, Redis, MinIO, NGINX Ingress (~10 nodes CPU/memory limits)
  - Add HPA support to NGINX Ingress module (min 3, max 15 replicas)
  - Make Kafka Strimzi operator and Topic Operator resources configurable
  - Add overprovisioning plan doc (docs/demo01-overprovisioning-plan.md)
  
  ---
## 2026-03-17 - Feat/riai 2045 2443 demo01 01 (#124)

- **Commit:** `e24267cf`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * Feat: enhance Aurora integration by adding SSM parameters for connection details
  
  * Feat: refactor sensitive credentials handling in Helm release for LiteLLM
  
  * Feat: update sensitive credentials handling and model configuration in Helm release for LiteLLM
  
  * Feat: add validation for ingress TLS configuration in LiteLLM
  
  * Feat: add demo01 environment configuration for LiteLLM
  
  * Feat: update ingress configuration for demo01 environment in LiteLLM
  
  * Feat: add environment-specific tfvars support and update .gitignore files for sensitive values
  
  * Feat: add cleanup step for stuck Helm releases and enable automatic cleanup on failure
  
  * Potential fix for pull request finding
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  
  * Feat: update ingress host description for clarity and add conditional check for ingress configuration
  
  * Potential fix for pull request finding
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  
  * Potential fix for pull request finding
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  
  * Potential fix for pull request finding
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  
  * Potential fix for pull request finding
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  
  * Potential fix for pull request finding
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  
  * Fix: update ingress host validation condition for TLS configuration
  
  * Add model secrets configuration for staging account in demo01.tfvars
  
  * Refactor model secrets configuration for staging account to use Bedrock models
  
  * Add Kafka replication factor variables and update configurations for various environments
  
  ---------
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-02-26 - need password in ssm

- **Commit:** `60ae7231`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-23 - Feat/riai 1422 isd 298 efs (#64)

- **Commit:** `8a361540`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * chore: Update EKS outputs for devops17 [skip ci]
  
  * chore: Update Milvus outputs for devops17 [skip ci]
  
  * chore: Update OPA outputs for devops17 [skip ci]
  
  * chore: Update EKS outputs for devops17 [skip ci]
  
  * chore: Update Milvus outputs for devops17 [skip ci]
  
  * feat: add EFS in-transit encryption policy and related variable
  
  * chore: Update OPA outputs for devops17 [skip ci]
  
  * chore: Update Aurora outputs for devops17 [skip ci]
  
  * feat: add EFS file system policy permissions to IAM policy document
  
  * chore: Update Aurora outputs for devops17 [skip ci]
  
  * chore: Update EKS outputs for devops17 [skip ci]
  
  * chore: Update Milvus outputs for devops17 [skip ci]
  
  * feat: update EFS file system policy to allow mount target access and enforce in-transit encryption
  
  * chore: Update OPA outputs for devops17 [skip ci]
  
  * feat: add import for existing Keycloak realm configuration
  
  * feat: import existing roles and groups in Keycloak realm configuration
  
  * feat: remove import statements for existing Keycloak realms, roles, and groups
  
  * chore: Update Keycloak outputs for devops17 [skip ci]
  
  * chore: Update Keycloak outputs for devops17 [skip ci]
  
  * feat: add default client scopes to Keycloak realm configuration
  
  * feat: remove default client scopes from Keycloak realm configuration
  
  * chore: Update Keycloak outputs for devops17 [skip ci]
  
  * chore: Update Keycloak outputs for devops17 [skip ci]
  
  * feat: ignore changes to default client scopes in Keycloak realm lifecycle
  
  * chore: Update Keycloak outputs for devops17 [skip ci]
  
  * chore: Update Temporal outputs for devops17 [skip ci]
  
  * chore: Update EKS outputs for devops17 [skip ci]
  
  * feat: add lifecycle rule to ignore changes in EFS file system policy
  
  ---------
  
  Co-authored-by: github-actions[bot] <github-actions[bot]@users.noreply.github.com>
  ---
## 2026-02-18 - Feat/riai 1425 aurora transit encryption disabled (#53)

- **Commit:** `a955c625`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * Add Aurora cluster parameter group with SSL enforcement
  
  * Add RDS permissions for managing DB cluster and parameter groups
  
  * Add additional RDS permissions for describing DB parameters and clusters
  
  * chore: Update Aurora outputs for devops17 [skip ci]
  
  * fix: change SSL enforcement apply method to immediate
  
  * Update aws/aurora/main.tf
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  
  * Update aws/aurora/locals.tf
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  
  ---------
  
  Co-authored-by: github-actions[bot] <github-actions[bot]@users.noreply.github.com>
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-01-27 - New environment type layers

- **Commit:** `5557dc2c`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-27 - Initial pipeline fro temporal

- **Commit:** `7edafc20`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-27 - Copilot Suggestion

- **Commit:** `b4916fb1`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-26 - quotes

- **Commit:** `d326226c`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-26 - Fixes with Raul and Carlos

- **Commit:** `4575cdaa`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-26 - Incorrect protocol

- **Commit:** `099dd1b3`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-26 - Lost outbound rules

- **Commit:** `ba71d669`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-22 - Sensitive is needed for upstream outputs

- **Commit:** `881b8e24`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-22 - Change order environment client in ssm

- **Commit:** `ff4345d3`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-22 - Update aws/aurora/locals.tf

- **Commit:** `fd001f0d`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-01-21 - Aurora extraction

- **Commit:** `f2f34bf5`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
