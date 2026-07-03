# Changelog - opa

> Auto-generated from git history on 2026-07-03 08:43:25
> 
> Total commits: 58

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
## 2026-06-02 - Reduce resource allocations for performance testing

- **Commit:** `56e81f8c`
- **Author:** Pranat Chachere <pranat.s.chachere@accenture.com>
- **Full message:**

  Lowered CPU, memory, and storage requests/limits across Aurora, Kafka, Keycloak, Litellm, OPA, Redis, Temporal, and TimescaleDB in performance.tfvars. Reduced Kafka broker replicas from 5 to 3 and downgraded Aurora instance class. These changes optimize resource usage and cost for performance testing environments.
  
  ---
## 2026-06-02 - Revert OPA Bearer Token integration

- **Commit:** `31ba7ef6`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-29 - Fix bundle.tar.gz - remove macOS AppleDouble files causing OPA 0.68.0 manifest decode error

- **Commit:** `569a2f21`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  Root cause: macOS BSD tar adds AppleDouble (._) files when creating tar archives.
  The ._.manifest file starts with null bytes (0x00050x16...) which OPA 0.68.0 reads
  before .manifest, causing: 'bundle load failed on manifest decode: invalid character \x00'
  
  Fix: rebuilt with COPYFILE_DISABLE=1 tar -czf to suppress Apple metadata files.
  Bundle verified with OPA 0.68.0 inspect before committing.
  
  RIAI-3590
  
  ---
## 2026-05-29 - Update bundle.tar.gz - integrate OPA Bearer Token

- **Commit:** `44ea3eb4`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-29 - Update opa-deploy-s3-sidecar.yaml - change livenessProbe, and readinessProble, and add startupProbe

- **Commit:** `b92b25e3`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-29 - Update aws/opa/ssm-outputs.tf - add policy in opa_ssm resource as fix for CoPilot's Code Review

- **Commit:** `00c86bcb`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-29 - Update opa_sanity.py, & all_aws_check_availability.yml - implement OPA Bearer Token; Update aws/opa/ssm-outputs.tf, & aws/opa/variables.tf - apply KMS as fix for CoPilot's Code Reviews

- **Commit:** `98da1240`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-29 - Update aws/opa/opa-config/opa-deploy-s3-sidecar.yaml - increase readinessProbe and livenessProbe initialDelaySeconds

- **Commit:** `edd52db5`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-29 - Update aws/opa/opa-config - change authentication and authorization from ConfigMap to Deployment

- **Commit:** `62b4e72c`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-29 - Update ot_opa_aws_deployment.yml - add "Restart OPA Deployment" Step; Update opa-runtime-config.yaml - change authentication, and authorization

- **Commit:** `302b5127`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-28 - Update aws/opa - implement bearer token in OPA

- **Commit:** `ba078cd7`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-21 - fix image patch version

- **Commit:** `19c0a2b2`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-05-21 - feat: RIAI-0000 ISD Opa and nginx version bump

- **Commit:** `baedc349`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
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
## 2026-04-21 - [RIAI-1839] update: Add Status to OPA ConfigMap

- **Commit:** `4037bd3f`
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
## 2026-03-09 - [RIAI-2054] Add: Add Keycloak SSO

- **Commit:** `4ea371ef`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-02-27 - [RIAI-1839] update: Update New Policy

- **Commit:** `5dbb33eb`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-02-26 - Update typo import v2

- **Commit:** `f60d7ac6`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-02-26 - Update typo import

- **Commit:** `7b7deafb`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-02-26 - [RIAI-1839] update: Update the Policy and Data

- **Commit:** `a9f288c6`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-02-23 - [RIAI-1379] fix: Update Policy files

- **Commit:** `22a73066`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-02-19 - [RIAI-1106] update: Update Policeis for Delta

- **Commit:** `792e2b3c`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-02-19 - Add overwrite flag to OPA SSM parameters for consistency

- **Commit:** `87ade23f`
- **Author:** Peters, Frank <frank.peters+accent@accenture.com>
- **Full message:**

  
  ---
## 2026-02-17 - Move external urls to their own modules

- **Commit:** `fb31f23b`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-16 - [RIAI-1106] Update: Testing Delta bundling

- **Commit:** `1c23a384`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-02-16 - [RIAI-1106] Fix: Update Declared Tags

- **Commit:** `7f3243a8`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-02-16 - Merge pull request #39 from Accenture-NEU/feat/RIAI-1106-Fix-Missing-Variables

- **Commit:** `e5c7184a`
- **Author:** Poquiz, Jhem A. <john.mark.a.poquiz@accenture.com>
- **Full message:**

  [RIAI-1106] Fix: Update missing variables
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
## 2026-02-13 - [RIAI-1106-Fix-Missing-Variables]

- **Commit:** `c44b6998`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-02-13 - [RIAI-1106] fix: Update declared variable

- **Commit:** `f7286c87`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-02-13 - [RIAI-1106] fix: Update Rego Files

- **Commit:** `34feb192`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-02-12 - Merge branch 'dev' into feat/RIAI-1106-OPA-Bundling

- **Commit:** `c88ce903`
- **Author:** Poquiz, Jhem A. <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-02-12 - [RIAI-1106] Fix: Update copilot recommendations v3

- **Commit:** `d56ae1ac`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-02-11 - [RIAI-1106] Fix: Update Copilot reccomendations v2

- **Commit:** `525050b8`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-02-11 - [RIAI-1106] Fix: Update the Copilot suggestions

- **Commit:** `ead101e1`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-02-11 - include http

- **Commit:** `5f11bee8`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-11 - expose new opa ssm

- **Commit:** `5e636137`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-11 - [RIAI-1106] Update: OPA Bundling

- **Commit:** `f2aa4c02`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-02-03 - More sensitive upstream

- **Commit:** `7982a556`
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
## 2026-01-28 - new bundle

- **Commit:** `bbc54935`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-28 - not saved file

- **Commit:** `b09b28a9`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-28 - Review

- **Commit:** `4cfe3c52`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-28 - Translations

- **Commit:** `174758d7`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-28 - missing param

- **Commit:** `fcb23bfe`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-27 - fix in comment

- **Commit:** `874ce656`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-27 - fix

- **Commit:** `2bcf4fd8`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-27 - Update aws/opa/tfvars/performance.tfvars

- **Commit:** `8fe5b06f`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-01-27 - Initial opa pipeline

- **Commit:** `771f3f54`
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
