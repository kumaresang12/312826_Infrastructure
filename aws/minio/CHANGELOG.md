# Changelog - minio

> Auto-generated from git history on 2026-07-03 08:43:24
> 
> Total commits: 26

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
## 2026-06-19 - Removed the extra Paranthesis to address syntax issue

- **Commit:** `ad2d8921`
- **Author:** Pranat Chachere <pranat.s.chachere@accenture.com>
- **Full message:**

  
  ---
## 2026-06-19 - Updated permanent-redirect URL for the -minio prefix

- **Commit:** `abbe0169`
- **Author:** Pranat Chachere <pranat.s.chachere@accenture.com>
- **Full message:**

  
  ---
## 2026-06-19 - Updated the permanent-redirect URL for Ingress

- **Commit:** `9e7962dc`
- **Author:** Pranat Chachere <pranat.s.chachere@accenture.com>
- **Full message:**

  
  ---
## 2026-06-19 - Updated the ingress permanent-redirect

- **Commit:** `2be3ebc3`
- **Author:** Pranat Chachere <pranat.s.chachere@accenture.com>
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
## 2026-04-24 - Update minio-core.tf (#255)

- **Commit:** `45a3d099`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * Update minio-core.tf
  
  * Potential fix for pull request finding
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  
  * Refactor MinIO values configuration
  
  Refactor MinIO configuration to merge user and service account creation logic, conditionally set deployment strategy for standalone mode.
  
  ---------
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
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
## 2026-04-09 - feat: Locking versions based on demo01 env

- **Commit:** `44945049`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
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
## 2026-03-25 - new parameter

- **Commit:** `739bd7d4`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-25 - Cleaning

- **Commit:** `f7440582`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-25 - more minio

- **Commit:** `3ae064c2`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-24 - Update aws/minio/variables.tf

- **Commit:** `b1784964`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-03-24 - Subdomain for minio

- **Commit:** `a1274ccc`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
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
## 2026-03-13 - Consistency

- **Commit:** `e2083eaa`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-13 - Update aws/minio/outputs.tf

- **Commit:** `87b8d428`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-03-12 - Adjustments on ssm parameters

- **Commit:** `db246dc3`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-26 - Feat/riai 1135 minio (#76)

- **Commit:** `9363c45f`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * feat: Add GitHub Actions workflow for MinIO deployment to AWS EKS
  
  - Created ot_minio_aws_deployment.yml for managing MinIO deployment using OpenTofu.
  - Implemented reusable composite actions for better maintainability.
  - Added environment validation and OpenTofu plan, apply, and destroy jobs.
  - Included steps for AWS credentials configuration and EKS access setup.
  - Added verification steps for MinIO deployment stability.
  
  chore: Add .gitignore for MinIO module
  
  - Ignored Terraform/OpenTofu generated files to keep the repository clean.
  
  docs: Create README.md for MinIO deployment
  
  - Provided an overview of MinIO, prerequisites, usage instructions, configuration options, and access methods.
  
  feat: Implement locals.tf for MinIO module
  
  - Defined local values for SSM parameter prefixes and EKS cluster configurations.
  
  feat: Create main.tf for MinIO deployment
  
  - Set up Terraform providers for AWS, Kubernetes, Helm, and Kubectl.
  - Configured data sources for EKS cluster information.
  
  feat: Add minio-core.tf for Helm deployment of MinIO
  
  - Created resources for MinIO namespace, credentials secret, and Helm release.
  - Configured persistence and resource requests/limits.
  
  feat: Define outputs in outputs.tf for MinIO module
  
  - Added outputs for MinIO namespace, release name, endpoints, and credentials.
  
  chore: Add rai_specific.tf for project-specific configurations
  
  - Placeholder for any future RAI-specific configurations.
  
  feat: Implement ssm-inputs.tf for reading SSM parameters
  
  - Read necessary SSM parameters for EKS cluster configuration.
  
  feat: Create ssm-outputs.tf for writing MinIO outputs to SSM
  
  - Write MinIO endpoint and credentials to SSM for downstream usage.
  
  chore: Add example tfvars file for MinIO deployment
  
  - Provided a template for environment-specific variable configurations.
  
  feat: Define variables in variables.tf for MinIO module
  
  - Added variables for AWS configuration, MinIO settings, resource limits, and tagging.
  
  chore: Add version constraints in versions.tf for OpenTofu/Terraform
  
  * feat: Add MinIO configuration files for various environments (base, development, performance, production, sandbox, test)
  
  * feat: Add optional domain name variable for MinIO configuration
  
  * chore: Update MinIO outputs for devops17 [skip ci]
  
  * feat: Add MinIO status reporting to workflow summary
  
  * feat: Implement ALB integration for MinIO with configurable endpoints and health checks
  
  * feat: Update MinIO API endpoint and health check paths in ALB integration
  
  * feat: Simplify description for MinIO deployment option in workflow
  
  * feat: Update ALB listener rule priorities for MinIO configuration
  
  * chore: Update MinIO outputs for devops17 [skip ci]
  
  * feat: Add ALB listener rule priorities documentation to avoid conflicts
  
  * feat: Update MinIO service labels and add console sub-path configuration for ALB integration
  
  * feat: Enhance MinIO ALB integration with nginx-ingress support and update configurations
  
  * feat: Update ALB integration outputs for Direct Mode and add ingress mode configuration
  
  * chore: Update MinIO outputs for devops17 [skip ci]
  
  * feat: Add additional path patterns for nginx-ingress to support MinIO console
  
  * chore: Update MinIO outputs for devops17 [skip ci]
  
  * feat: Update EKS API access propagation action to use centralized repository
  
  * feat: Enhance MinIO ALB integration with nginx-ingress support and update path patterns
  
  * chore: Update EKS outputs for devops17 [skip ci]
  
  * chore: Update MinIO outputs for devops17 [skip ci]
  
  * feat: Update MinIO ingress path rewriting to support optional trailing slashes
  
  * chore: Update MinIO outputs for devops17 [skip ci]
  
  * feat: Update AWS OIDC authentication action to use specific repository reference
  
  * feat: Update EKS access actions to use specific repository references
  
  * feat: Update ALB integration to enable external S3-compatible API access in sandbox
  
  * chore: Update EKS outputs for devops17 [skip ci]
  
  * chore: Update MinIO outputs for devops17 [skip ci]
  
  * chore: Update EKS outputs for devops17 [skip ci]
  
  * chore: Update MinIO outputs for devops17 [skip ci]
  
  * chore: Update EKS outputs for dev01 [skip ci]
  
  * chore: Update MinIO outputs for dev01 [skip ci]
  
  * chore(minio): improve ingress documentation for path rewriting
  
  * chore: Update EKS outputs for devops17 [skip ci]
  
  * chore: Update MinIO outputs for devops17 [skip ci]
  
  * fix(minio): revert to working ingress configuration with separate path rules
  
  * chore: Update MinIO outputs for devops17 [skip ci]
  
  * chore: Update MinIO outputs for devops17 [skip ci]
  
  * fix(minio): add redirect from /minio-console to /minio-console/ for proper routing
  
  * chore: Update MinIO outputs for devops17 [skip ci]
  
  * chore: Update MinIO outputs for dev01 [skip ci]
  
  * feat(minio): add service account configuration for S3 API access with limited permissions
  
  * chore: Update MinIO outputs for devops17 [skip ci]
  
  * chore: Update MinIO outputs for dev01 [skip ci]
  
  * feat(minio): enhance service account configuration for S3 API access with improved descriptions and hierarchy
  
  * feat(minio): refactor service account and access key configuration for improved security and clarity
  
  * chore: Update MinIO outputs for devops17 [skip ci]
  
  * Update .github/workflows/ot_riai_all.yml
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  
  * Update aws/minio/README.md
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  
  * chore: Update EKS outputs for devops11 [skip ci]
  
  * feat(minio): update default health check path for MinIO Console
  
  * fix(docs): update nginx-ingress path pattern and enhance architecture note in ALB listener priorities
  
  * feat(minio): update MinIO console redirect URL to include environment name
  
  * refactor(minio): remove sensitive output variables and update security notes
  
  * feat(deployment): filter out sensitive outputs in deployment workflows
  
  ---------
  
  Co-authored-by: github-actions[bot] <github-actions[bot]@users.noreply.github.com>
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
