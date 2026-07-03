# Changelog - temporal

> Auto-generated from git history on 2026-07-03 08:43:27
> 
> Total commits: 56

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
## 2026-06-18 - feat: RIAI-0000 Version bump for Temporal and Milvus due to ISD

- **Commit:** `86658ee0`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-06-03 - Update aws/temporal/tfvars/performance.tfvars

- **Commit:** `1fbf8009`
- **Author:** Sunilrao Chachere, Pranat <pranat.s.chachere@accenture.com>
- **Full message:**

  Co-authored-by: Llamojha, Alvaro <alvaro.llamojha@accenture.com>
  ---
## 2026-06-03 - Update aws/temporal/tfvars/performance.tfvars

- **Commit:** `fd3441a6`
- **Author:** Sunilrao Chachere, Pranat <pranat.s.chachere@accenture.com>
- **Full message:**

  Co-authored-by: Llamojha, Alvaro <alvaro.llamojha@accenture.com>
  ---
## 2026-06-03 - Update aws/temporal/tfvars/performance.tfvars

- **Commit:** `0b1d9375`
- **Author:** Sunilrao Chachere, Pranat <pranat.s.chachere@accenture.com>
- **Full message:**

  Co-authored-by: Llamojha, Alvaro <alvaro.llamojha@accenture.com>
  ---
## 2026-06-03 - Update aws/temporal/tfvars/performance.tfvars

- **Commit:** `d7c09563`
- **Author:** Sunilrao Chachere, Pranat <pranat.s.chachere@accenture.com>
- **Full message:**

  Co-authored-by: Llamojha, Alvaro <alvaro.llamojha@accenture.com>
  ---
## 2026-06-02 - Reduce resource allocations for performance testing

- **Commit:** `56e81f8c`
- **Author:** Pranat Chachere <pranat.s.chachere@accenture.com>
- **Full message:**

  Lowered CPU, memory, and storage requests/limits across Aurora, Kafka, Keycloak, Litellm, OPA, Redis, Temporal, and TimescaleDB in performance.tfvars. Reduced Kafka broker replicas from 5 to 3 and downgraded Aurora instance class. These changes optimize resource usage and cost for performance testing environments.
  
  ---
## 2026-05-27 - Enable create database for temporal visibility

- **Commit:** `4d519904`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-05-27 - feat: RIAI-0000 temporal upgrade helm chart 0.74.0 to 1.1.1, drop Elasticsearch

- **Commit:** `21725a85`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

    Migrate Temporal from chart 0.74.0 (sub-chart architecture) to 1.1.1
    (Server 1.30.3) with PostgreSQL-only visibility:
  
    - Rewrite values.postgresql.yaml to chart 1.x datastores format
    - Remove Elasticsearch, Prometheus, and Grafana sub-chart configs
    - Migrate persistence paths from persistence.default.sql.* to
      persistence.datastores.default.sql.*
    - Remove 9 unused variables (ES x7, prometheus, grafana)
    - Set shims.dockerize=false and shims.elasticsearchTool=false for 1.30+
    - Set schema.useHelmHooks=false (required for Terraform Helm provider)
    - Reduce helm_release timeout from 1200s to 600s (no ES startup wait)
  
  ---
## 2026-05-22 - enable persistence

- **Commit:** `73bec27a`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-22 - Assign a pvc to elastic search to avoid loosing it on disruptions

- **Commit:** `6cdd3244`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-13 - Remove EnvironmentType from common tags and update AWS provider to ignore this tag across multiple modules (#326)

- **Commit:** `ed6ca915`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  
  ---
## 2026-05-05 - Feat/riai 3994 update demo (#286)

- **Commit:** `3757adec`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * Add lifecycle ignore_changes for Dynatrace label in Kubernetes namespaces
  
  * Add lifecycle ignore_changes for Dynatrace label in LiteLLM namespace
  
  * Add lifecycle ignore_changes for Dynatrace label in multiple namespaces
  
  * Add empty filter to S3 bucket lifecycle configurations for alb_logs, milvus, and builder_agent_artefacts
  
  * Update S3 bucket policy to include bucket ARN in resource list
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
## 2026-04-15 - cpu min floor to 100m, heavy intensive pods up to 250m

- **Commit:** `2fd1798c`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-04-14 - set minimum cpu to 50m

- **Commit:** `18b61648`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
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
## 2026-04-08 - Merge pull request #186 from Accenture-NEU/feat/RIAI-1517-CleanUp

- **Commit:** `77ec04db`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Feat/riai 1517 clean up
  ---
## 2026-04-08 - upgrade to helm chart 0.74.0

- **Commit:** `b0c104ac`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-08 - Add chart version

- **Commit:** `4a375f55`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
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
## 2026-02-18 - ssl

- **Commit:** `b6e2ccae`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-18 - ssl

- **Commit:** `7d7c53d4`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-18 - Ignore changes to avoid target group replacement

- **Commit:** `79ac6aaf`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-18 - Defensive coding

- **Commit:** `a050a8eb`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-17 - Incorrect usage of credentials

- **Commit:** `f45e52f2`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-17 - Merge branch 'dev' into feat/RIAI-1518-Keycloak-OpenTofu

- **Commit:** `51e9cce3`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-17 - Feat/riai 1316 ia c execute all update (#51)

- **Commit:** `93e95749`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * Fix: Update Milvus and OPA dependencies to include Temporal and Milvus respectively
  
  * chore: Update Aurora outputs for devops17 [skip ci]
  
  * chore: Update EKS outputs for devops17 [skip ci]
  
  * chore: Update Keycloak outputs for devops17 [skip ci]
  
  * chore: Update Aurora outputs for devops17 [skip ci]
  
  * chore: Update EKS outputs for devops17 [skip ci]
  
  * chore: Update Keycloak outputs for devops17 [skip ci]
  
  * chore: Update Milvus outputs for devops17 [skip ci]
  
  * chore: Update OPA outputs for devops17 [skip ci]
  
  * chore: Update OPA outputs for devops17 [skip ci]
  
  * chore: Update OPA outputs for devops17 [skip ci]
  
  * Fix: Increase timeout for Temporal Helm release to 20 minutes for Elasticsearch initialization
  
  * Update .github/workflows/ot_riai_all.yml
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  
  * Update .github/workflows/ot_riai_all.yml
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  
  * Update .github/workflows/ot_riai_all.yml
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  
  ---------
  
  Co-authored-by: github-actions[bot] <github-actions[bot]@users.noreply.github.com>
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-02-17 - Fixes

- **Commit:** `3cee794f`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-17 - Move external urls to their own modules

- **Commit:** `fb31f23b`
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
## 2026-02-16 - Feat/riai 1316 iac execute all (#41)

- **Commit:** `216731d8`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * Add input options for conditional deployment of network, foundation, and aurora
  
  * Add DNS approval option and update deployment conditions in orchestration workflow
  
  * Add inputs for target environment and execution mode in workflow_call
  
  * Update artifact naming to include application name in Aurora, Keycloak, and Milvus deployment workflows
  
  * Update workflow summary messages for skipped infrastructure phases
  
  * Update artifact naming to include application name in EKS and Temporal deployment workflows
  
  * Add plan summary output to OpenTofu action and workflows
  
  * Update default target environment in workflow to 'devops'
  
  * Refactor environment variable references in AWS deployment workflow
  
  * Enhance summary output for network and DNS approval stages in deployment workflow
  
  * Update branch (#33)
  
  * nginx
  
  * tune
  
  * chore: Update EKS outputs for devops11 [skip ci]
  
  * chore: Update EKS outputs for devops11 [skip ci]
  
  * Update aws/foundation/main.tf
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  
  * Update aws/foundation/modules/nginx_ingress/main.tf
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  
  * expose health check endpoint
  
  * chore: Update EKS outputs for devops11 [skip ci]
  
  * health
  
  * chore: Update EKS outputs for devops11 [skip ci]
  
  * workaround
  
  * chore: Update EKS outputs for devops11 [skip ci]
  
  * Added temporary hardcoded values in action.yml for testing of marketplace client creation, update the configure-keycloak.sh to dynamically accept a set of templates, created the marketplace-public-client-temp.json for testing purpose.
  
  * Update the config to use the right template file for temporal-client instead of temporal only.
  
  * Fix to revert the jq command to system setup of github.
  
  * More reusable actions
  
  * Reusable
  
  * typo
  
  * expose new opa ssm
  
  * chore: Update OPA outputs for devops11 [skip ci]
  
  * include http
  
  ---------
  
  Co-authored-by: eloydomingo <eloy.domingo@accenture.com>
  Co-authored-by: github-actions[bot] <github-actions[bot]@users.noreply.github.com>
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  Co-authored-by: Harry Reynoso <harry.m.reynoso@accenture.com>
  
  * Refactor EKS public access CIDR handling to only allow runner IPs and update main.tf to enforce public IPs only
  
  * Enhance EKS IP Whitelist Manager to check for existing runner IP before removal and update deployment workflow to remove unused output
  
  * Add runner IP to EKS public access in deployment workflow
  
  * Add EKS API access propagation wait steps after IP whitelist updates
  
  * Reduce wait time for EKS API access propagation from 60s to 10s in deployment workflow
  
  * chore: Update EKS outputs for devops16 [skip ci]
  
  * chore: Update Aurora outputs for devops16 [skip ci]
  
  * fix: Update artifact naming to include application name in deployment workflows
  
  * chore: Update Keycloak outputs for devops16 [skip ci]
  
  * feat: Add cleanup step to remove Runner IP from EKS Public Access after deployment
  
  * chore: Update Aurora outputs for devops17 [skip ci]
  
  * chore: Update EKS outputs for devops17 [skip ci]
  
  * chore: Update Keycloak outputs for devops17 [skip ci]
  
  * fix: Increase Helm release timeout for Temporal to allow Elasticsearch initialization
  
  * chore: Remove obsolete network infrastructure variable files for dev01, devops11, and devops12
  
  * chore: Update Keycloak outputs for devops17 [skip ci]
  
  * chore: Update Keycloak outputs for devops16 [skip ci]
  
  * chore: Update Keycloak outputs for devops16 [skip ci]
  
  * chore: Update Keycloak outputs for devops16 [skip ci]
  
  * chore: Update Keycloak outputs for devops16 [skip ci]
  
  * chore: Update Keycloak outputs for devops16 [skip ci]
  
  * fix: Update output reference for Temporal client secret in Keycloak configuration
  
  * chore: Update Keycloak outputs for devops16 [skip ci]
  
  * fix: Add EKS API propagation wait steps to OPA deployment workflow
  
  * fix: Prevent SIGPIPE exit code 141 in OpenTofu version check
  
  * fix: Add missing 'in' keyword import to OPA test policy
  
  * fix: Add EKS API propagation wait steps to Keycloak, Milvus, and Temporal workflows
  
  * fix: Fix delta bundle path handling to use correct relative paths
  
  * fix: Rename opa_revision to opa_git_revision to match Terraform variable
  
  * feat: Add wait-for-eks-api composite action for K8s API connectivity testing
  
  - Create reusable composite action that tests actual Kubernetes API endpoint
  - Replace all inline Wait steps across 5 workflows with the new action
  - Test K8s /healthz endpoint instead of just AWS describe-cluster API
  - Accept HTTP 200/401/403 as 'reachable' (401/403 means API responds)
  - Use 15s initial wait, 6 retry attempts with 30s intervals
  - Centralizes EKS connectivity testing logic for easier maintenance
  
  Resolves EKS API timeout errors caused by CIDR propagation delays
  
  * fix: Add retry logic to opentofu-init for transient network errors
  
  - Retry tofu init up to 3 times with exponential backoff (30s, 60s, 120s)
  - Handles OpenTofu registry timeouts gracefully
  - Preserves exit code for actual failures after all retries
  
  * Update .github/workflows/ot_riai_all.yml
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  
  ---------
  
  Co-authored-by: eloydomingo <eloy.domingo@accenture.com>
  Co-authored-by: github-actions[bot] <github-actions[bot]@users.noreply.github.com>
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  Co-authored-by: Harry Reynoso <harry.m.reynoso@accenture.com>
  ---
## 2026-02-03 - More sensitive upstream

- **Commit:** `7982a556`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-03 - Remove duplicated ssm

- **Commit:** `d34ad321`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-03 - Apply suggestion from @Copilot

- **Commit:** `ef9dd7d6`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-01-29 - Keycloak Review

- **Commit:** `085d54ef`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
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
## 2026-01-28 - wrong realm and url

- **Commit:** `cc3166e2`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-28 - timeoput too long

- **Commit:** `6e599617`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-28 - wrong user

- **Commit:** `2f0e31e3`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-28 - Wrong user

- **Commit:** `77e2c8d9`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-28 - Update aws/temporal/tfvars/performance.tfvars

- **Commit:** `db0b9507`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-01-28 - temporal tf vars for new layers

- **Commit:** `7147d127`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-27 - New environment type layers

- **Commit:** `5557dc2c`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-27 - remove piab references

- **Commit:** `bd37ae72`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-27 - Fixes

- **Commit:** `389f53ce`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-27 - Initial pipeline fro temporal

- **Commit:** `7edafc20`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-20 - remove fpe

- **Commit:** `4585fbf9`
- **Author:** Wolf, Melanie <melanie.wolf+accent@accenture.com>
- **Full message:**

  
  ---
## 2026-01-20 - rename init file

- **Commit:** `4345ff97`
- **Author:** Wolf, Melanie <melanie.wolf+accent@accenture.com>
- **Full message:**

  
  ---
## 2026-01-20 - Changes based on Copilot review in PR on GHE

- **Commit:** `5e80063e`
- **Author:** Wolf, Melanie <melanie.wolf+accent@accenture.com>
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
