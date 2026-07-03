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
