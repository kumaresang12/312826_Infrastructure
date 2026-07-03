# Changelog - products

> Auto-generated from git history on 2026-07-03 08:43:26
> 
> Total commits: 161 (showing last 100)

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
## 2026-07-01 -   feat(products): add marketplace S3 bucket + CloudFront CDN module and IAM permissions

- **Commit:** `06214c51`
- **Author:** test <test@test.com>
- **Full message:**

    - Add marketplace-s3.tf: S3 bucket (riai-mkp-<env>) with versioning, AES256 encryption, public access block
    - Add marketplace-cdn.tf: CloudFront distribution with OAC, signed URL key pair, origin/response policies, CORS derived from environment_base_url
    - Add cloudfront-access inline policy to iam-bootstrap for github-actions-deploy role
    - Enable cloudfront_access in IAM bootstrap workflow
    - Remove unused marketplace_cdn_cors_origins variable (auto-derived from environment_base_url)
  
  ---
## 2026-07-01 - Merge branch 'feat/RIAI-7428-update-iac-for-reverse-eng' of https://github.com/Accenture-NEU/312826_Infrastructure into feat/RIAI-7428-update-iac-for-reverse-eng

- **Commit:** `d2f9c4ad`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-07-01 - Remove ih-agents resources

- **Commit:** `67a8bfdc`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-07-01 - Merge branch 'dev' into feat/RIAI-7428-update-iac-for-reverse-eng

- **Commit:** `b40b480b`
- **Author:** Llamojha, Alvaro <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-06-30 - Add marketplace S3 and CDN

- **Commit:** `4ca09423`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-06-30 - Merge pull request #438 from Accenture-NEU/feat/RIAI-5043-Aurora-CustomDB-Creation

- **Commit:** `77a89404`
- **Author:** Chandrasekaran, Senthil <senthil.chandrasekar@accenture.com>
- **Full message:**

  Feat/riai 5043 aurora custom db creation
  ---
## 2026-06-30 - Updated base.tfvars

- **Commit:** `9a508a9a`
- **Author:** Senthil Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-29 - Potential fix for pull request finding

- **Commit:** `e3a5f48b`
- **Author:** Chandrasekaran, Senthil <senthil.chandrasekar@accenture.com>
- **Full message:**

  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-06-29 - Update the declaration of ids

- **Commit:** `be8ea58e`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-29 - [RIAI-7892] update: Add Construct Web to Construct Backend

- **Commit:** `2c9891cd`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-25 - Restore

- **Commit:** `a2dc2829`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-06-25 - removed unnecesary feature flags

- **Commit:** `6caf4adb`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-06-24 - [RIAI-7661] update: Update Marketplace to Integration Hub

- **Commit:** `1ddf413c`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-23 - [RIAI-7642] update: Add Marketplace to Integration Hub

- **Commit:** `0c83352c`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-22 - Fix PR comments

- **Commit:** `ba63ee99`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-06-22 -   feat(products): add IRSA for ih-agent code-analyser and marketplace

- **Commit:** `caf16410`
- **Author:** test <test@test.com>
- **Full message:**

    - Add S3 bucket + IRSA role for code-analyser (ih-agent:ih-agent-s3)
    - Add KMS key + IRSA role for marketplace (marketplace:secretstoremcp-sa)
    - Marketplace policy scoped to riaimkp//* secrets path
    - Both gated behind feature flags (enable_ih_agent_s3, enable_marketplace_irsa)
  
  ---
## 2026-06-22 - removing /products/tools related files

- **Commit:** `34ea5c02`
- **Author:** Senthil Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-19 - Merge branch 'dev' of https://github.com/Accenture-NEU/312826_Infrastructure into feat/RIAI-5043-Aurora-CustomDB-Creation

- **Commit:** `6e195ba0`
- **Author:** Senthil Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-19 - New module tools added and fixed reviewer comments

- **Commit:** `1e6ebaca`
- **Author:** Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-17 - Potential fix for pull request finding

- **Commit:** `7c78804a`
- **Author:** Chandrasekaran, Senthil <senthil.chandrasekar@accenture.com>
- **Full message:**

  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-06-17 - Potential fix for pull request finding

- **Commit:** `87b96ba5`
- **Author:** Chandrasekaran, Senthil <senthil.chandrasekar@accenture.com>
- **Full message:**

  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-06-16 - module namespace updated

- **Commit:** `7ee59e58`
- **Author:** Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-16 - updated sandboxtfvars

- **Commit:** `0692f1e7`
- **Author:** Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-16 - [RIAI-7650] update: Add Control tower backend to Canvas backend core as an audience

- **Commit:** `5bff20d4`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-16 - Canvas urls fix applied

- **Commit:** `26ceef34`
- **Author:** Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-16 - canvas urls fixed

- **Commit:** `a4a39798`
- **Author:** Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-16 - fixing the variable names

- **Commit:** `ea617fb8`
- **Author:** Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-16 - Fixes in variables.tf and integrationhub_db.tf

- **Commit:** `afdc39fd`
- **Author:** Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-15 - Fixes done

- **Commit:** `f0c001d7`
- **Author:** Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-15 - Fixes applied

- **Commit:** `affbb560`
- **Author:** Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-15 - modified the provider details in version.tf

- **Commit:** `9a8f9122`
- **Author:** Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-15 - new db modules added

- **Commit:** `1935fd8b`
- **Author:** Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-14 - outputs.tf modified

- **Commit:** `3533ceb1`
- **Author:** Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-14 - ssm parameter path change

- **Commit:** `240a9d21`
- **Author:** Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-14 - added ssm parameters for db credentials

- **Commit:** `1a6c266c`
- **Author:** Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-14 - namespace changes

- **Commit:** `d9ff2e94`
- **Author:** Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-14 - Commented the namespace creation

- **Commit:** `3df5f773`
- **Author:** Chandrasekaran, Senthil <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-14 - DB files updated

- **Commit:** `abae4059`
- **Author:** Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-14 - Aurora database correction

- **Commit:** `30da718d`
- **Author:** Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-14 - Aurora database tf file corrected

- **Commit:** `8cacc695`
- **Author:** Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-14 - Added Module specific Aurora Database

- **Commit:** `577a8369`
- **Author:** Chandrasekaran <senthil.chandrasekar@accenture.com>
- **Full message:**

  
  ---
## 2026-06-12 - error updating old environamnts without ump

- **Commit:** `e238f72e`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-06-12 - [RIAI-6330] update: Update the UMP Environment

- **Commit:** `2c92c18b`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-09 - Merge branch 'dev' into feat/RIAI-9999-fwd-enginnering-applications

- **Commit:** `3a5d5fb5`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  # Conflicts:
  #	aws/iam-bootstrap/main.tf
  #	aws/products/modules/integration-hub/ih-agents.tf
  
  ---
## 2026-06-09 - secrets policy

- **Commit:** `6d906e05`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-06-05 - rename also here

- **Commit:** `5e63d7bd`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-06-05 - renamed namespace

- **Commit:** `ce7587a8`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-06-04 - New ECS clusters for Codegen Apps and IH Agents (#320)

- **Commit:** `8cc7454c`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  * Initial version for review
  
  * Combine policy
  
  * Interpolation
  
  * certificate
  
  * Invalid chars
  
  * AD group name change
  
  * ALB sec fixes
  
  * Added the environment pattern for sbeng
  
  * IH agents cluster
  
  * remove not needed output
  
  * missing variable
  
  * missing variable in apply and destroy
  
  * more role
  
  * missing coma
  
  * headers
  
  * access logs
  
  * waf
  
  * escaping
  
  ---------
  
  Co-authored-by: Pranat Chachere <pranat.s.chachere@accenture.com>
  ---
## 2026-06-04 - escaping

- **Commit:** `96e87eab`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-06-04 - waf

- **Commit:** `cc38f6c2`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-06-04 - access logs

- **Commit:** `ad556b19`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-06-04 - headers

- **Commit:** `2c3bd7c4`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-06-04 - Merge branch 'dev' into feat/RIAI-9999-fwd-enginnering-applications

- **Commit:** `f6b529ea`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-06-03 - Merge pull request #378 from Accenture-NEU/feat/RIAI-5108-Add-Client-Construct

- **Commit:** `b5303a18`
- **Author:** Poquiz, Jhem A. <john.mark.a.poquiz@accenture.com>
- **Full message:**

  [RIAI-5108] update: Update the declaration of redirect uris
  ---
## 2026-06-03 - [RIAI-5108] update: Update the declaration of redirect uris

- **Commit:** `a338acb4`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-03 - Merge pull request #372 from Accenture-NEU/feat/RIAI-5560-Add-UMP-to-Canvas

- **Commit:** `742acd32`
- **Author:** Poquiz, Jhem A. <john.mark.a.poquiz@accenture.com>
- **Full message:**

  [RIAI-5560] update: Update the declaration of client
  ---
## 2026-06-03 - Merge pull request #370 from Accenture-NEU/feat/RIAI-5108-Add-Client-Construct

- **Commit:** `ba1dec1d`
- **Author:** Poquiz, Jhem A. <john.mark.a.poquiz@accenture.com>
- **Full message:**

  [RIAI-5108] Update: Add missing configuration
  ---
## 2026-06-03 - [RIAI-5560] update: Update the declaration of client

- **Commit:** `8b3b60f3`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-02 - Update the additional configuration

- **Commit:** `5d5d9e32`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-01 - Added the canvas client role to group mappers

- **Commit:** `151b2e6b`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-01 - Update the wrong declaration in mappers

- **Commit:** `d614b5c1`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-01 - [RIAI-5560] update: Add UMP to Canvas client

- **Commit:** `9ceb1019`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-01 - Update the plan error

- **Commit:** `b3c59f33`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-01 - Update the whole setup

- **Commit:** `ebe74a0f`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-06-01 - Update the optional scope declaration

- **Commit:** `7d37a9a2`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-05-29 - Update the default and optional scoper

- **Commit:** `ec3022cb`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-05-29 - Remove the optional address

- **Commit:** `eb61987a`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-05-29 - Add the missing scopes

- **Commit:** `57b85c43`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-05-29 - [RIAI-5108] update: Add EM as audience to IH

- **Commit:** `8b2ed891`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-05-29 - missing variable in apply and destroy

- **Commit:** `1619f5ca`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-29 - missing variable

- **Commit:** `737b7d11`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-29 - remove not needed output

- **Commit:** `7b640b6d`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-29 - Merge branch 'dev' into feat/RIAI-9999-fwd-enginnering-applications

- **Commit:** `d3a87180`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-26 - [RIAI-5108] update: Add Keycloak Client Construct

- **Commit:** `5a39153f`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-05-22 - IH agents cluster

- **Commit:** `582b8ca7`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-19 - Merge pull request #337 from Accenture-NEU/feat/RIAI-9999-UMP

- **Commit:** `0a796552`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  AD group name change
  ---
## 2026-05-19 - Merge branch 'feat/RIAI-9999-roles' into feat/RIAI-9999-fwd-enginnering-applications

- **Commit:** `b37d7787`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-19 - New role for IH

- **Commit:** `d21e63a6`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-18 - ALB sec fixes

- **Commit:** `a20c5a4a`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-13 - Remove EnvironmentType from common tags and update AWS provider to ignore this tag across multiple modules (#326)

- **Commit:** `ed6ca915`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  
  ---
## 2026-05-13 - fix(canvas-ide): align IRSA trust policy with actual cluster state and add SSL bucket policy

- **Commit:** `4d243c82`
- **Author:** test <test@test.com>
- **Full message:**

    - Update namespace from canvas-ide to canvas (canvas-ide ns doesn't exist)
    - Update service account from canvas-ide-backend to canvas-asl
    - Add S3 bucket policy enforcing TLS-only access (was manually applied)
  
  ---
## 2026-05-13 - AD group name change

- **Commit:** `4175a5fb`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  (cherry picked from commit 098a78827e3346aa17caa7d45e2a19ecc78eccc8)
  
  ---
## 2026-05-13 - AD group name change

- **Commit:** `098a7882`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-13 - Invalid chars

- **Commit:** `18db04bd`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-13 - Interpolation

- **Commit:** `0fcf6a0b`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-12 - Initial version for review

- **Commit:** `b4633b2d`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-07 - Clean up implementation

- **Commit:** `3ae43ef4`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-07 - add canvas-ide product module with S3 bucket, IRSA, and workflow integration

- **Commit:** `fed1eaae`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-07 - feat: add canvas-ide submodule with S3 bucket and IRSA for VSCode uploads

- **Commit:** `93667f5f`
- **Author:** test <test@test.com>
- **Full message:**

    - New product module: aws/products/modules/canvas-ide/
    - S3 bucket (riai-{env}-vscode-uploads) with AES256 encryption,
      versioning, lifecycle rules, and public access block
    - IRSA role scoped to canvas-ide namespace/service account
    - IAM policy granting PutObject, GetObject, ListBucket
    - SSM parameters for downstream consumption
    - Feature flag: enable_canvas_ide in products module
  
  ---
## 2026-05-06 - Fix for cyclic dependency

- **Commit:** `87bb167f`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-05 - Merge pull request #287 from Accenture-NEU/feat/RIAI-9999-UMP

- **Commit:** `dac607b4`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Feat/riai 9999 ump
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
## 2026-05-04 - ump keycloak

- **Commit:** `129691b2`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-04 - Missing quote

- **Commit:** `9fdfd82e`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-04 - Morfe permissions

- **Commit:** `eeea1316`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-04 - Merge pull request #268 from Accenture-NEU/feat/RIAI-3924-Update-Canvas-Service-Role

- **Commit:** `1953da17`
- **Author:** Poquiz, Jhem A. <john.mark.a.poquiz@accenture.com>
- **Full message:**

  [RIAI-3924] update: Update Canvas Backend Service Role
  ---
## 2026-04-30 - Potential fix for pull request finding

- **Commit:** `1ce46a21`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-04-30 - more permissions for canvas role (and remove empty files)

- **Commit:** `820f672f`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-04-29 - typo

- **Commit:** `ca989564`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
