# Changelog - redis

> Auto-generated from git history on 2026-07-03 08:43:26
> 
> Total commits: 21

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
## 2026-07-01 - Enable redissearch module

- **Commit:** `ed83cb62`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-06-26 - Revert again to 8

- **Commit:** `95137e1f`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-26 - [RIAI-7809] update: Update the default resources value

- **Commit:** `8444cfdc`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-26 - [RIAI-7809] update: Reverted back to 7-alpine

- **Commit:** `10e31853`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-25 - Update the remaining documents version

- **Commit:** `57820d3b`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-25 - [RIAI-7809] update: Update Redis Version

- **Commit:** `c81cb3b6`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-03 - Update aws/redis/tfvars/performance.tfvars

- **Commit:** `5edea44d`
- **Author:** Sunilrao Chachere, Pranat <pranat.s.chachere@accenture.com>
- **Full message:**

  Co-authored-by: Llamojha, Alvaro <alvaro.llamojha@accenture.com>
  ---
## 2026-06-03 - Update aws/redis/tfvars/performance.tfvars

- **Commit:** `ab8bdc79`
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
## 2026-05-13 - Remove EnvironmentType from common tags and update AWS provider to ignore this tag across multiple modules (#326)

- **Commit:** `ed6ca915`
- **Author:** Peters, Frank <frank.peters@accenture.com>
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
## 2026-04-15 -  feat(infra): add litellm embedded pg resources and rightsize perf tier

- **Commit:** `eb2333b7`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

    - Add litellm_pg_resources variable and Helm dynamic sets for embedded
      PostgreSQL CPU/memory configuration
    - Add pg resource values across all env tfvars (sandbox, dev, test, perf)
    - Reduce EKS disk size from 100 to 50 in performance tier
    - Increase Kafka broker CPU limit from 2000m to 4000m in performance tier
    - Increase Redis master memory request from 1Gi to 14Gi in performance tier
  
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
## 2026-03-03 - Feat/riai 1140 redis2 (#85)

- **Commit:** `c21dc6f3`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * feat: Add Redis environment configuration files for various stages
  
  * feat: Update Redis configuration and SSM parameters for improved management
  
  * feat: Update Redis image to official Redis repository for consistency with project manifests
  
  * feat: Update Redis image tag to 7.4.1-debian-12-r3 for consistency across configurations
  
  * feat: Update Redis Helm chart repository to OCI format and adjust image configuration for consistency
  
  * chore: Update Redis outputs for devops17 [skip ci]
  
  * feat: Add Redis deployment configuration to orchestration workflow
  
  * feat: Update Redis documentation and configuration for Bitnami image usage
  
  * feat: Remove unnecessary whitespace in common_tags definition
  
  * feat: Remove redis_image_tag configuration - Helm chart selects compatible image automatically
  
  * chore: Update Redis outputs for devops17 [skip ci]
  
  * feat: Update README to clarify Redis image version selection with Bitnami Helm chart
  
  * feat: Refactor Redis deployment to use Kubernetes manifests and update configuration files
  
  * feat: Update Redis persistence storage class to use encrypted GP3 storage
  
  * chore: Update Redis outputs for devops17 [skip ci]
  
  ---------
  
  Co-authored-by: github-actions[bot] <github-actions[bot]@users.noreply.github.com>
  ---
## 2026-03-02 - feat: Add Redis deployment module with GitHub Actions workflow (#81)

- **Commit:** `1ba30220`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * feat: Add Redis deployment module with GitHub Actions workflow
  
  - Created a new GitHub Actions workflow for deploying Redis to AWS EKS using OpenTofu.
  - Added .gitignore for Terraform state and generated files.
  - Developed README.md for Redis module with usage instructions and configuration details.
  - Implemented locals.tf for local variables related to Redis deployment.
  - Established main.tf for Terraform configuration, including provider setup and resource definitions.
  - Defined outputs.tf for Redis deployment outputs.
  - Created rai_specific.tf as a placeholder for future Reinvention.AI-specific configurations.
  - Developed redis-core.tf for core Redis deployment using Bitnami Helm chart.
  - Added ssm-inputs.tf to read configuration values from SSM Parameter Store.
  - Implemented ssm-outputs.tf to write Redis configuration to SSM Parameter Store.
  - Provided example terraform.tfvars for Redis module configuration.
  - Defined variables.tf for all necessary variables related to Redis deployment.
  - Established versions.tf for OpenTofu/Terraform version constraints.
  
  * feat: Enhance Redis module with security features, configuration options, and network policies
  
  * Update aws/redis/README.md
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  
  ---------
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
