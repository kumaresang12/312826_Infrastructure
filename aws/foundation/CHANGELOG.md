# Changelog - foundation

> Auto-generated from git history on 2026-07-03 08:43:21
> 
> Total commits: 164 (showing last 100)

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
## 2026-06-16 - Merge pull request #401 from Accenture-NEU/feat/RIAI-1782-dt-application-mode

- **Commit:** `cfe5cee1`
- **Author:** Llamojha, Alvaro <alvaro.llamojha@accenture.com>
- **Full message:**

  feat(dynatrace): migrate DynKube to applicationMonitoring mode
  ---
## 2026-06-15 - feat: extract Dynatrace into standalone aws/dynatrace product

- **Commit:** `dbc4beeb`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

    Move all Dynatrace resources (operator, DynKube, RUM listener rules,
    S3 log forwarder) from aws/foundation into a new aws/dynatrace product
    with dependency on foundation via SSM parameters.
  
    - Create aws/dynatrace/ with full product structure
    - Add ALB logs bucket SSM outputs to foundation
    - Remove dynatrace module, variables, outputs from foundation
    - Keep S3 EventBridge notification in foundation (bucket concern)
    - Add deployment workflow (ot_dynatrace_aws_deployment.yml)
    - Add state migration script (scripts/migrate-dynatrace-state.sh)
    - Restore mirror workflow (util_mirror_dt_s3_forwarder.yml)
  
  ---
## 2026-06-15 - Merge pull request #371 from Accenture-NEU/feat/riai-5768-resize-performance

- **Commit:** `0ac2df3e`
- **Author:** Sunilrao Chachere, Pranat <pranat.s.chachere@accenture.com>
- **Full message:**

  Reduce resource allocations for performance testing
  ---
## 2026-06-11 - Fix comments from pr

- **Commit:** `428f3dd6`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-06-11 - Add hostgroup for environment name

- **Commit:** `8c003efc`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-06-11 - Merge branch 'dev' into feat/RIAI-0000-ISD-bumb-08062026

- **Commit:** `a2314705`
- **Author:** Llamojha, Alvaro <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-06-10 - enable dt in sandbox

- **Commit:** `e3f67914`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-14 - feat(dynatrace): migrate DynKube to applicationMonitoring mode

- **Commit:** `23a521af`
- **Author:** test <test@test.com>
- **Full message:**

    - Switch from cloudNativeFullStack to applicationMonitoring oneAgent
    - Add telemetry ingest (OTLP, Jaeger, StatsD, Zipkin) configuration
    - Add OTel collector and log monitoring image pinning
    - Add ActiveGate replicas configuration
    - Remove skipCertCheck, oneAgent tolerations, metadataEnrichment
    - Fix S3 log forwarder 404 by stripping /api suffix from env URL
    - Set ActiveGate resources for performance and production tfvars
  
  ---
## 2026-06-09 - Feat/riai 5054 5287 adobe01 (#364)

- **Commit:** `dc86bb36`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * Add Adobe environment pattern to locals in IAM Bootstrap module
  
  * Add Adobe to the list of account types in IAM Bootstrap workflow
  
  * Add Adobe account type to IAM Bootstrap variable validation
  
  * Add Adobe account ID to setup-artifact-registry workflow
  
  * Refactor DynKube namespace labeling to use null_resource for dependency management
  
  * Enhance Dynatrace namespace labeling with dynamic exclusion handling and improved logging
  
  * avoid breaking Raul changes
  
  * Adobe account
  
  * Update main.tf
  
  ---------
  
  Co-authored-by: eloydomingo <eloy.domingo@accenture.com>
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
## 2026-06-03 - Update aws/foundation/tfvars/performance.tfvars

- **Commit:** `d129a0de`
- **Author:** Sunilrao Chachere, Pranat <pranat.s.chachere@accenture.com>
- **Full message:**

  Co-authored-by: Llamojha, Alvaro <alvaro.llamojha@accenture.com>
  ---
## 2026-06-03 - Merge pull request #327 from Accenture-NEU/feat/RIAI-0000-PVC-for-milvus

- **Commit:** `39a13124`
- **Author:** Llamojha, Alvaro <alvaro.llamojha@accenture.com>
- **Full message:**

  feat: RIAI-0000 Milvus dedicated Node Group and Mmap config
  ---
## 2026-06-02 - Reduce EKS node group size in performance.tfvars

- **Commit:** `2bdadb4b`
- **Author:** Pranat Chachere <pranat.s.chachere@accenture.com>
- **Full message:**

  Lowered desired and minimum node counts from 11 to 6, and maximum node count from 11 to 10 to optimize resource usage in the performance environment.
  
  ---
## 2026-06-01 - Revert changes for dynakube application mode

- **Commit:** `a77dfbad`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-25 - Merge branch 'dev' of https://github.com/Accenture-NEU/312826_Infrastructure into feat/RIAI-0000-PVC-for-milvus

- **Commit:** `3dc8d76a`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-22 - Merge branch 'dev' into feat/RIAI-3842-dt-enable-development

- **Commit:** `4e08dc0f`
- **Author:** Llamojha, Alvaro <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-05-22 - Update nginx version bump

- **Commit:** `62504809`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-05-22 - Merge pull request #347 from Accenture-NEU/feat/RIAI-0000-ISD-container-bump-21052026

- **Commit:** `cdb578ef`
- **Author:** Llamojha, Alvaro <alvaro.llamojha@accenture.com>
- **Full message:**

  feat: RIAI-0000 ISD Opa and nginx version bump
  ---
## 2026-05-22 - Merge pull request #348 from Accenture-NEU/feat/RIAI-9999-ContentPolicy

- **Commit:** `a07e3c1d`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  youtube framing
  ---
## 2026-05-22 - youtube framing

- **Commit:** `69617454`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-21 - feat: RIAI-0000 ISD Opa and nginx version bump

- **Commit:** `baedc349`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-05-19 - Dedicated node group in aws/milvus

- **Commit:** `f3ae1b82`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-19 - feat: RIAI-3842 Enable DT in Development

- **Commit:** `60061923`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-19 - Remove DT from sandbox after tests

- **Commit:** `796e95cf`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-19 - Remove dynatrace from sandbox

- **Commit:** `0e676400`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-19 - Update webhook injection for exclude only

- **Commit:** `6e5fc3ae`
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
## 2026-05-18 - Fix api replacement regex

- **Commit:** `75112e5b`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-18 - Test dynatrace part 2

- **Commit:** `db0b1fd9`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-18 - fix(dynatrace): pin OTel collector image, fix collector toggle logic, normalize API URL

- **Commit:** `0d56bf0a`
- **Author:** test <test@test.com>
- **Full message:**

    - Pin dynatrace-otel-collector image to 0.48.0 instead of mutable latest tag
    - Gate telemetryIngest on enableOtelCollector so disabling the flag actually
      removes the collector deployment
    - Use regexreplace to strip /api with optional trailing slash in log forwarder
    - Update comment to reflect single DynKube resource (not split CRs)
  
  ---
## 2026-05-14 - feat(dynatrace): migrate DynKube to applicationMonitoring mode

- **Commit:** `1d675b01`
- **Author:** test <test@test.com>
- **Full message:**

    - Switch from cloudNativeFullStack to applicationMonitoring oneAgent
    - Add telemetry ingest (OTLP, Jaeger, StatsD, Zipkin) configuration
    - Add OTel collector and log monitoring image pinning
    - Add ActiveGate replicas configuration
    - Remove skipCertCheck, oneAgent tolerations, metadataEnrichment
    - Fix S3 log forwarder 404 by stripping /api suffix from env URL
    - Set ActiveGate resources for performance and production tfvars
  
  ---
## 2026-05-13 - Remove EnvironmentType from common tags and update AWS provider to ignore this tag across multiple modules (#326)

- **Commit:** `ed6ca915`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  
  ---
## 2026-05-13 - Added policy to allow frames

- **Commit:** `42edb90b`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-05-11 - Remove unused data

- **Commit:** `3a025ad2`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-11 - Addressing comments from pr

- **Commit:** `36d285c1`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-11 - fix(iam-bootstrap): consolidate IAM policies to stay within AWS quotas and fix DT Lambda ECR/KMS permissions

- **Commit:** `40f55f1c`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-05-07 - Merge pull request #296 from Accenture-NEU/feat/RIAI-3842-enable-s3-log-forwarding-dynatrace

- **Commit:** `2da7bcf1`
- **Author:** Llamojha, Alvaro <alvaro.llamojha@accenture.com>
- **Full message:**

  feat: RIAI-3842 add Dynatrace S3 log forwarder for ALB access logs 
  ---
## 2026-05-07 - Apply suggestions from code review

- **Commit:** `9d9665af`
- **Author:** Valenzuela, Sofia L. M. <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-05-07 - Update aws/foundation/tfvars/base.tfvars - change amazon-cloudwatch-observability value into v4.10.3-eksbuild.1

- **Commit:** `0026085a`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-06 - fix: address review findings in s3-log-forwarder

- **Commit:** `eaf0b30b`
- **Author:** test <test@test.com>
- **Full message:**

    - Add id-token:write permission to mirror workflow (OIDC auth)
    - Guard module count on alb_enable && alb_enable_access_logs
    - Remove unused alb_logs_prefix variable and passthrough
  
  ---
## 2026-05-06 - feat: RIAI-3842 add Dynatrace S3 log forwarder for ALB access logs

- **Commit:** `ec5c95de`
- **Author:** test <test@test.com>
- **Full message:**

    - Add s3-log-forwarder submodule under modules/dynatrace/
      (Lambda, SQS, EventBridge, IAM, SSM)
    - Enable EventBridge notifications on ALB logs S3 bucket
    - Reuse existing DYNATRACE_DATA_INGEST_TOKEN (logs.ingest scope)
    - Derive ECR image URI from account/region, tag as variable
    - Enable in production and performance tfvars
    - Add utility workflow to mirror forwarder image to private ECR
  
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
## 2026-04-29 - Merge remote-tracking branch 'origin/dev' into feat/RIAI-2829-sofiaOTEL

- **Commit:** `4412dc30`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-29 - Merge pull request #263 from Accenture-NEU/feat/RIAI-3842-consitency-demos

- **Commit:** `83a0b3c9`
- **Author:** Llamojha, Alvaro <alvaro.llamojha@accenture.com>
- **Full message:**

  feat: re-enable LiteLLM HPA and tune performance env resources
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
## 2026-04-27 - Update aws/foundation/tfvars/sandbox.tfvars, and aws/foundation/tfvars/sandbox.tfvars - add eks_enable_cloudwatch_observability = true

- **Commit:** `c8465484`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-27 - Merge remote-tracking branch 'origin/dev' into feat/RIAI-2829-sofiaOTEL

- **Commit:** `86ace608`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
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
## 2026-04-24 - Merge pull request #254 from Accenture-NEU/feat/RIAI-3842-dynatrace-js-alb-rule

- **Commit:** `49acab5b`
- **Author:** Llamojha, Alvaro <alvaro.llamojha@accenture.com>
- **Full message:**

  feat: RIAI-3842 add Dynatrace RUM ALB routing rules and fix CSP for jΓÇª
  ---
## 2026-04-24 - Merge pull request #248 from Accenture-NEU/feat/RIAI-3842-cloudwatch-addon-fix

- **Commit:** `12d3963e`
- **Author:** Llamojha, Alvaro <alvaro.llamojha@accenture.com>
- **Full message:**

  feat: RIAI-3842 move CloudWatch Observability toggle from pipeline toΓÇª
  ---
## 2026-04-24 - feat: RIAI-3842 Remove Autoscaling Nodes and LiteLLM HPA

- **Commit:** `31c319e5`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-23 - Redo the transform alb to rewrite

- **Commit:** `7fc7eb7a`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-23 - Disable autoscaler by default

- **Commit:** `74a41c1f`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-23 - feat: RIAI-3842 add Dynatrace RUM ALB routing rules and fix CSP for js-cdn/fonts

- **Commit:** `9d3aaad3`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-22 - feat: RIAI-3842 Enable phase 2 for dynatrace deployment for perf and prod

- **Commit:** `3684b96b`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-22 - feat: RIAI-3842 move CloudWatch Observability toggle from pipeline to tfvars

- **Commit:** `29aaa9f1`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-22 - disable dynatrace for sandbox

- **Commit:** `4d7bd8f6`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-22 - enable_dynakube true for phase 2 sandbox

- **Commit:** `cb9a4b8f`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-22 - fix: RIAI-3842 bump dynatrace operator to 1.8.1 for v1beta6 CRD support

- **Commit:** `9282a7d5`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-22 - enable dynakube in sandbox

- **Commit:** `bb38fbb6`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-22 - fix: RIAI-3842 two-phase Dynatrace deployment and cleanup unused variables

- **Commit:** `4bd91860`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-22 - fix: bump cluster-autoscaler chart to 9.53.0 to resolve volumeattachments RBAC error

- **Commit:** `78120ff0`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-22 - Do 2-phase deployment

- **Commit:** `c51d4b79`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-22 - Add time_sleep for CRD registration before DynKube CR install

- **Commit:** `79e448b3`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-22 - replace kubernetes_manifest with local helm chart for DynKube CR

- **Commit:** `af4a7ce4`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-22 - Update docs and pr failed job fix

- **Commit:** `94a1c74b`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-22 - Add dynkube in foundational pipeline

- **Commit:** `26bc35be`
- **Author:** test <test@test.com>
- **Full message:**

  
  ---
## 2026-04-21 - Merge remote-tracking branch 'origin/dev' into feat/RIAI-2829-sofiaOTEL

- **Commit:** `c54285b4`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-20 - Merge pull request #230 from Accenture-NEU/feat/RIAI-3592-WAF-Implementation

- **Commit:** `e747d6e0`
- **Author:** Llamojha, Alvaro <alvaro.llamojha@accenture.com>
- **Full message:**

  Adds an optional AWS WAFv2 Web ACL to the ALB, configured in monitoring mode (managed rule groups set to count so no traffic is blocked).
  
  Changes:
  
  Introduces a new root-level toggle (waf_enable) and wires it into the ALB module.
  Adds WAFv2 Web ACL + ALB association resources inside the ALB module (count-only / monitoring mode).
  Enables WAF in the shared tfvars/base.tfvars.
  ALB Timeout from 300 to 900
  ---
## 2026-04-20 - Enable waf in dev, perf, prod and alb timeout to 900

- **Commit:** `142810c2`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-04-20 - Update permissions and syntax

- **Commit:** `a6fc73f1`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-04-20 - Add waf logging

- **Commit:** `8e3cbf15`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-04-17 - Syntax error

- **Commit:** `8adf414e`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-04-17 - WAF name based on ALB resource

- **Commit:** `620b8b2b`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-04-17 - Feat/riai 3457 increase performance nodes (#231)

- **Commit:** `d6a31bad`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * Increase EKS node desired, max, and min sizes for production environment
  
  * Increase EKS max size to 50 and min size to 25 for improved performance
  
  * Potential fix for pull request finding
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  
  ---------
  
  Co-authored-by: Copilot Autofix powered by AI <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-04-17 - Update aws/foundation/tfvars/base.tfvars - update amazon-cloudwatch-observability from version 4 to 5

- **Commit:** `d33edf46`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-16 - feat(foundation): add AWS WAF in monitoring mode to ALB

- **Commit:** `dcdbe1e6`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-04-16 - Merge pull request #220 from Accenture-NEU/feat/RIAI-3295-EKS-Rightsizing

- **Commit:** `66897961`
- **Author:** Llamojha, Alvaro <alvaro.llamojha@accenture.com>
- **Full message:**

  feat: RIAI-3295 Revert Instance Type for Demo01
  ---
## 2026-04-16 - Revert instance type for demo01

- **Commit:** `27ea32d6`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-04-16 - Revert "test ASG manual deployment"

- **Commit:** `eea994d6`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  This reverts commit e2f17f7ec799d78bb2d1cf4ae976d49632b68584.
  
  ---
## 2026-04-16 - Revert "Add lifecycle force to be able to recreate node group"

- **Commit:** `ae2f9377`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  This reverts commit 1a210b75b4abe871b475fd97646b5aac2de064f3.
  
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
## 2026-04-16 - test ASG manual deployment

- **Commit:** `e2f17f7e`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - Add lifecycle force to be able to recreate node group

- **Commit:** `1a210b75`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - Increase instance type for performance due to pod limit limitations

- **Commit:** `8b7c5f51`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - Reduce the number of nodes due to IP limit

- **Commit:** `324a2358`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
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
## 2026-04-13 - Merge pull request #189 from Accenture-NEU/feat/RIAI-3327-HTTP-Security-Header-ALB

- **Commit:** `57b526ab`
- **Author:** Llamojha, Alvaro <alvaro.llamojha@accenture.com>
- **Full message:**

  feat: RIAI-3327 Add comprehensive security headers to ALB listeners
  ---
## 2026-04-10 - This covers the audit requirement (header is present and meaningful) while being permissive enough that Temporal UI, MinIO Console, and Keycloak won't break

- **Commit:** `1e3befe8`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  
  ---
## 2026-04-10 - feat: RIAI-3295 Add Metrics Server Helm addon deployment

- **Commit:** `ecef9ab0`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  - Add Metrics Server Helm release resource with conditional deployment
  - Add enable_metrics_server and metrics_server_chart_version variables
  - Add metrics_server_status output to track deployment status
  - Enable Metrics Server across all environments (development, performance, production, sandbox, test)
  - Configure Metrics Server with kube-system namespace and atomic deployment strategy
  - Enables HPA (Horizontal Pod Autoscaler) and kubectl top command support
  
  ---
## 2026-04-09 - feat: RIAI-3327 Add comprehensive security headers to ALB listeners

- **Commit:** `b46a007e`
- **Author:** Llamojha <alvaro.llamojha@accenture.com>
- **Full message:**

  - Add X-Content-Type-Options header to prevent MIME type sniffing
  - Add X-Frame-Options header to prevent clickjacking attacks
  - Add Content-Security-Policy header support with conditional rendering
  - Add Server header suppression option to hide server identity
  - Update HSTS header with preload directive for enhanced security
  - Change drop_invalid_header_fields default from false to true to prevent HTTP request smuggling
  - Apply security headers to all ALB responses including redirects and error pages
  - Add detailed documentation for security headers configuration and limitations
  - Security headers are now consistently applied across HTTP and HTTPS listeners
  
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
## 2026-03-20 - Feat/riai 2468 2653 add prisma defender 01 (#140)

- **Commit:** `7c8c6810`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * feat: add Prisma Cloud Defender module for EKS deployment with necessary configurations and secrets
  
  * feat: add Prisma Cloud Defender configuration to EKS environment tfvars files
  
  * feat: add installation bundle variable for Prisma Cloud Defender configuration
  
  * feat: add validation for required Prisma Cloud Defender parameters in variables.tf
  
  * feat: add validation for Prisma Cloud Defender parameters based on enable_prisma_defender flag
  
  * feat: enhance validation for Prisma Cloud Defender parameters in variables.tf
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
## 2026-03-16 - Feat/riai 2045 2443 change bootstrap to support demo01 (#119)

- **Commit:** `f097f353`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  * fix: update staging and engineering environment patterns for consistency
  
  * feat: add RDS service-linked role creation permission to IAM policy
  
  * feat: add service-linked role creation permission for multiple AWS services in IAM policy
  
  * feat: add service-linked role creation policy to IAM bootstrap module
  
  * feat: integrate service-linked role creation into autoscaling access policy
  
  * feat: add service-linked role creation policy for AWS services in IAM bootstrap module
  
  * feat: add additional service-linked roles for EKS node groups and EFS in IAM policy
  
  * feat: enhance VPC access policy with additional EC2 actions and network interface management
  
  * feat: convert inline IAM policies to managed policies for EKS, IAM, VPC, RDS, ELB, and Auto Scaling access
  
  * feat: add S3 bucket for ALB access logs and enable logging in staging, production, and performance environments
  
  * feat: update EKS API endpoint access to allow public access for production and remove staging configuration
  
  * feat: enhance ALB configuration and fix state issues for demo01 deployment
  
  * feat: update SSM parameter tags formatting for improved readability
  
  * feat: enhance SSM parameter writing to include tagging support
  
  * feat: update ExternalDNS chart version to 8.5.1 in variables and tfvars
  
  * feat: increase timeout and wait duration for Helm releases and cluster readiness
  
  * feat: disable ExternalDNS and update Cluster Autoscaler image tag to v1.34.0
  
  * feat: update Cluster Autoscaler image tag to v1.34.0 for compatibility
  
  * feat: replace hardcoded ELB account IDs with aws_elb_service_account data source for S3 bucket policy
  
  * feat: update IAM policy document to allow resource-level permissions for CreateServiceLinkedRole
  
  * feat: reduce timeout and wait duration for Helm releases and cluster readiness
  ---
## 2026-03-09 - Comment

- **Commit:** `362b4c41`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-09 - we need more nodes

- **Commit:** `3248e61e`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-03-02 - Merge branch 'dev' into feat/RIAI-1517-Canvas

- **Commit:** `40c4267b`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  # Conflicts:
  #	aws/foundation/tfvars/base.tfvars
  
  ---
## 2026-02-27 - alb changes

- **Commit:** `c98d74d8`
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
## 2026-02-17 - reference

- **Commit:** `f5865df2`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-17 - Move external urls to their own modules

- **Commit:** `fb31f23b`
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
## 2026-02-10 - workaround

- **Commit:** `ec7f38a0`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-10 - health

- **Commit:** `629f9e1e`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-10 - Merge branch 'feat/RIAI-1089-NGINX' of https://github.com/Accenture-NEU/312826_Infrastructure into feat/RIAI-1089-NGINX

- **Commit:** `aa21d7d7`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  # Conflicts:
  #	aws/foundation/main.tf
  
  ---
## 2026-02-10 - expose health check endpoint

- **Commit:** `1eac13a4`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-10 - Update aws/foundation/modules/nginx_ingress/main.tf

- **Commit:** `09bf6828`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-02-10 - Update aws/foundation/main.tf

- **Commit:** `8b82fdae`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-02-09 - tune

- **Commit:** `385b7b84`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-09 - Merge branch 'feat/RIAI-1089-GoldenTemplate' into feat/RIAI-1089-NGINX

- **Commit:** `102a9f93`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-09 - nginx

- **Commit:** `794db35d`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-06 - Remove 0.0.0.0 cidr during cluster creation

- **Commit:** `c6311589`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-03 - removed references to app-coe.com

- **Commit:** `72e73ce5`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-03 - cidr false change detected

- **Commit:** `6287ac60`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-03 - Missing variable after the review

- **Commit:** `5ba53050`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-02-03 - Update aws/foundation/locals.tf

- **Commit:** `6d37a0cd`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-02-02 - More roles

- **Commit:** `0db1772c`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-29 - Review of OIDC

- **Commit:** `7b11260f`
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
## 2026-01-29 - docs: add security model documentation for OIDC-based AWS access

- **Commit:** `b56adf35`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  Create comprehensive security documentation covering:
  - OIDC authentication flow and token claims
  - Least privilege permission implementation
  - CloudTrail monitoring and auditing guidance
  - Incident response procedures and contact info
  - Compliance considerations (SOC 2, CIS)
  
  Update cross-references in related documentation to include
  the new security model guide.
  
  ---
## 2026-01-29 - docs: add GitHub environment setup guide for OIDC authentication

- **Commit:** `33e7c90a`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  Add comprehensive documentation for configuring GitHub repository
  environments with AWS OIDC role ARN pattern:
  
  - Create github-environment-setup.md with step-by-step instructions
  - Add .github/README.md as directory navigation guide
  - Update cross-references in existing OIDC documentation
  - Include environment-specific variable configurations
  - Add verification and troubleshooting sections
  
  ---
## 2026-01-29 - feat(iam): add environment-specific GitHub OIDC role configurations

- **Commit:** `52937f3d`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  Configure role assumption settings for all environment types with
  appropriate security policies per environment.
  
  Changes:
  - Add GitHub OIDC settings to all tfvars (sandbox, dev, test, perf, prod)
  - Production/performance restrict to main branch only
  - Add default OIDC provider settings to base.tfvars
  - Document environment-specific role configuration in README
  
  ---
## 2026-01-29 - feat(iam): integrate GitHub OIDC module into foundation with configurable variables

- **Commit:** `5ebfcbca`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  Enable environment-specific IAM role provisioning for GitHub Actions OIDC
  authentication through the foundation module.
  
  Changes:
  - Add GitHub OIDC configuration variables (github_org, github_repo, etc.)
  - Integrate github-oidc module with conditional creation logic
  - Add OIDC role outputs (aws_account_id, role_arn, role_arn_pattern)
  - Store role configuration in SSM Parameter Store for workflow consumption
  - Update README with OIDC authentication documentation
  - Add OIDC settings to sandbox.tfvars as reference configuration
  
  ---
## 2026-01-29 - feat(iam): add ARN derivation pattern for GitHub Actions OIDC authentication

- **Commit:** `e2dfb584`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  Enable workflows to dynamically construct IAM role ARNs from AWS Account ID
  using the pattern: arn:aws:iam::\:role/\
  
  Changes:
  - Add data sources for AWS account info in github-oidc module
  - Export aws_account_id, role_arn_pattern, and github_actions_config outputs
  - Create aws-oidc-auth composite action for simplified workflow integration
  - Add comprehensive documentation for ARN derivation usage
  
  ---
## 2026-01-29 - feat(iam): add GitHub OIDC IAM role module for secure AWS authentication

- **Commit:** `9ed83592`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  Replace long-term AWS credentials with OIDC federation for GitHub Actions.
  The module supports:
  - Trust policy restricting access by repository, branch, or environment
  - Least-privilege permissions for Terraform state, EKS, SSM, ECR, S3
  - Single OIDC provider per AWS account with multi-role support
  
  This enables keyless authentication following AWS security best practices.
  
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
## 2026-01-27 - Copilot suggestion

- **Commit:** `9ed90fe1`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-27 - Update aws/foundation/modules/eks/riai_specific.tf

- **Commit:** `9969fe5c`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-01-26 - Developer Role for EKS

- **Commit:** `450270c0`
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
## 2026-01-26 - Additional port

- **Commit:** `d1e7ef7a`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-26 - unused variable

- **Commit:** `8d457d5b`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-26 - SG adjustments

- **Commit:** `11d9ee84`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-23 - Ignore changes in eks cidr access

- **Commit:** `ea847e52`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-23 - Recovering ALB

- **Commit:** `df786c39`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-23 - Increase nodes size

- **Commit:** `fb9e9b91`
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
## 2026-01-22 - Update aws/foundation/README.md

- **Commit:** `24c37cb1`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-01-22 - Update aws/foundation/environments/deprecated/README.md

- **Commit:** `cc57e98e`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-01-22 - Update aws/foundation/README.md

- **Commit:** `c5fd7ff0`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-01-22 - Update aws/foundation/tfvars/sandbox.tfvars

- **Commit:** `4b40ba59`
- **Author:** Domingo, Eloy <eloy.domingo@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <175728472+Copilot@users.noreply.github.com>
  ---
## 2026-01-22 - Naming

- **Commit:** `bb964ea5`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
## 2026-01-21 - Rename eks folder to foundation

- **Commit:** `6b9d2530`
- **Author:** eloydomingo <eloy.domingo@accenture.com>
- **Full message:**

  
  ---
