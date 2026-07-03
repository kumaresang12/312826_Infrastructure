# Changelog - milvus

> Auto-generated from git history on 2026-07-03 08:43:24
> 
> Total commits: 57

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
## 2026-06-11 - Merge branch 'dev' into feat/RIAI-0000-ISD-bumb-08062026

- **Commit:** `a2314705`
- **Author:** Llamojha, Alvaro <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-06-09 - Remove gp2 from milvus as is not longer in use

- **Commit:** `f9cdc47d`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-06-09 - refactor: remove gp2 storage class patching as it's no longer needed ΓÇª (#394)

- **Commit:** `bcb9f355`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * refactor: remove gp2 storage class patching as it's no longer needed for modern EKS clusters
  
  * Potential fix for pull request finding
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  
  ---------
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-06-08 - fix: remediate ISD container image vulnerabilities

- **Commit:** `9d74bfa7`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

    - Bump ingress-nginx chart 4.11.8 ΓåÆ 4.15.1 (patches curl/openssl/libxml2/musl CVEs)
    - Add enable-annotation-validation: false to preserve least_conn compat
    - Bump Strimzi operator 0.51.0 ΓåÆ 1.0.0 (patches libarchive CVE)
    - Migrate Strimzi CRDs from v1beta2 ΓåÆ v1 (required by 1.0.0)
    - Switch Milvus from Pulsar v2 (2.9.5) to Pulsar v3 (3.0.7)
  
  ---
## 2026-05-25 - Switch over Milvus to its dedicated node group

- **Commit:** `99266532`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-25 - Merge branch 'dev' of https://github.com/Accenture-NEU/312826_Infrastructure into feat/RIAI-0000-PVC-for-milvus

- **Commit:** `3dc8d76a`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-25 - Pre-release change

- **Commit:** `cb5f9785`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-21 - Re-size sandbox and size 10m for higher envs

- **Commit:** `4fef130b`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-20 - Comment out nodegroup select for first node group only deployment

- **Commit:** `31413ff8`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-20 - Change taint with node selector

- **Commit:** `51fb22f6`
- **Author:** test <test@test.com>
- **Full message:**

  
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
## 2026-05-19 - Dedicated node group in aws/milvus

- **Commit:** `f3ae1b82`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-19 - Add milvus recommendations into right sizing

- **Commit:** `9fc95427`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-18 - Adding sandbox

- **Commit:** `a3f53012`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-18 - feat(milvus): add dedicated EKS node group for Milvus isolation

- **Commit:** `10f3663f`
- **Author:** test <test@test.com>
- **Full message:**

    - Add conditional Milvus node group (r6i.xlarge ├ù 2, 200GiB disk)
      with taint dedicated=milvus:NoSchedule and matching label
    - Add nodeSelector + tolerations for all Milvus components,
      Pulsar subcharts (bookkeeper, broker, proxy, zookeeper,
      autorecovery), and etcd
    - Right-size development resource allocations:
      - Datanode: 2Gi/8Gi (was 384Mi/768Mi)
      - Querynode: 8Gi/16Gi, disk bumped to 50Gi
      - Pulsar broker: 2Gi/4Gi, bookies: 1.5Gi/2Gi
      - Fix proxy limits (was 100m/320Mi < requests)
    - Add documentation: dedicated node group README
  
  ---
## 2026-05-18 - Update milvus datanode resources

- **Commit:** `109d3c67`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-14 - Enable sandbox too

- **Commit:** `e20842a7`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-13 -   - 10Gi ephemeral-storage request + limit (hard cap)   - lazyload enabled ΓÇö only fetches data from S3 on demand   - tiered storage eviction enabled ΓÇö evicts cache at 80% disk usage, targets 75%   - background eviction enabled ΓÇö runs eviction in a separate thread

- **Commit:** `32c3d509`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-13 - revert back the PVC to ephemeral

- **Commit:** `210013a0`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-13 - Increasing PVC to 100GB

- **Commit:** `e9619589`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-13 - feat: RIAI-0000 add ephemeral-storage limit for querynode when mmap is enabled

- **Commit:** `55f35e09`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-13 - Remove EnvironmentType from common tags and update AWS provider to ignore this tag across multiple modules (#326)

- **Commit:** `ed6ca915`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  
  ---
## 2026-05-12 - Rightsizing milvus mixcoord

- **Commit:** `d4c4f2bc`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-05-12 - Increase rightsize for milvus

- **Commit:** `45f5332f`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-05-12 - feat: RIAI-0000 Fix Milvus mmap setup

- **Commit:** `12f1c9fd`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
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
## 2026-04-15 - Merge branch 'dev' into feat/RIAI-3295-EKS-Rightsizing

- **Commit:** `6fbb313d`
- **Author:** Llamojha, Alvaro <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - cpu min floor to 100m, heavy intensive pods up to 250m

- **Commit:** `2fd1798c`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - Adjust CPU resources for pulsar proxy (#215)

- **Commit:** `38cfd11e`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  Updated CPU request and limit for pulsar proxy.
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
## 2026-04-07 - fix(eks,milvus): Pin CloudWatch Observability addon version and standardize Pulsar bookie resources

- **Commit:** `4d6c61f4`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  - Pin amazon-cloudwatch-observability addon to v4.10.3-eksbuild.1 in base configuration to prevent IMDS 403 errors that crash Python apps
  - Update EKS addons_versions variable description to emphasize explicit version pinning requirement
  - Standardize Pulsar bookie resource requests/limits across all environments (development, performance, production, sandbox, test) to 250m CPU request, 1 CPU limit, 4Gi memory request, 6Gi memory limit
  - Add detailed comments explaining CloudWatch Observability OTel injection risks with unpinned versions
  - Prevents pod startup failures caused by incompatible addon versions auto-injecting observability sidecars
  
  ---
## 2026-04-07 - Revert "feat(autoscaling): Add KEDA ScaledObject support across core modules"

- **Commit:** `8e09dc42`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  This reverts commit 231ec28a55f46a222acd506278f2dd492e321b92.
  
  ---
## 2026-04-07 - feat(autoscaling): Add KEDA ScaledObject support across core modules

- **Commit:** `231ec28a`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  - Add KEDA ScaledObject resources for NGINX Ingress, Keycloak, LiteLLM, Milvus, OPA, and Temporal modules
  - Introduce KEDA autoscaling variables (keda_enabled, min/max replicas, CPU/memory thresholds, cooldown and polling intervals) to all affected modules
  - Enable conditional KEDA deployment with sensible defaults (min: 2-3 replicas, max: 6-10 replicas, thresholds: 80%)
  - Configure CPU and memory-based triggers for dynamic pod scaling across all services
  - Replace HPA with KEDA when enabled to avoid scaling conflicts
  - Standardize autoscaling configuration across foundation and application modules for consistent behavior
  
  ---
## 2026-04-06 - feat(foundation): Add EKS scaling and CloudWatch observability controls

- **Commit:** `6562da5f`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  - Add workflow inputs for EKS node scaling (desired, min, max size) with override capability
  - Add enable_cloudwatch_observability workflow input and variable support
  - Implement priority-based variable resolution (input > env var > tfvars) for EKS scaling
  - Add CloudWatch Observability add-on configuration to EKS module
  - Update EKS module variables to support new observability and scaling parameters
  - Add Milvus tfvars configurations for all environments (development, performance, production, sandbox, test)
  - Align ALB module variables with updated naming conventions
  - Duplicate variable handling logic across all workflow deployment jobs for consistency
  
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
## 2026-02-17 - Move external urls to their own modules

- **Commit:** `fb31f23b`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-03 - Remove duplicated ssm

- **Commit:** `d34ad321`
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
## 2026-01-27 - New environment type layers

- **Commit:** `5557dc2c`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-23 - wrong policy

- **Commit:** `6f678af0`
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
## 2026-01-22 - Namespace

- **Commit:** `334c47a6`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-21 - Migrate eks and milvus pipelines to GHE, with new environment definition approach

- **Commit:** `050e5d2f`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-21 - New vars files

- **Commit:** `8cc53157`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-21 - MOve Milvus to new env approach

- **Commit:** `f924b590`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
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
