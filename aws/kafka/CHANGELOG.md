# Changelog - kafka

> Auto-generated from git history on 2026-07-03 08:43:22
> 
> Total commits: 31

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
## 2026-06-09 - Update aws/kafka/tfvars/performance.tfvars

- **Commit:** `913a8140`
- **Author:** Sunilrao Chachere, Pranat <pranat.s.chachere@accenture.com>
- **Full message:**

  Co-authored-by: Llamojha, Alvaro <alvaro.llamojha@accenture.com>
  ---
## 2026-06-09 - Update aws/kafka/tfvars/performance.tfvars

- **Commit:** `f416a1a8`
- **Author:** Sunilrao Chachere, Pranat <pranat.s.chachere@accenture.com>
- **Full message:**

  Co-authored-by: Llamojha, Alvaro <alvaro.llamojha@accenture.com>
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
## 2026-05-04 - Apply Fixes of CoPilot Code Reviews

- **Commit:** `844e4f0a`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-29 - Merge remote-tracking branch 'origin/dev' into feat/RIAI-2829-sofiaOTEL

- **Commit:** `4412dc30`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-27 - feat: re-enable LiteLLM HPA and tune performance env resources

- **Commit:** `f01be68e`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-23 - Update aws/kafka, and aws/secgov - change kafka-exporter port number

- **Commit:** `d65d2c6c`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-23 - Update aws/kafka/kafka-core.tf - add kafka_exporter resource

- **Commit:** `c2076a67`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-23 - Update aws/kafka, and aws/secgov - integrate OTEL to Kafka

- **Commit:** `36d58772`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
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
## 2026-04-14 - Merge branch 'dev' of https://github.com/Accenture-NEU/312826_Infrastructure into feat/RIAI-3295-EKS-Rightsizing

- **Commit:** `9ae2d0ed`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-04-14 - fix: prepare for performance sync

- **Commit:** `d8fb3a34`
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
## 2026-04-14 - Merge pull request #199 from Accenture-NEU/feat/RIAI-2830-Provisioning-Kafka-Topic

- **Commit:** `dd9dbbea`
- **Author:** Poquiz, Jhem A. <john.mark.a.poquiz@accenture.com>
- **Full message:**

  [RIAI-2830] fix: Update the Provisioning of Kafka Topic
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
## 2026-04-13 - [RIAI-2830] fix: Update the Timeout

- **Commit:** `05556f56`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-13 - [RIAI-2830] update: Add default value

- **Commit:** `10d4b850`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-10 - Update the security protocol default value

- **Commit:** `f08c711c`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-10 - [RIAI-2830] update: Fix SSM Parameters

- **Commit:** `ac29ec91`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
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
## 2026-03-18 - Feat/riai 2025 kafka update01 (#121)

- **Commit:** `8ca75c57`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * Update README and Terraform files to reflect Strimzi Kafka Operator usage
  
  * Update README to include instructions for upgrading Strimzi CRDs
  
  * Update README to clarify topic replication settings for Strimzi Kafka
  
  * Enhance broker pod restart logic for Strimzi upgrades to handle multiple pods and increase timeout
  
  * Improve broker pod restart logic during Strimzi upgrades to check for existing pods before attempting a restart
  
  * Update broker pod restart logic to use bash interpreter for improved compatibility
  
  * Update README with instructions for upgrading Strimzi CRDs on Windows and Linux/macOS
  
  * Fix translation in upgrade script: update German to English for KafkaTopic API version output
  
  * Refactor upgrade script for Strimzi CRDs: enhance comments, improve error messages, and standardize output language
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
## 2026-03-06 - Feat/riai 1136 kafka02 (#102)

- **Commit:** `7686a059`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * feat(kafka): Add environment and stage inputs to Kafka deployment job
  
  * feat(kafka): Update Kafka job dependencies and description for clarity
  
  * feat(kafka): Update Kafka job configuration and dependencies in orchestration workflow
  
  * feat(litellm): Enhance model list variable description and update parameter type
  
  * feat(kafka): Add read permission for actions in Kafka deployment workflow
  
  * feat(kafka): Swap Milvus and Kafka job configurations in orchestration workflow
  
  * feat(kafka): Enhance OpenTofu apply step with additional parameters for application name and backend configuration
  
  * feat(kafka): Update image configuration to use AWS ECR Public and set pull policy
  
  * feat(kafka): Add JMX Exporter image configuration using AWS ECR Public
  
  * feat(kafka): Update Kafka Helm chart version and enhance resource configurations for brokers and zookeepers
  
  * feat(kafka): Add dependency for opentofu-destroy job on opentofu-plan
  
  * feat(kafka): Remove deprecated Kafka controller variables from configuration
  
  * feat(kafka): Update OpenTofu job to apply destroy stage and remove redundant destroy step
  
  * feat(kafka): Update Helm repository URL for Kafka deployment
  
  * feat(kafka): Update Helm repository URL for Kafka deployment
  
  * feat(kafka): Update image configuration keys for Helm release
  
  * feat(kafka): Add Zookeeper connection string to Kafka Helm release configuration
  
  * feat(kafka): Enhance Kafka deployment with Zookeeper configuration and connection settings
  
  * feat(kafka): Remove image configuration settings from Zookeeper Helm release
  
  * feat(kafka): Migrate to Strimzi Operator for Kafka deployment and remove Zookeeper dependencies
  
  * feat(terraform): Remove provider version constraints from main configuration
  
  * feat(kafka): Update Kafka configuration and outputs for Strimzi integration
  
  * feat(kafka): Update watchNamespaces format in Strimzi operator Helm release
  
  * feat(kafka): Add replace and wait parameters to Strimzi operator Helm release
  
  * feat(kafka): Add cleanup for orphaned RoleBindings before Strimzi installation
  
  * feat(kafka): Simplify cleanup command for Strimzi RoleBindings in Helm release
  
  * feat(kafka): Update cleanup process for Strimzi RoleBindings and remove unused null provider
  
  * feat(kafka): Update dependency reference for Strimzi operator Helm release cleanup
  
  * feat(kafka): Enhance cleanup process for orphaned RoleBindings in Strimzi installation
  
  * feat(kafka): Implement cleanup for orphaned Strimzi RoleBindings in deployment workflow
  
  * feat(kafka): Add cleanup step for orphaned Strimzi resources in deployment workflow
  
  * feat(kafka): Add final cleanup step for Strimzi resources before OpenTofu apply
  
  * feat(kafka): Enhance final cleanup process for Strimzi resources and update Helm release settings
  
  * feat(kafka): Enhance Strimzi resource management with comprehensive checks and cleanup steps
  
  * feat(kafka): Refactor cleanup process and Helm release settings for Strimzi operator
  
  * chore: Update Aurora outputs for devops18 [skip ci]
  
  * chore: Update EKS outputs for devops18 [skip ci]
  
  * chore: Update Keycloak outputs for devops18 [skip ci]
  
  * chore: Update Temporal outputs for devops18 [skip ci]
  
  * chore: Update Milvus outputs for devops18 [skip ci]
  
  * chore: Update OPA outputs for devops18 [skip ci]
  
  * chore: Update MinIO outputs for devops18 [skip ci]
  
  * feat(kafka): Increase Helm release timeout for Strimzi operator to 20 minutes
  
  * chore: Update Redis outputs for devops18 [skip ci]
  
  * chore: Update LiteLLM outputs for devops18 [skip ci]
  
  * feat(kafka): Add debugging steps for Strimzi operator status in deployment workflow
  
  * feat(kafka): Update Strimzi and Kafka versions for compatibility with Kubernetes 1.31+
  
  * feat(kafka): Reduce timeout for Strimzi operator readiness check from 20 to 10 minutes
  
  * fix(kafka): upgrade to Strimzi 0.51.0 and Kafka 4.2.0 for K8s 1.34 support
  
  - Strimzi 0.51.0 supports Kubernetes 1.30-1.34 (released March 2026)
  - Upgrade Kafka from 3.9.0 to 4.2.0
  - Update metadata version to 4.2-IV0 for KRaft mode
  - Resolves emulationMajor field error from fabric8 kubernetes-client
  
  * fix(kafka): quote JVM -XX options as strings for Strimzi CRD validation
  
  - Strimzi CRD requires -XX options to be string type
  - Fixed +UseG1GC, MaxGCPauseMillis, InitiatingHeapOccupancyPercent, G1HeapRegionSize
  
  * fix(kafka): add KafkaNodePool for Strimzi 0.49+ compatibility
  
  - Strimzi 0.49+ requires KafkaNodePool resources
  - Added kafka_nodepool with combined controller+broker roles
  - Removed deprecated replicas/storage/resources from Kafka CR
  - Added strimzi.io/node-pools annotation to Kafka CR
  - Storage, resources, JVM options now in KafkaNodePool
  
  * fix(kafka): remove duplicate closing brackets in kafka-core.tf
  
  * fix(kafka): correct JVM -XX option syntax for +UseG1GC
  
  - Boolean flags like +UseG1GC must have empty value ({})
  - Numeric options remain as strings
  - Fixes: Unrecognized VM option '+UseG1GC'
  
  * fix(kafka): update JVM -XX option syntax for UseG1GC in kafka-core.tf
  
  * fix(kafka): disable Entity Operator due to v1 API incompatibility
  
  - Strimzi 0.51.0 Entity Operator expects v1 API
  - Helm chart only provides v1beta2 CRDs
  - Topics/users can be managed via Kafka APIs directly
  - Prevents entity-operator CrashLoopBackOff
  
  * fix(kafka): configure kubectl provider explicitly
  
  - Added kubectl provider configuration with EKS credentials
  - Uses same auth as kubernetes/helm providers
  - Fixes inconsistent provider configuration
  - Resolves Copilot AI review comment
  
  * fix(kafka): use string hash for time_sleep trigger
  
  - Changed trigger from yaml_body_parsed (object) to md5(yaml_body) (string)
  - time_sleep provider requires triggers to be strings
  - Maintains change detection when Kafka manifest changes
  - Resolves Copilot AI review comment
  
  * fix(kafka): wrap kafka_metadata_version variable in quotes
  
  * fix(kafka): include var.common_tags in common_tags merge
  
  * Update .github/workflows/ot_kafka_aws_deployment.yml
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  
  * fix(kafka): update Entity Operator comment for CRD API v1 incompatibility
  
  ---------
  
  Co-authored-by: github-actions[bot] <github-actions[bot]@users.noreply.github.com>
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-03-04 - feat(kafka): Initial implementation of Kafka deployment module on EKS (#90)

- **Commit:** `ec799e8f`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * feat(kafka): Initial implementation of Kafka deployment module on EKS
  
  - Added .gitignore for Terraform files
  - Created README.md with module overview, usage instructions, and environment configurations
  - Implemented kafka-core.tf for Kafka deployment using Helm
  - Defined local variables in locals.tf for SSM prefix and common tags
  - Configured main.tf for provider setup and EKS cluster data source
  - Added outputs.tf for exposing Kafka deployment details
  - Created rai_specific.tf for customer-specific configurations
  - Implemented SSM parameter inputs and outputs for Kafka connection details
  - Defined base, development, performance, production, sandbox, and test environment configurations in tfvars
  - Added variables.tf for all configurable parameters in the module
  - Established version constraints in versions.tf
  
  * Update aws/kafka/README.md
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  
  * feat(kafka): Update Kafka deployment configurations and enhance workflow for EKS
  
  * feat(kafka): Remove unused random provider and delete version constraints file
  
  ---------
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
