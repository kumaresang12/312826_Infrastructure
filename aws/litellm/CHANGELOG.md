# Changelog - litellm

> Auto-generated from git history on 2026-07-03 08:43:23
> 
> Total commits: 214 (showing last 100)

---
## 2026-07-02 - Update complexity router configurations in sandbox.tfvars

- **Commit:** `bea80c94`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Switching to a new auto router model config without any Qwen models:
            SIMPLE    = "vertex-gemini-3.1-flash-lite"
            MEDIUM    = "bedrock-claude-sonnet-4-5"
            COMPLEX   = "gpt-5.5"
            REASONING = "bedrock-claude-opus-4-7"
  ---
## 2026-07-01 - Merge pull request #488 from Accenture-NEU/feat/RIAI-6362-UMP-litellm-models

- **Commit:** `22f29a2f`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  Feat/riai 6362 ump litellm models
  ---
## 2026-07-01 - Fix model name format in development.tfvars

- **Commit:** `2e5b53de`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  
  ---
## 2026-07-01 - Clean up api_key comments in sandbox.tfvars

- **Commit:** `24ffe53d`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  Removed commented-out api_key lines for various models in sandbox.tfvars.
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
## 2026-07-01 - Add Azure Foundry keys and new model configurations

- **Commit:** `a0b16512`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  
  ---
## 2026-07-01 - Updated sandbox.tfvars

- **Commit:** `2335280b`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  
  ---
## 2026-06-26 - Potential fix for pull request finding

- **Commit:** `d18ed73a`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-06-26 - Add new models to litellm_model_list in test.tfvars

- **Commit:** `233cff1f`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  
  ---
## 2026-06-25 - Update MEDIUM tier model in development.tfvars

- **Commit:** `e4e58cc9`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Update MEDIUM tier model in development.tfvars - from qwen.qwen3-next-80b-a3b to bedrock-claude-sonnet-4-5.
  ---
## 2026-06-15 - Merge pull request #371 from Accenture-NEU/feat/riai-5768-resize-performance

- **Commit:** `0ac2df3e`
- **Author:** Sunilrao Chachere, Pranat <pranat.s.chachere@accenture.com>
- **Full message:**

  Reduce resource allocations for performance testing
  ---
## 2026-06-15 - Add Azure Foundry API key and endpoint variables to PROD tfvars

- **Commit:** `2cefa155`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  
  ---
## 2026-06-15 - Add Azure Foundry API key and endpoint variables to PERF tfvars

- **Commit:** `39b27248`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  
  ---
## 2026-06-11 - Update development.tfvars

- **Commit:** `76c178f4`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  
  ---
## 2026-06-11 - Potential fix for pull request finding

- **Commit:** `39dc0a7b`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-06-11 - Potential fix for pull request finding

- **Commit:** `02ca5145`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-06-11 - Potential fix for pull request finding

- **Commit:** `5838af48`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-06-11 - Update endpoint references in sandbox.tfvars

- **Commit:** `32f95dab`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  
  ---
## 2026-06-11 - Update API base endpoint variable in sandbox.tfvars

- **Commit:** `d26105a8`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  
  ---
## 2026-06-11 - Add shorter endpoint configuration for Azure Foundry

- **Commit:** `47e45774`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  Added a new endpoint configuration for Azure Foundry OpenAI.
  ---
## 2026-06-11 - Add vertex-gemini-3-pro-image model configuration

- **Commit:** `37816a83`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  
  ---
## 2026-06-10 - Add Bedrock Mantle API keys and update regions

- **Commit:** `77a50cd9`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Add Bedrock Mantle API keys and update regions (most of Mantle models are available in us-east-2 (Ohio).
  ---
## 2026-06-09 - Update litellm-postgresql-cleanup.tf (#399)

- **Commit:** `08445d4f`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  
  ---
## 2026-06-09 - Update complexity router model configurations

- **Commit:** `c5fd94b6`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  
  ---
## 2026-06-09 - Add configuration for gpt-5.5 model

- **Commit:** `81fbda42`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  
  ---
## 2026-06-09 - Remove 'azure-openai-gpt-5-5' model configuration

- **Commit:** `5d6677bc`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  Removed configuration for 'azure-openai-gpt-5-5' model.
  ---
## 2026-06-08 - Add azure-openai-gpt-5.5 model configuration

- **Commit:** `6625d264`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  Added configuration for azure-openai-gpt-5.5 model.
  ---
## 2026-06-04 - Connect liteLLM to Aurora (DO NOT MERGE YET) (#273)

- **Commit:** `8eabf828`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  * Switch to external mode
  
  * specific database
  
  * fix
  
  * litellm healthcheck path
  
  * all envs type with aurora
  
  * Change provider
  
  * Comments
  
  * wait for rollaout before provisioning
  
  * Ensure boolean values are converted to strings for Helm
  
  Updated values for postgresql.enabled and postgresql.install to use tostring() for correct type handling.
  
  * Update litellm-core.tf
  
  * Update litellm-core.tf
  
  * Refactor PostgreSQL configuration in litellm-core.tf
  
  Updated PostgreSQL configuration to use explicit set blocks for enabling and configuring resources, ensuring compatibility with Helm charts.
  
  * Disable PostgreSQL embedded mode settings
  
  Set PostgreSQL enabled and install values to false.
  
  * Create litellm-postgresql-cleanup.tf
  
  * Update litellm-core.tf
  
  * Update litellm-core.tf
  
  * Update litellm-postgresql-cleanup.tf
  
  * Update litellm-core.tf
  
  * Update locals.tf
  
  * Update ssm-inputs.tf
  
  * Refactor database name reference and clean up comments in SSM inputs
  
  * Add PostgreSQL cleanup job verification to deployment workflow
  
  * Refactor PostgreSQL cleanup job annotations to trigger on Helm release updates
  
  * Fix type conversion for Helm release revision in PostgreSQL cleanup job annotations
  
  * Set database init job TTL to 0 for idempotent execution
  
  * Update database init job to run asynchronously and avoid recreation on every apply
  
  * Refactor LiteLLM database initialization job to use kubernetes_manifest for improved management and idempotency
  
  * Add computed_fields to Kubernetes jobs for automatic field management
  
  * Refactor computed_fields in Kubernetes jobs to simplify metadata handling
  
  * Refactor database initialization and cleanup jobs to use Kubernetes Job resources and add version triggers for idempotent execution
  
  * Add ignore_changes to Kubernetes job lifecycle to prevent unnecessary recreation on apply
  
  * Refactor LiteLLM database initialization and cleanup jobs to use kubectl_manifest for improved stability and idempotency
  
  * Add kubectl provider configuration and update required providers in Terraform
  
  * Remove deprecated provider configurations and add kubectl provider for improved deployment management
  
  * Update database initialization job TTL to prevent unnecessary recreation and ensure idempotency
  
  * Add litellm_wait_for_deployment variable to environment configurations for troubleshooting
  
  ---------
  
  Co-authored-by: Peters, Frank <frank.peters@accenture.com>
  Co-authored-by: Peters, Frank <frank.peters+accent@accenture.com>
  ---
## 2026-06-03 - Update aws/litellm/tfvars/performance.tfvars

- **Commit:** `ff793cbf`
- **Author:** Sunilrao Chachere, Pranat <pranat.s.chachere@accenture.com>
- **Full message:**

  Co-authored-by: Llamojha, Alvaro <alvaro.llamojha@accenture.com>
  ---
## 2026-06-03 - Update aws/litellm/tfvars/performance.tfvars

- **Commit:** `08ffea76`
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
## 2026-05-27 - Test

- **Commit:** `4c54f9d1`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-27 - Fix

- **Commit:** `49d7265a`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-27 - other image for curl

- **Commit:** `8e882117`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-27 - user id

- **Commit:** `845de726`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-27 - proxy user id

- **Commit:** `d17681fa`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-27 - Other user

- **Commit:** `6f530797`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-27 - Update or create

- **Commit:** `022e734e`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-27 - Add user to keys

- **Commit:** `90eb0587`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-26 - Merge pull request #356 from Accenture-NEU/feat/RIAI-1782-higher-envs-Add-Text-Embeddings-3-large

- **Commit:** `ab0e088b`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  Feat/riai 1782 higher envs add text embeddings 3 large -- Added details for uat01,demo01,demo02
  ---
## 2026-05-26 - Update Azure OpenAI secrets to use test environment

- **Commit:** `d2e7f992`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  
  ---
## 2026-05-26 - Update Azure OpenAI secrets for production

- **Commit:** `787dfed8`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  
  ---
## 2026-05-26 - Update Azure OpenAI secret names for performance

- **Commit:** `81d8d1c7`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  from riai/dev/azure-openai to riai/perf/azure-openai
  ---
## 2026-05-26 - Revert "Feat/riai 4887 4888 fix lite llm (#349)"

- **Commit:** `12843a1c`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  This reverts commit 9e07e9f9e725ff05842bd844e0fd52117df99e47.
  
  ---
## 2026-05-25 - for demo02- Update production.tfvars

- **Commit:** `9ea6b6fc`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  
  ---
## 2026-05-25 - for demo01- Add Azure Foundry OpenAI secrets and model configuration

- **Commit:** `da91a987`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  
  ---
## 2026-05-25 - for UAT- Add Azure Foundry OpenAI model secrets and config

- **Commit:** `1fdb7981`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  
  ---
## 2026-05-25 - Merge pull request #353 from Accenture-NEU/feat/RIAI-1782-Add-Text-Embeddings-3-Large

- **Commit:** `d7837bd5`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  Feat/riai 1782 add text embeddings 3 large
  ---
## 2026-05-22 - Feat/riai 4887 4888 fix lite llm (#349)

- **Commit:** `9e07e9f9`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * Add variable for PostgreSQL image tag and update Helm release configuration
  
  * Add PostgreSQL image repository variable and update Helm release configuration
  
  * Add ignore_tags configuration for AWS provider and comment out PostgreSQL image tag variable
  
  * Uncomment PostgreSQL image tag variable in LiteLLM configuration
  
  * Update PostgreSQL image tag description in LiteLLM configuration
  
  * Update PostgreSQL image tag to version 16.2 in LiteLLM configuration
  
  * Update PostgreSQL image tag default to version 16 in LiteLLM configuration
  
  * Update PostgreSQL image tag to version 16.2 in LiteLLM configuration
  
  * Update PostgreSQL image tag default to version 16 in LiteLLM configuration
  ---
## 2026-05-22 - Add api_version to litellm_params in development.tfvars

- **Commit:** `73294c57`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  
  ---
## 2026-05-22 - Add api_version to litellm_params in sandbox.tfvars

- **Commit:** `339b6209`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  
  ---
## 2026-05-22 - Add Azure Foundry OpenAI secrets and model configuration

- **Commit:** `de505929`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  Added Azure Foundry OpenAI API key and endpoint to model secrets. Updated model list with new Azure OpenAI model configuration.
  ---
## 2026-05-22 - New path due to manual pip install

- **Commit:** `54d83ab4`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-22 - Add Azure Foundry OpenAI API key and endpoint

- **Commit:** `4f50ec10`
- **Author:** Pote, Mohit <mohit.pote@accenture.com>
- **Full message:**

  
  ---
## 2026-05-20 - Merge pull request #343 from Accenture-NEU/feat/RIAI-1782-Add-ClaudeOpus47-Gemini31FlashLite-to-DEV-tfvars

- **Commit:** `cb088ae1`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Update model names and add new models in development
  ---
## 2026-05-20 - Update model names in development.tfvars

- **Commit:** `b673e09c`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  1) Switched bedrock-claude-sonnet-4-6 here to bedrock/global.anthropic.claude-sonnet-4-6 
  2) Removed vertex- prefix for Gemini 2.5 Pro (vertex-gemini-2.5-pro) for backward compatibility
  ---
## 2026-05-19 - Use consistent Python interpreter in LiteLLM Dockerfile

- **Commit:** `b1d96fa4`
- **Author:** copilot-swe-agent[bot] <198982749+Copilot@users.noreply.github.com>
- **Full message:**

  Co-authored-by: vladimir-epifanov_accent <214118172+vladimir-epifanov_accent@users.noreply.github.com>
  
  ---
## 2026-05-19 - Update model names and add new models in development

- **Commit:** `9669d04c`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  GCP
  1) renamed gemini-2.5-pro to vertex-gemini-2.5-pro
  2) added vertex-gemini-3.1-flash-lite
  Azure
  3) added azure-claude-opus-4-7
  Bedrock
  4) added bedrock-claude-sonnet-4-6-us
  5) added bedrock-claude-opus-4-7
  6) added bedrock-claude-opus-4-7-us
  ---
## 2026-05-19 - Add pip installation step in Dockerfile

- **Commit:** `261bd713`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Enable pip installation for Python in Dockerfile.
  ---
## 2026-05-19 - Update LiteLLM version and proxy-extras dependency in Dockerfile

- **Commit:** `fd918aaf`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Update LiteLLM version and proxy-extras dependency in Dockerfile
  ---
## 2026-05-18 - Update sandbox.tfvars

- **Commit:** `1b887963`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Correct name is **gemini-3.1-flash-lite** as per https://ai.google.dev/gemini-api/docs/models/gemini-3.1-flash-lite
  ---
## 2026-05-18 - Align sandbox Gemini model entry with PR scope

- **Commit:** `2dae7afa`
- **Author:** copilot-swe-agent[bot] <198982749+Copilot@users.noreply.github.com>
- **Full message:**

  Agent-Logs-Url: https://github.com/Accenture-NEU/312826_Infrastructure/sessions/39f1195b-c80b-4b99-9698-78dc40c226da
  
  Co-authored-by: vladimir-epifanov_accent <214118172+vladimir-epifanov_accent@users.noreply.github.com>
  
  ---
## 2026-05-18 - Potential fix for pull request finding

- **Commit:** `2862b391`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-05-18 - Add new models and Vertex AI credentials to sandbox.tfvars

- **Commit:** `3e03cd8a`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Add Vertex AI configuration parameters for sandbox.
  Add Claude Opus 4.7 (Foundry + Bedrock), Gpt5.5 (Foundry), Gemini 3.1-Flash for sandbox.
  ---
## 2026-05-13 - Remove EnvironmentType from common tags and update AWS provider to ignore this tag across multiple modules (#326)

- **Commit:** `ed6ca915`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  
  ---
## 2026-05-11 - wrong variable

- **Commit:** `9ee1021f`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-11 - skillz

- **Commit:** `5afe1887`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-07 - Update model names in sandbox.tfvars

- **Commit:** `ff9d0de2`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Redo the prefix **bedrock-** for two models to stay consistent with performance/development/production environment variables.
  ---
## 2026-05-07 - Align sandbox tfvars assignment spacing for mantle model

- **Commit:** `32d0db57`
- **Author:** copilot-swe-agent[bot] <198982749+Copilot@users.noreply.github.com>
- **Full message:**

  Agent-Logs-Url: https://github.com/Accenture-NEU/312826_Infrastructure/sessions/8e5a03d2-d493-44db-ad1a-eb248a5adb7b
  
  Co-authored-by: vladimir-epifanov_accent <214118172+vladimir-epifanov_accent@users.noreply.github.com>
  
  ---
## 2026-05-07 - Potential fix for pull request finding

- **Commit:** `f9c65bee`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-05-07 - Update sandbox.tfvars

- **Commit:** `21427558`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  1x Bedrock Runtime model were corrected - from VLM to LLM (LLM is qwen.qwen3-235b-a22b-2507-v1:0)
  
  3x new AWS Bedrock Mantle LLMs were added (openai.gpt-oss-120b, qwen.qwen3-next-80b-a3b-instruct and qwen.qwen3-235b-a22b-2507)
  ---
## 2026-05-06 - Merge pull request #291 from Accenture-NEU/feat/RIAI-1782-Adding-new-Qwen3-vl-235b-a22b-LLM-to-sbx

- **Commit:** `5a88f037`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Added new Bedrock Qwen3 235B and updated model names in sandbox.tfvars
  ---
## 2026-05-06 - ump litellm keys and teams (plus Keycloak missing change)

- **Commit:** `d3c56d4b`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-05 - Added new Bedrock Qwen3 235B and updated model names in sandbox.tfvars

- **Commit:** `fede9c9b`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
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
## 2026-05-04 - update readme

- **Commit:** `e5fd7cd3`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-04 - Potential fix for pull request finding

- **Commit:** `d35086a8`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-05-04 - Upgrade 1.83.7

- **Commit:** `7fcb2fd5`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-29 - Add new model configuration for Bedrock Claude Sonnet 4.6 to development.tfvars

- **Commit:** `6a9e03b7`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Add new model configuration for Bedrock Claude Sonnet 4.6 to development.tfvars
  ---
## 2026-04-29 - Update Claude Sonnet model inference points in sandbox.tfvars

- **Commit:** `72116465`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Updated model inference points for Claude Sonnet versions to use global paths additionally to US-based region (global.anthropic.claude-sonnet-4-5-20250929-v1:0 and us.anthropic.claude-sonnet-4-5-20250929-v1:0 as well as  global.anthropic.claude-sonnet-4-6 and us.anthropic.claude-sonnet-4-6)
  ---
## 2026-04-29 - Add new model configuration for Bedrock Claude Sonnet 4.6

- **Commit:** `923f05ce`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Add new model configuration for Bedrock Claude Sonnet 4.6
  ---
## 2026-04-29 - Update model names to use Azure prefix

- **Commit:** `ba878903`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Rename all Claude Azure-hosted models to distinguish them from bedrock or vertex ones by adding new prefix
  
  claude-sonnet-4-5 => azure-claude-sonnet-4-5
  claude-sonnet-4-6 => azure-claude-sonnet-4-6
  ---
## 2026-04-29 - Update sandbox.tfvars

- **Commit:** `e3f9eaf9`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  All Azure hosted environments to distinguish them from AWS Bedrock or GCP Vertex ones.
   
  claude-opus-4-6 => azure-claude-opus-4-6
  claude-sonnet-4-5 => azure-claude-sonnet-4-5
  claude-sonnet-4-6 => azure-claude-sonnet-4-6
  ---
## 2026-04-29 - Potential fix for pull request finding

- **Commit:** `389da79f`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-04-29 - Add Azure Foundry API key and endpoint to development tfvars

- **Commit:** `dc4dcd11`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  
  ---
## 2026-04-29 - Add Foundry API key and endpoints to sandbox.tfvars

- **Commit:** `e7a377b1`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Add Foundry API key and endpoints to sandbox.tfvars
  ---
## 2026-04-29 - Merge pull request #277 from Accenture-NEU/feat/RIAI-0000-sonnet37-eol

- **Commit:** `971b1eff`
- **Author:** Llamojha, Alvaro <alvaro.llamojha@accenture.com>
- **Full message:**

  feat: RIAI-0000 Replacing Auto Simple mode with haiku 4.5 and removinΓÇª
  ---
## 2026-04-29 - Merge pull request #263 from Accenture-NEU/feat/RIAI-3842-consitency-demos

- **Commit:** `83a0b3c9`
- **Author:** Llamojha, Alvaro <alvaro.llamojha@accenture.com>
- **Full message:**

  feat: re-enable LiteLLM HPA and tune performance env resources
  ---
## 2026-04-29 - feat: RIAI-0000 Replacing Auto Simple mode with haiku 4.5 and removing EOL sonnet 3.7

- **Commit:** `c0a3403e`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-28 - Production change of models region

- **Commit:** `5184ab50`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-27 - feat: re-enable LiteLLM HPA and tune performance env resources

- **Commit:** `f01be68e`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-24 - Merge pull request #259 from Accenture-NEU/feat/RIAI-3842-no-autoscaling

- **Commit:** `410bc9ec`
- **Author:** Llamojha, Alvaro <alvaro.llamojha@accenture.com>
- **Full message:**

  feat: RIAI-3842 Remove Autoscaling Nodes and LiteLLM HPA
  ---
## 2026-04-24 - new seetiing for litellm

- **Commit:** `310c75f9`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-24 - feat: RIAI-3842 Remove Autoscaling Nodes and LiteLLM HPA

- **Commit:** `31c319e5`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-24 - litellm healthcheck path

- **Commit:** `53db9473`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  (cherry picked from commit e4435909458be7bb7b4e14db918f2b77d6e12443)
  
  ---
## 2026-04-22 - Add Vertex AI secrets and model configuration to development.tfvars

- **Commit:** `e465cdaa`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Add copied Vertex AI secrets and model configuration from sandbox.tfvars to development.tfvars
  ---
## 2026-04-22 - Add Vertex AI configuration to performance.tfvars

- **Commit:** `e0386ecf`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Add copied Vertex AI configuration from sandbox.tfvars to performance.tfvars
  ---
## 2026-04-22 - Add Vertex AI configuration to production.tfvars

- **Commit:** `408e472b`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  Adding Vertex AI configuration to production.tfvars by copying from the sandbox.tfvars tested configuration.
  ---
## 2026-04-16 - Merge pull request #228 from Accenture-NEU/feat/RIAI-1517-CleanUp

- **Commit:** `c7bad32a`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  gitlab mcp server
  ---
## 2026-04-16 - gitlab mcp server

- **Commit:** `59ff60e4`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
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
## 2026-04-16 - Merge pull request #224 from Accenture-NEU/feat/RIAI-1517-CleanUp

- **Commit:** `04a44e15`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Missing server
  ---
## 2026-04-16 - Update aws/litellm/tfvars/development.tfvars

- **Commit:** `17fa6750`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-04-16 - Update aws/litellm/tfvars/sandbox.tfvars

- **Commit:** `8e90da32`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-04-16 - Missing server

- **Commit:** `327ba722`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - Merge pull request #222 from Accenture-NEU/feat/RIAI-1517-CleanUp

- **Commit:** `3d6728fc`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Pinkfish
  ---
## 2026-04-15 - dev variables

- **Commit:** `6501f9f3`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - More servers

- **Commit:** `9ba5e659`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - hardcoded

- **Commit:** `16a61783`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - Inconsistency

- **Commit:** `25728baf`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - pinkfish

- **Commit:** `52eacbb0`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - scope

- **Commit:** `3aaf6176`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - org

- **Commit:** `5a2345b7`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - quotes

- **Commit:** `9d015136`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - Testing

- **Commit:** `cf0c916b`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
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
## 2026-04-15 - another fix

- **Commit:** `49c78ec5`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - incosistent path

- **Commit:** `941bf6c6`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - alias

- **Commit:** `625e0c00`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - auth

- **Commit:** `e4943cb3`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - quotes

- **Commit:** `300955db`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - Merge branch 'dev' into feat/RIAI-1517-CleanUp

- **Commit:** `851f7c87`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - pinkfish

- **Commit:** `b97d6a2c`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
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
## 2026-04-14 - pinkfish automation

- **Commit:** `d9a78f06`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-14 - auth missing

- **Commit:** `b8ad2e94`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-14 - Pinkfish

- **Commit:** `be36255a`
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
## 2026-04-13 - auto settings

- **Commit:** `082e7754`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-13 - Validation

- **Commit:** `93560ca8`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-13 - Reverting

- **Commit:** `98ff02dc`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-13 - types

- **Commit:** `91a55002`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-13 - quotes

- **Commit:** `eb0ec968`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-13 - Merge branch 'dev' into feat/RIAI-1517-CleanUp

- **Commit:** `6db9bcc5`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-13 - Pin version

- **Commit:** `cd75b9d8`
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
## 2026-04-07 - Update aws/litellm/docker/README.md

- **Commit:** `62db8332`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-04-07 - comments

- **Commit:** `05a439c5`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-07 - comment

- **Commit:** `82e1e55a`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-07 - skills

- **Commit:** `5b8bfdcd`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-07 - fetch

- **Commit:** `5cf39af6`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-07 - Tavily

- **Commit:** `f46fc4ba`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-07 - transport

- **Commit:** `a047dd68`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-07 - syntax

- **Commit:** `a38080f5`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-07 - testing more

- **Commit:** `d48da69c`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-07 - testing

- **Commit:** `28cbdb3c`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-07 - fix

- **Commit:** `72341d95`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-07 - mcp server

- **Commit:** `ba14484d`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-07 - trigger

- **Commit:** `52780e73`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-07 - database

- **Commit:** `cd3a17a0`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-07 - Build image

- **Commit:** `fa0d87cb`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-27 - sandbox setup

- **Commit:** `8dac2db1`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-26 - misisng

- **Commit:** `672c8f46`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-26 - Remove limits

- **Commit:** `21e6f356`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-26 - Adjustments

- **Commit:** `af551314`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-26 - Add teams keys

- **Commit:** `744c4391`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-24 - Feat/riai 2479 demo config 01 (#150)

- **Commit:** `88795fff`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * remove demo01 production environment configuration
  
  * update environment type to production in development configuration
  
  * update environment type from production to development in configuration
  ---
## 2026-03-20 - Standard for key preffixing (#142)

- **Commit:** `998a3710`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-19 - Potential fix for pull request finding

- **Commit:** `6346d565`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-03-19 - Sandbox teams

- **Commit:** `8aefa66d`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-19 - Adding teams and keys

- **Commit:** `6fe8f12e`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-18 - Update model name for Claude Opus to claude-opus-4-6-sbx in sandbox.tfvars

- **Commit:** `07c40258`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  
  ---
## 2026-03-18 - Add ClaudeOpus46 model configuration and secrets

- **Commit:** `b9796fcb`
- **Author:** Epifanov, Vladimir <vladimir.epifanov@accenture.com>
- **Full message:**

  
  ---
## 2026-03-18 - align models with sandbox

- **Commit:** `4ea1e556`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-18 - API versions

- **Commit:** `43b55f23`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-18 - New models

- **Commit:** `0ab233c3`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-17 - fix

- **Commit:** `2d75bdf0`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-17 - new models

- **Commit:** `ba7cb735`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-17 - Merge branch 'dev' into feat/RIAI-1517-CleanUp

- **Commit:** `9dffdd07`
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
## 2026-03-17 - fix

- **Commit:** `371d73d7`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-17 - adding opus 4.6

- **Commit:** `b3cdff3a`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-17 - keys

- **Commit:** `ae98a851`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-17 - models

- **Commit:** `21123cf9`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-16 - Bad request

- **Commit:** `72e701fd`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-16 - Merge branch 'feat/RIAI-1517-CleanUp' of https://github.com/Accenture-NEU/312826_Infrastructure into feat/RIAI-1517-CleanUp

- **Commit:** `24caea18`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-16 - Fix

- **Commit:** `3ffd9ebc`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-16 - Potential fix for pull request finding

- **Commit:** `6f928d68`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-03-16 - Potential fix for pull request finding

- **Commit:** `c45c78e0`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-03-16 - Potential fix for pull request finding

- **Commit:** `745cd280`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-03-16 - Potential fix for pull request finding

- **Commit:** `85ce46ed`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-03-16 - Automation of models

- **Commit:** `73c7b97a`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-12 - Adjustments on ssm parameters

- **Commit:** `db246dc3`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-12 - Merge pull request #113 from Accenture-NEU/feat/RIAI-1517-CleanUp

- **Commit:** `40eab93d`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Enable custom LiteLLM
  ---
## 2026-03-12 - Update aws/litellm/locals.tf

- **Commit:** `884f3fce`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-03-12 - alb

- **Commit:** `6673860c`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-12 - quotes

- **Commit:** `f0554cff`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-12 - logs and db store

- **Commit:** `82902c7a`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - let's try one more time

- **Commit:** `7b063da9`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - SERVER_ROOT_PATH

- **Commit:** `0347a0d3`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - more

- **Commit:** `b7ec4692`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - variables for development

- **Commit:** `f4b3ea3a`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - typo

- **Commit:** `d579c05b`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - more image comments

- **Commit:** `92e0c0f4`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - no image

- **Commit:** `30602fc8`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - no image

- **Commit:** `9db9aa6d`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - ingress

- **Commit:** `b623a10e`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - 401 in health check endpoint

- **Commit:** `40831b0a`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - ignore changes

- **Commit:** `a7513f81`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - root

- **Commit:** `c90b77cd`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - more memory!!!

- **Commit:** `0c294470`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - enable alb

- **Commit:** `4006d5e6`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - missing regiopn

- **Commit:** `81d37dca`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - error

- **Commit:** `13ed9f52`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - embedded

- **Commit:** `f5823444`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - database

- **Commit:** `9dcc7bee`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - Enable ALB access

- **Commit:** `a181e11b`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - UI users

- **Commit:** `f82684ea`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-11 - Initial

- **Commit:** `a9402ee7`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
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
## 2026-03-04 - Feat/riai 1137 litellm3 (#88)

- **Commit:** `01ae2b61`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * feat: Add LiteLLM deployment option to orchestration workflow
  
  * feat: Add LiteLLM service configuration variables for service type, port, and annotations
  
  * feat: Add LiteLLM environment configuration files for various deployment scenarios
  
  * feat: Update Helm release configuration to disable wait for deployment and improve Redis URL handling
  
  * chore: Update LiteLLM outputs for devops17 [skip ci]
  
  * feat: Disable built-in PostgreSQL in LiteLLM Helm release configuration
  
  * feat: Update LiteLLM image repository and enhance resource configuration for sandbox environment
  
  * feat: Enhance LiteLLM image configuration and disable built-in PostgreSQL installation
  
  * chore: Update LiteLLM outputs for devops17 [skip ci]
  
  * feat: Add litellm_wait_for_deployment variable and update Helm release configuration for deployment wait handling
  
  * chore: Update LiteLLM outputs for devops17 [skip ci]
  
  * feat: Introduce configurable image pull policy and update Redis URL handling in SSM inputs
  
  * refactor: Remove unnecessary closing brace from Redis URL SSM parameter and clean up image pull policy variable definition
  
  * chore: Update LiteLLM outputs for devops17 [skip ci]
  
  ---------
  
  Co-authored-by: github-actions[bot] <github-actions[bot]@users.noreply.github.com>
  ---
## 2026-03-03 - feat: Add LiteLLM Proxy Terraform module for AWS EKS deployment (#87)

- **Commit:** `0b5a88d7`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * feat: Add LiteLLM Proxy Terraform module for AWS EKS deployment
  
  - Created .gitignore file to exclude Terraform and IDE-related files.
  - Added README.md with module overview, features, usage examples, and API usage instructions.
  - Implemented core Terraform configuration in litellm-core.tf for deploying LiteLLM on EKS.
  - Defined local variables in locals.tf for common configurations and resource tagging.
  - Set up main.tf for provider configurations and EKS cluster authentication.
  - Added outputs.tf to expose relevant deployment information.
  - Created ssm-inputs.tf for SSM parameter lookups and ssm-outputs.tf for storing parameters.
  - Provided example variable configurations in terraform.tfvars.example.
  - Defined variables in variables.tf for flexible module configuration.
  - Specified version constraints in versions.tf for Terraform and OpenTofu.
  
  * feat: Update LiteLLM deployment to use Helm chart and enhance configuration options
  
  * feat: Refactor LiteLLM configuration and SSM parameters for improved consistency and clarity
  
  * Update aws/litellm/ssm-outputs.tf
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  
  * Update aws/litellm/README.md
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  
  ---------
  
  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
