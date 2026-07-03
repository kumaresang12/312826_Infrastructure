# Changelog - keycloak

> Auto-generated from git history on 2026-07-03 08:43:23
> 
> Total commits: 88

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
## 2026-06-15 - Merge pull request #371 from Accenture-NEU/feat/riai-5768-resize-performance

- **Commit:** `0ac2df3e`
- **Author:** Sunilrao Chachere, Pranat <pranat.s.chachere@accenture.com>
- **Full message:**

  Reduce resource allocations for performance testing
  ---
## 2026-06-04 - [RIAI-4504] update: Add the new first broker login

- **Commit:** `4d1c5a2a`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-02 - Reduce resource allocations for performance testing

- **Commit:** `56e81f8c`
- **Author:** Pranat Chachere <pranat.s.chachere@accenture.com>
- **Full message:**

  Lowered CPU, memory, and storage requests/limits across Aurora, Kafka, Keycloak, Litellm, OPA, Redis, Temporal, and TimescaleDB in performance.tfvars. Reduced Kafka broker replicas from 5 to 3 and downgraded Aurora instance class. These changes optimize resource usage and cost for performance testing environments.
  
  ---
## 2026-05-25 - Update the extra config broker

- **Commit:** `eba5fb07`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-05-19 - Update the extra spacing

- **Commit:** `ee22c266`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-05-19 - [RIAI-4504] update: Add OID mappers

- **Commit:** `33780f4f`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-05-13 - Remove EnvironmentType from common tags and update AWS provider to ignore this tag across multiple modules (#326)

- **Commit:** `ed6ca915`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  
  ---
## 2026-05-06 - Potential fix for pull request finding

- **Commit:** `918ff849`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-05-06 - ump litellm keys and teams (plus Keycloak missing change)

- **Commit:** `d3c56d4b`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-05 - [RIAI-4335] update: Add First and Last Name Mappers

- **Commit:** `d14c3492`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-05-05 - keycloak rotation

- **Commit:** `995baadb`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-28 - Update the missing configuration

- **Commit:** `e8c579bb`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-28 - Update the default value for provider scope

- **Commit:** `434753ec`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-27 - [RIAI-3915] update: Update Keycloak IdP Entra/ESO Tokens

- **Commit:** `203fc3ef`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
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
## 2026-04-16 - [RIAI-3414] update: Update the sync mode

- **Commit:** `8c98cb8d`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-16 - Add the default user profiles

- **Commit:** `36226dee`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-16 - [RIAI-3414] update: Add the jobTitle

- **Commit:** `0bc65c23`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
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
## 2026-04-14 - Ignore port changes to avoid tg replacement

- **Commit:** `374ebc71`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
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
## 2026-04-13 - fix: bump CPU limits for JVM services and set 50m floor to prevent startup failures

- **Commit:** `f362b098`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-04-09 - Merge pull request #187 from Accenture-NEU/feat/RIAI-3285-keycloakBrokerAccess

- **Commit:** `ec54ed53`
- **Author:** Poquiz, Jhem A. <john.mark.a.poquiz@accenture.com>
- **Full message:**

  Initial Changes for Broker Access
  ---
## 2026-04-09 - Merge pull request #164 from Accenture-NEU/feat/RIAI-2833-Removed-Default-Role-Changes

- **Commit:** `0b8a6d57`
- **Author:** Poquiz, Jhem A. <john.mark.a.poquiz@accenture.com>
- **Full message:**

  [RIAI-2833] fix: Update the Default Role Changes
  ---
## 2026-04-09 - Merge branch 'dev' into feat/RIAI-3285-keycloakBrokerAccess

- **Commit:** `42303044`
- **Author:** Poquiz, Jhem A. <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-08 - feat: RIAI-3295 right-size Kubernetes resource requests and limits

- **Commit:** `2adfeace`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  - Update nginx-ingress CPU requests from 200m to 10m and limits from 1000m to 100m
  - Adjust nginx-ingress memory limits from 512Mi to 320Mi
  - Right-size Strimzi Kafka operator CPU requests from 200m to 10m and limits from 500m to 25m
  - Increase Strimzi Kafka operator memory requests from 256Mi to 640Mi
  - Add resource requests and limits for Kafka topic operator (10m/25m CPU, 1152Mi memory)
  - Add resource requests and limits for Keycloak deployment (10m/100m CPU, 1920Mi/1984Mi memory)
  - Standardize LiteLLM resource configuration across all environments (25m CPU requests, 2048Mi memory requests)
  - Add missing resource request and limit configurations for Milvus proxy, Pulsar components, and streaming nodes
  - Add comprehensive resource limits documentation for application and DevOps rightsizing
  - Optimize resource allocation based on actual utilization metrics to reduce waste and improve cluster efficiency
  
  ---
## 2026-04-08 - Initial Changes for Broker Access

- **Commit:** `d67ebe15`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-03-27 - Update client role

- **Commit:** `5de19d6a`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-03-27 - Update missing role

- **Commit:** `9f3e7d8f`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-03-27 - [RIAI-2833] fix: Update the Default Role Changes

- **Commit:** `594dc0c9`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-03-27 - Update default client role name

- **Commit:** `f6a25c38`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-03-27 - Update to test the manage-account and view-profile added

- **Commit:** `dd582d13`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-03-26 - [RIAI-2833] fix: Update the default Roles

- **Commit:** `b110a4f0`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-03-26 - [RIAI-2831] update: Returned the Group Mappers

- **Commit:** `59193c3a`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-03-18 - [RIAI-2470] update: Update the SSO Flag Implementation

- **Commit:** `2fb80247`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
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
## 2026-03-12 - Add all other missing role mapping config

- **Commit:** `e76ed815`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - [RIAI-2060] update: Role Mapping Config

- **Commit:** `317d64b6`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - Update github reccomendations & naming for role and group v2

- **Commit:** `729107a2`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - [RIAI-2060] fix: Update new Roles and Groups

- **Commit:** `cc81b7c8`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-03-10 - Update Configuration vars

- **Commit:** `c4e20d46`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-03-10 - Update to previous version the variables v5

- **Commit:** `a974a827`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-03-09 - Update variaboes

- **Commit:** `82a8a04e`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-03-09 - Update to previous version the variables v4

- **Commit:** `e8d648ce`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-03-09 - Update to previous version the variables v3

- **Commit:** `6da4da6c`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-03-09 - Update to previous version the variables v2

- **Commit:** `886b6512`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-03-09 - Update to previous version the variables

- **Commit:** `ac1a3fa4`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-03-09 - Update suggestions

- **Commit:** `45027a61`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-03-09 - [RIAI-2054] Add: Add Keycloak SSO

- **Commit:** `4ea371ef`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-02-27 - remove confusing parameter (correct name is realm_name)

- **Commit:** `9a3dfb88`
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
## 2026-02-17 - Resilience

- **Commit:** `1e3bc3a5`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-17 - missing reference

- **Commit:** `5214adb3`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-17 - Remove temproal roles

- **Commit:** `f7cf83d4`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-17 - Incorrect usage of credentials

- **Commit:** `f45e52f2`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-17 - Race condition

- **Commit:** `7c435407`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-16 - missing variable

- **Commit:** `a1a02bb9`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-16 - Fixees

- **Commit:** `8dcbb32b`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-16 - restore files

- **Commit:** `cd85b034`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-16 - Realm creation in OpenTofu

- **Commit:** `b92e847f`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-16 - Testing

- **Commit:** `d371c211`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-16 - Open Tofu Keycloak setup

- **Commit:** `88d9cb05`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-10 - Fix to revert the jq command to system setup of github.

- **Commit:** `5948adb2`
- **Author:** Harry Reynoso <harry.m.reynoso@accenture.com>
- **Full message:**

  
  ---
## 2026-02-10 - Added temporary hardcoded values in action.yml for testing of marketplace client creation, update the configure-keycloak.sh to dynamically accept a set of templates, created the marketplace-public-client-temp.json for testing purpose.

- **Commit:** `158071f1`
- **Author:** Harry Reynoso <harry.m.reynoso@accenture.com>
- **Full message:**

  
  ---
## 2026-02-05 - feat: Update Keycloak outputs for optional ALB integration with conditional values

- **Commit:** `3306cebc`
- **Author:** Peters, Frank <frank.peters+accent@accenture.com>
- **Full message:**

  
  ---
## 2026-02-05 - feat: Add optional ALB integration for Keycloak deployment with configurable variable

- **Commit:** `4f3d8fc9`
- **Author:** Peters, Frank <frank.peters+accent@accenture.com>
- **Full message:**

  
  ---
## 2026-02-04 - validation fix

- **Commit:** `a8fd058e`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-04 - Rewriteite

- **Commit:** `3da1e764`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-03 - more stdout pollution

- **Commit:** `f5cd6556`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-03 - stdout pollution

- **Commit:** `be914de6`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-03 - Remove duplicated ssm

- **Commit:** `d34ad321`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-03 - more sensitive

- **Commit:** `087b88cb`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-03 - sensitive upstream

- **Commit:** `71d1ee84`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-03 - Update aws/keycloak/keycloak-config/configure-keycloak.sh

- **Commit:** `f6e1fc71`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-02-03 - Update aws/keycloak/keycloak-config/configure-keycloak.sh

- **Commit:** `3b513fa7`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-02-03 - Update aws/keycloak/keycloak-config/configure-keycloak.sh

- **Commit:** `5a1946b6`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-01-29 - Keycloak Review

- **Commit:** `085d54ef`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-29 - feat(keycloak): add automated validation for realm configuration

- **Commit:** `35d448dc`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  Add validate-keycloak.sh script with comprehensive tests for:
  - Realm creation and settings verification
  - Temporal client configuration checks
  - SSM parameter validation and secret sync
  - Optional idempotency testing
  
  Integrate validation step into Keycloak workflow post-configuration.
  US-04 Keycloak automation now complete (20/20 tasks).
  
  ---
## 2026-01-29 - feat(keycloak): add automated realm and client configuration via Admin API

- **Commit:** `cdde58c6`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  Enable automated creation of riai-sec realm and temporal OIDC client
  through Keycloak Admin REST API with idempotent operations.
  
  - Add realm template with security settings, roles, and groups
  - Add temporal client template with OIDC protocol mappers
  - Add configuration script for realm/client provisioning
  - Add Terraform resources for SSM client secret storage
  - Add configure-keycloak composite action for CI/CD integration
  
  ---
## 2026-01-29 - feat(url): add dynamic URL construction for all services

- **Commit:** `d284a01c`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  Enable automatic URL derivation from environment name and configurable
  base domain (pattern: {env}.{domain}/{service}). Foundation module
  propagates domain configuration via SSM to downstream modules
  (keycloak, temporal, milvus, opa), eliminating hardcoded URLs.
  
  ---
## 2026-01-27 - New environment type layers

- **Commit:** `5557dc2c`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-26 - wrong db user

- **Commit:** `5311f935`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-26 - Error in ssm name

- **Commit:** `6f3f3c92`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-26 - deprecated files

- **Commit:** `603ae360`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-26 - Keycloak action

- **Commit:** `3aa9db91`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-20 - feat: Add Temporal Helm Chart installation and configuration

- **Commit:** `610761e3`
- **Author:** Wolf, Melanie <melanie.wolf+accent@accenture.com>
- **Full message:**

  - Created `inti_postgres_db.sh` for PostgreSQL database initialization.
  - Added `main.tf` for Terraform configuration to deploy Temporal on EKS.
  - Documented manual installation steps in `manual-install.md`.
  - Defined outputs in `outputs.tf` for various Temporal resources.
  - Created `rai_specific.tf` for Terraform backend configuration.
  - Implemented core Temporal configuration in `temporal-core.tf`.
  - Provided example variables in `terraform.tfvars.example`.
  - Added PostgreSQL values configuration in `values.postgresql.yaml`.
  - Defined necessary variables in `variables.tf`.
  - Created example IAM policies for engineering and sandbox accounts.
  
  ---
