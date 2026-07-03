# Changelog - secgov

> Auto-generated from git history on 2026-07-03 08:43:27
> 
> Total commits: 217 (showing last 100)

---
## 2026-06-26 - Update production.tfvars (#468)

- **Commit:** `5b961fb7`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  
  ---
## 2026-06-24 - Update aws/secgov/modules/keycloak-secgov-config/main.tf - disable standard_flow_enabled

- **Commit:** `b49bea07`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-06-24 - Update aws/secgov/modules/keycloak-secgov-config/main.tf - enable standard_flow_enabled and direct_access_grants_enabled

- **Commit:** `f598956b`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-06-24 - Update aws/secgov - revert back changes in Kafka Topic, and Flyway PostgreSQL Migrations

- **Commit:** `bee0e7f5`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-06-24 - Update audit-db-init-job.yaml - add flags in flyway command line

- **Commit:** `0af528a9`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-06-24 - Update aws/secgov - fix Kafka Topic, and Flyway PostgreSQL Migrations

- **Commit:** `c8b52666`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-06-23 - Update aws/secgov/modules/keycloak-secgov-config/main.tf, and aws/secgov/modules/keycloak-secgov-config/README.md - add Keycloak Roles in sec-gov-control-plane-backend-core Keycloak Client

- **Commit:** `7d947a35`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-06-15 - Merge pull request #371 from Accenture-NEU/feat/riai-5768-resize-performance

- **Commit:** `0ac2df3e`
- **Author:** Sunilrao Chachere, Pranat <pranat.s.chachere@accenture.com>
- **Full message:**

  Reduce resource allocations for performance testing
  ---
## 2026-06-15 - Update V015__migration_20260605_align_schema_with_scripts_direct.sql - apply CoPilot's code review fixes

- **Commit:** `6ba26dfd`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-06-15 - Update V015__migration_20260605_align_schema_with_scripts_direct.sql - add ALTER TABLE, and IF EXISTS

- **Commit:** `9b6ad240`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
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
## 2026-06-05 - Merge remote-tracking branch 'origin/dev' into feat/RIAI-4898-sofiaPSQLMigrationScripts

- **Commit:** `a6c25dae`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-06-05 - Update aws/secgov/modules/audit-aurora/sql - in-line with 312826_sre-sec-and-gov-control-plane-api database-scripts from feat/RIAI-2301-WaiverAPI branch

- **Commit:** `10d87827`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-06-02 - Reduce resource allocations for performance testing

- **Commit:** `56e81f8c`
- **Author:** Pranat Chachere <pranat.s.chachere@accenture.com>
- **Full message:**

  Lowered CPU, memory, and storage requests/limits across Aurora, Kafka, Keycloak, Litellm, OPA, Redis, Temporal, and TimescaleDB in performance.tfvars. Reduced Kafka broker replicas from 5 to 3 and downgraded Aurora instance class. These changes optimize resource usage and cost for performance testing environments.
  
  ---
## 2026-06-02 - Delete aws/secgov/modules/audit-aurora/sql/V015__waivers_add_scope_model_columns.sql and aws/secgov/modules/audit-aurora/sql/V016__waivers_rename_constraints_and_add_cancelled_check.sql

- **Commit:** `252a4f87`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-06-02 - Add aws/secgov/modules/audit-aurora/sql/V016__waivers_rename_constraints_and_add_cancelled_check.sql

- **Commit:** `252815c7`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-06-02 - Add aws/secgov/modules/audit-aurora/sql/V015__waivers_add_scope_model_columns.sql

- **Commit:** `0d2b362e`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-06-02 - Update V014__create_waivers_table.sql

- **Commit:** `2fc240cc`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-06-02 - Update aws/secgov/modules/audit-aurora/sql - apply fix of CoPilot's Code Reviews

- **Commit:** `812b4708`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-06-01 - Update aws/secgov/modules/audit-aurora/sql with latest 312826_sre-sec-and-gov-control-plane-api/database-scripts/scripts-direct/init_db.sh

- **Commit:** `549cd4e4`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-06-01 - Update aws/secgov - add SSM Parameters for 312826_sre-sec-and-gov-control-plane-api

- **Commit:** `b3b0f51a`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-28 - Add aws/secgov/modules/keycloak-tenant/README.md

- **Commit:** `33b0a026`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-28 - Update aws/secgov - fix CoPilot's Code Reviews

- **Commit:** `494b2da0`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-26 - Update aws/secgov/tfvars/sandbox.tfvars - change enable_secgov_realm to true

- **Commit:** `4fdd00eb`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-26 - Update aws/secgov/tfvars/sandbox.tfvars - change enable_secgov_realm to false

- **Commit:** `2a1ad097`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-26 - Update aws/secgov/modules/keycloak-secgov-config - remove ENFORCING/UNANIMOUS configuration in SecGov Client

- **Commit:** `ff022994`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-26 - Initial Changes of keycloak-secgov-config in aws/secgov

- **Commit:** `2665561e`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-22 - Merge branch 'dev' of https://github.com/Accenture-NEU/312826_Infrastructure into feat/RIAI-4200-devops-single-processing-for-logs

- **Commit:** `90e9b059`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-21 - Update aws/secgov/tfvars/sandbox.tfvars - disable OTEL

- **Commit:** `7266e84c`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-21 - Update aws/secgov/modules/audit-aurora/sql/V014__create_waivers_table.sql - apply fixes on CoPilot's Code Reviews

- **Commit:** `707bebd0`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-21 - Update aws/secgov/tfvars/sandbox.tfvars - revert back waiver_expiry_cron_schedule value

- **Commit:** `7319aef9`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-21 - Update aws/secgov/tfvars/sandbox.tfvars - change waiver_expiry_cron_schedule value

- **Commit:** `bd66832e`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-21 - Updagte aws/secgov - add /riai/audit/database_schema SSM Parameter

- **Commit:** `d577e26f`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-21 - Update aws/secgov - remove /riai/secgov/postgres/schema SSM Parameter

- **Commit:** `a873ce28`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-20 - Add aws/secgov/modules/audit-aurora/sql/V014__create_waivers_table.sql

- **Commit:** `1f341eed`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-19 - Update aws/secgov/ssm-outputs.tf - add checkov

- **Commit:** `101de886`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-19 - Merge remote-tracking branch 'origin/dev' into feat/RIAI-4642-sofiaDeployment

- **Commit:** `43891ca5`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-19 - Update aws/secgov - add SSM Parameters for 312826_sre-sec-and-gov-control-plane-maintenance-jobs

- **Commit:** `fea393ea`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-16 - Update aws/secgov/modules/audit-aurora/audit-config/audit-db-init-job.yaml - fix issue on Opentofu Apply

- **Commit:** `694e2d2b`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-16 - Update aws/secgov/modules/audit-aurora/main.tf, and aws/secgov/modules/audit-aurora/audit-config/audit-db-init-job.yaml - fix issue on Opentofu Apply

- **Commit:** `b1fb9131`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-16 - Update aws/secgov/modules/audit-aurora/main.tf - update local-exec in wait_for_db_init resource

- **Commit:** `95ddf799`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-16 - Update aws/secgov/modules/audit-aurora/sql - revert all changes back to the 1st "fix CoPilot's Code Reviews "

- **Commit:** `9a52e4db`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-16 - Update aws/secgov/modules/audit-aurora/sql - fix CoPilot's Code Reviews

- **Commit:** `aaeae62f`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-16 - Update aws/secgov/modules/audit-aurora/sql - fix CoPilot's Code Reviews

- **Commit:** `7c18125a`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-16 - Update aws/secgov/modules/audit-aurora/sql - fix CoPilot's Code Reviews

- **Commit:** `bdf4c79f`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-16 - Update aws/secgov/modules/audit-aurora/sql - fix CoPilot's Code Reviews

- **Commit:** `ab33321d`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-16 - Update aws/secgov/modules/audit-aurora/sql - fix CoPilot's Code Reviews

- **Commit:** `d966563a`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-16 - Update aws/secgov/modules/audit-aurora/sql - fix CoPilot's Code Reviews

- **Commit:** `02a9aa10`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-16 - Update aws/secgov/modules/audit-aurora/sql - fix CoPilot's Code Reviews

- **Commit:** `493e809a`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-15 - Update aws/secgov/modules/audit-aurora/sql - fix CoPilot's Code Reviews

- **Commit:** `db689f6d`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-15 - Update aws/secgov/modules/audit-aurora/sql - remove "Generated by GitHub Copilot"

- **Commit:** `53337993`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-14 - revert changes from tfvars

- **Commit:** `d04f638f`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-14 - Add aws/secgov/modules/audit-aurora/sql/V013__seed_baseline_controls.sql

- **Commit:** `dbf61804`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-14 - revert cloudwatch logs

- **Commit:** `50f54232`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-14 - revert cloudwatch logs

- **Commit:** `f0d5e4e8`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-14 - revert changes for logs

- **Commit:** `e4f204ef`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-14 - Update aws/secgov - add SQL Files for Audit DB in AWS Aurora PostgreSQL

- **Commit:** `c8c942a8`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-14 - update log-stream-name

- **Commit:** `9c3dc18c`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-14 - Merge branch 'dev' of https://github.com/Accenture-NEU/312826_Infrastructure into feat/RIAI-4200-devops-single-processing-for-logs

- **Commit:** `71b26ccd`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-14 - update log-stream-name

- **Commit:** `4964fa42`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-14 - update log-stream-name

- **Commit:** `7321ec6f`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-14 - update path for cloudwatch logs

- **Commit:** `14dd2433`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-14 - update traces

- **Commit:** `5b278486`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-14 - update traces

- **Commit:** `d27f8eae`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-14 - Merge branch 'dev' of https://github.com/Accenture-NEU/312826_Infrastructure into feat/RIAI-4200-devops-single-processing-for-logs

- **Commit:** `57b74064`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-14 - update adot-collector-config

- **Commit:** `e8019129`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-14 - Merge branch 'dev' into feat/RIAI-4399-Audit-Consumer-SSM

- **Commit:** `0af348e4`
- **Author:** Poquiz, Jhem A. <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-05-14 - [RIAI-4399] update: Update the SSM Parameters

- **Commit:** `76747c3b`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <copilot@github.com>
  
  ---
## 2026-05-13 - Remove EnvironmentType from common tags and update AWS provider to ignore this tag across multiple modules (#326)

- **Commit:** `ed6ca915`
- **Author:** Peters, Frank <frank.peters@accenture.com>
- **Full message:**

  
  ---
## 2026-05-13 - update adot-collector-config.yaml

- **Commit:** `de34ae1e`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-13 - update adot-collector-config.yaml

- **Commit:** `29a3a567`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-13 - update otel-monitoring

- **Commit:** `2b33f7ef`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-13 - update tf vars and ssm outputs for otel_consumer_log_group_prefix

- **Commit:** `e2c294a7`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-13 - update tf vars and ssm outputs for otel_consumer_log_group_prefix

- **Commit:** `1bcf5739`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-13 - update otel_consumer_log_group_prefix

- **Commit:** `40a82670`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-13 - add otel_consumer_log_group_prefix to ssm parameter

- **Commit:** `36f3734c`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-05-08 - Update aws/secgov - apply CoPilot's Code Reviews Fixes

- **Commit:** `03389705`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-08 - Update aws/secgov/tfvars - update security-api replica and resources values

- **Commit:** `12ea6a46`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-08 - Update aws/secgov - add SSM Parameters

- **Commit:** `e7a9025f`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-08 - Update aws/secgov - update how to supply otel_alert_email

- **Commit:** `4d50ed2b`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-08 - Update aws/secgov - fix issues in alarm and dashboard

- **Commit:** `4fef4f81`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-08 - Update aws/secgov - fix issues in alarm and dashboard

- **Commit:** `9d4b2297`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-08 - Update aws/secgov - fix issues in alarm and monitoring

- **Commit:** `7f87efb4`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-08 - Update aws/secgov - fix issues in alarm and monitoring

- **Commit:** `8bc56ba2`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-07 - Update aws/secgov - fix issues in alarm and monitoring

- **Commit:** `5d77a97b`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-07 - Update aws/secgov - fix issues in alarm and monitoring

- **Commit:** `8a04aebd`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-07 - Update aws/secgov - apply fix on CoPilot's Code Reviews

- **Commit:** `d56d62a8`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-07 - Update aws/secgov - apply fix on CoPilot's Code Reviews

- **Commit:** `bad4d4b1`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-07 - Update aws/secgov - fix issues in alarm and monitoring

- **Commit:** `a2d3d0e5`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-07 - Update aws/secgov - fix issues in alarm and monitoring

- **Commit:** `334cd7ed`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-07 - Update aws/secgov - fix issues in alarm and monitoring

- **Commit:** `201e3913`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-07 - Update aws/secgov - fix issues in alarm and monitoring

- **Commit:** `4f59b4d8`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-07 - Update aws/secgov - fix issues in alarm and monitoring

- **Commit:** `e5747681`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-07 - Update aws/secgov - change alarm and monitoring

- **Commit:** `bdfdd886`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-06 - Added the replicas and log level

- **Commit:** `765367c3`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <copilot@github.com>
  
  ---
## 2026-05-06 - Update the variables added

- **Commit:** `28ea1f85`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <copilot@github.com>
  
  ---
## 2026-05-06 - Add the default values

- **Commit:** `96cc9b05`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-05-06 - Update Copilot comments

- **Commit:** `f53e073e`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  Co-authored-by: Copilot <copilot@github.com>
  
  ---
## 2026-05-06 - [RIAI-4399] update: Add SSM Parameter for Audit Consumer

- **Commit:** `3cecb1d1`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-05-05 - Update aws/secgov/tfvars - enable OTEL SSM Parameters

- **Commit:** `5f76eb45`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-05 - Update aws/secgov/tfvars/sandbox.tfvars - change enable_otel_monitoring = true

- **Commit:** `a95ed1b1`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-05 - Update aws/secgov/tfvars/sandbox.tfvars - change enable_otel_monitoring = false

- **Commit:** `829e9038`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-05 - Update aws/secgov/tfvars - disbale OTEL SSM Parameters

- **Commit:** `4d684fa1`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-05 - Update aws/secgov/tfvars - set enable_otel_monitoring = false (except for sandbox.tfvars)

- **Commit:** `d180719c`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-05 - Update aws/secgov - apply fix for CoPilot's Code Review

- **Commit:** `c47f5d36`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-05 - Update aws/secgov/main.tf - remove import

- **Commit:** `e9e60368`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-05 - Update aws/secgov/tfvars/sandbox.tfvars - change otel_alert_email values

- **Commit:** `255fa42f`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-04 - Update aws/secgov - update README files

- **Commit:** `ba320baf`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-04 - Update aws/secgov/tfvars/sandbox.tfvars - change otel_alert_email values

- **Commit:** `7068405c`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-04 - Apply Fixes of CoPilot Code Reviews

- **Commit:** `844e4f0a`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-04 - Update aws/secgov/modules/otel-monitoring/sns.tf - add bypass_policy_lockout_safety_check in sns_alerts resource

- **Commit:** `573b2e3b`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-04 - Update aws/secgov/modules/otel-monitoring/sns.tf - add aws_kms_key type of resource for SNS

- **Commit:** `a6ae39f9`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-04 - Update aws/secgov/modules/otel-monitoring/sns.tf - remove kms_master_key_id in audit_consumer_alerts resource

- **Commit:** `d4f06d21`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-04 - Update aws/secgov/tfvars/sandbox.tfvars - change value of otel_alert_email

- **Commit:** `50aa8755`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-01 - Update aws/secgov/main.tf - update kafka_otel_* values

- **Commit:** `53812d73`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-05-01 - Update aws/secgov - change SSM Parameters

- **Commit:** `30d293af`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-30 - Update aws/secgov/modules/otel-monitoring/config/adot-collector-config.yaml - commented in awsemf

- **Commit:** `72afed57`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-30 - Update aws/secgov - transfer import script

- **Commit:** `3c97bf29`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-30 - Update aws/secgov/modules/otel-monitoring/log-metric-filters.tf - add import

- **Commit:** `eeb5b29f`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-30 - Update aws/secgov/outputs.tf - change to otel_application_log_group

- **Commit:** `59014ba9`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-30 - Update aws/secgov/modules/otel-monitoring/outputs.tf - change application_log_group value

- **Commit:** `e0d75fa5`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-30 - Update aws/secgov - change OTEL Metrics, Logs, and Traces

- **Commit:** `dff34bb5`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-30 - Update aws/secgov - change OTEL Metrics

- **Commit:** `2ab81f46`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-30 - Update aws/secgov - change otel-monitoring

- **Commit:** `1fca5ba2`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-30 - Update aws/secgov/tfvars/sandbox.tfvars - change Control Plane API OTEL Exporters

- **Commit:** `84318557`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-30 - Update aws/secgov - revert back OTEL settings for Consumer App

- **Commit:** `68012a13`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-30 - Update 312826_Infrastructure/aws/secgov/modules/otel-monitoring/config/adot-collector-config.yaml - change filelog

- **Commit:** `7b556aaf`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-30 - Merge remote-tracking branch 'origin/feat/RIAI-2829-sofiaOTEL' into feat/RIAI-2829-sofiaOTEL

- **Commit:** `adb15684`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-30 - Update aws/secgov - update otel-monitoring for Consumer App

- **Commit:** `716e831a`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-29 - revert the creation of passwords

- **Commit:** `5e351331`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-04-29 - Merge remote-tracking branch 'origin/feat/RIAI-3526-apply-kafka-security-implementation' into feat/RIAI-2829-sofiaOTEL

- **Commit:** `cda34fd4`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-29 - Update aws/secgov - add more SSM parameters for 312826_sre-sec-and-gov-control-plane-otel-consumer/

- **Commit:** `3ca2d8e1`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-29 - update ssm-outputs control_plane_api_kafka_sasl_password

- **Commit:** `2d2321ad`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-04-29 - Update aws/secgov - implement SSM Parameters for 312826_sre-sec-and-gov-control-plane-otel-consumer

- **Commit:** `1df6213c`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-29 - Merge remote-tracking branch 'origin/feat/RIAI-3526-apply-kafka-security-implementation' into feat/RIAI-2829-sofiaOTEL

- **Commit:** `7e78841c`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-29 - create kafka topics for otel

- **Commit:** `6d60a673`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-04-29 - create kafka topics for otel

- **Commit:** `b37c02eb`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-04-29 - create kafka topics for otel

- **Commit:** `fcf56ffe`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-04-29 - Update aws/secgov/modules/otel-monitoring/config/adot-collector-config.yaml - add deployment.environment in awsxray

- **Commit:** `47050c30`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-29 - Update aws/secgov - change Log Group and Metric Namespace

- **Commit:** `f8321339`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-29 - Update aws/secgov - match the IaC according to RIAI - SecGov Control Plane Telemetry Wikipage, and feat/RIAI-2028-DecisionAPIAuditingPOC branch of 312826_architecture-security-poc

- **Commit:** `96684246`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-29 - Update aws/secgov/modules/otel-monitoring/config/adot-collector-config.yaml - apply the changes according to the 312826_architecture-security-poc

- **Commit:** `bd7ac8fc`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-27 - Implement SSM Paramters from 312826_sre-sec-and-gov-control-plane-api

- **Commit:** `08da9f06`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-27 - Merge remote-tracking branch 'origin/dev' into feat/RIAI-2829-sofiaOTEL

- **Commit:** `86ace608`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-27 - move audit db from public to audit_db_schema

- **Commit:** `b3a3348c`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-04-27 - Revert the missing spacing

- **Commit:** `6bedb1af`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-27 - Reverted back the changes to SQL files

- **Commit:** `04ce1807`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-24 - Update the creation of tables

- **Commit:** `ab856a12`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-24 - Add the ssm parameters for keycloak

- **Commit:** `4f1b063d`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-24 - Update missing db schema

- **Commit:** `7999e30d`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-24 - [RIAI-2830] update: Update Audit Database

- **Commit:** `1085e38e`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-23 - Add README.md for aws/secgov/modules/otel-monitoring/README.md

- **Commit:** `56a8a4a6`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-23 - Update aws/kafka, and aws/secgov - change kafka-exporter port number

- **Commit:** `d65d2c6c`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-23 - Update aws/kafka, and aws/secgov - integrate OTEL to Kafka

- **Commit:** `36d58772`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-22 - Update aws/secgov/modules/otel-monitoring - fix Error Pod in AWS EKS Cluster

- **Commit:** `cef1ef7f`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-22 - Update aws/secgov/modules/otel-monitoring/main.tf - remove duplicate RBAC Blocks

- **Commit:** `d7bcf2ba`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-22 - Update aws/secgov/modules/otel-monitoring - fix Error Pod in AWS EKS Cluster

- **Commit:** `91303ef2`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-22 - Update aws/secgov/modules/otel-monitoring - fix Error Pod in AWS EKS Cluster

- **Commit:** `f66a48d3`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-22 - Update aws/secgov/modules/otel-monitoring - fix Error Pod in AWS EKS Cluster

- **Commit:** `387fffa2`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-21 - Update aws/secgov/modules/otel-monitoring/main.tf - change data in adot_collector_config resource, and change wait in adot_collector resource

- **Commit:** `10c9d562`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-21 - Update aws/secgov/modules/otel-monitoring/log-metric-filters.tf - remove dimensions in all resources

- **Commit:** `9630ba24`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-21 - Update aws/secgov/modules/otel-monitoring/dashboard.tf - add region in audit_consumers resource. Update aws/secgov/modules/otel-monitoring/log-metric-filters.tf - remove dimensions in all resources

- **Commit:** `9d811c79`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-21 - Update aws/secgov/modules/otel-monitoring/log-metric-filters.tf - add default_value in metric_transformation in  error_count resource

- **Commit:** `080ed035`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-21 - Merge remote-tracking branch 'origin/dev' into feat/RIAI-2829-sofiaOTEL

- **Commit:** `c54285b4`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-21 - Update aws/secgov/modules/otel-monitoring/main.tf - increase timeout in adot_collector resource

- **Commit:** `905c890a`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-21 - Update aws/secgov/modules/otel-monitoring/outputs.tf - add cloudwatch_metric_namespace output.

- **Commit:** `41fe5677`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-21 - Initial OTEL Scripts inside aws/secgov Folder

- **Commit:** `10cfba97`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-20 - Merge branch 'dev' into feat/RIAI-2830-Update-locals

- **Commit:** `761de381`
- **Author:** Poquiz, Jhem A. <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-20 - Update the Copilot comments

- **Commit:** `248dd173`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-20 - [RIAI-2830] update: Update locals.tf

- **Commit:** `d6436a85`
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
## 2026-04-16 - Merge remote-tracking branch 'origin/dev' into feat/RIAI-2829-sofiaOTEL

- **Commit:** `c9414989`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - fix: correct indentation for aurora_endpoint and keycloak_external_url locals

- **Commit:** `e8d1bd1a`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - merge: resolve conflicts with dev (keycloak port-forward + audit aurora vars)

- **Commit:** `27f4b0dd`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - Update aws/secgov/modules/keycloak-tenant/main.tf - remove extra ) in PAYLOAD of cwc_region_mapper Resource

- **Commit:** `7ede6da5`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - Update ot_secgov_aws_deployment.yml, and aws/secgov - apply fixes for CoPilot's Review Points

- **Commit:** `d43b6666`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - Update aws/secgov - resolve keycloak-tenant "Post: context deadline exceeded" issue

- **Commit:** `6b54ac47`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - fix: remove stray closing brace from merge conflict resolution

- **Commit:** `6fbfab5e`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - merge: resolve conflicts with dev (keycloak tenant + audit-aurora)

- **Commit:** `058ebe62`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-04-15 - Merge pull request #182 from Accenture-NEU/feat/RIAI-2962-sofiaKeycloakRealm

- **Commit:** `d634452f`
- **Author:** Valenzuela, Sofia L. M. <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  RIAI-2962 : New Keycloak Realm for Security & Governance
  ---
## 2026-04-15 - created versions.tf for audit-aurora

- **Commit:** `c169227c`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-04-14 - [RIAI-2828] update: Update the SSM Parameter

- **Commit:** `e5b8f411`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-14 - move the creation of audit table to aws/secgov folder

- **Commit:** `c0b824c1`
- **Author:** Pilapil <d.b.pilapil.jr@accenture.com>
- **Full message:**

  
  ---
## 2026-04-14 - Merge remote-tracking branch 'origin/dev' into feat/RIAI-2962-sofiaKeycloakRealm

- **Commit:** `aa4693c9`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-13 - Add additional SSM

- **Commit:** `f5ef96a0`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-13 - [RIAI-2830] update: Update Password generation

- **Commit:** `5e8dad1a`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-13 - Apply fixes of code review of copilot.

- **Commit:** `0d8ccff3`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-10 - [RIAI-2830] update: Fix SSM Parameters

- **Commit:** `ac29ec91`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-10 - Update the comments

- **Commit:** `9e91586c`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-10 - Update all tfvars creation of namespace

- **Commit:** `a8c75775`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-10 - Add missing SSM and pipeline

- **Commit:** `1a635a48`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-10 - Update the changes from dev

- **Commit:** `9a07d9bd`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-09 - [RIAI-2830] update: Add Provisioning of Kafka Topic

- **Commit:** `aac3d060`
- **Author:** Jhem Poquiz <john.mark.a.poquiz@accenture.com>
- **Full message:**

  
  ---
## 2026-04-08 - Update aws/secgov/modules/keycloak-tenant/main.tf - remove protocol_mappers, and add resource mwc_region_mapper

- **Commit:** `d22c9f77`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-08 - Update aws/secgov/modules/keycloak-tenant/main.tf - add protocol_mappers

- **Commit:** `c57e259f`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-08 - Update aws/secgov/modules/keycloak-tenant/main.tf - rename keycloak_generic_client_protocol_mapper to  keycloak_generic_protocol_mapper, and update keycloak_openid_client resources

- **Commit:** `15bf2aec`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-08 - Update aws/secgov/outputs.tf - add sensitive in output "keycloak_url", and "keycloak_issuer_url"

- **Commit:** `7c83fcbf`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-08 - Update aws/secgov/modules/keycloak-tenant/main.tf - remove extra_config in resource marketplace_backend_core

- **Commit:** `8dab0c6e`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-08 - Add aws/secgov/modules/keycloak-tenant/versions.tf

- **Commit:** `ca81bd41`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-08 - Add SecGov Keycloak New Realm Module

- **Commit:** `ecb654ce`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-08 - Initial Changes for New Keycloak Realm for Security & Governance

- **Commit:** `f7998729`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-08 - Apply fixes for CoPilot Review Points

- **Commit:** `a32bbda0`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-08 - Update 312826_Infrastructure/.github/workflows/ot_secgov_aws_deployment.yml, and 312826_Infrastructure/aws/secgov/tfvars

- **Commit:** `0cba1280`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-01 - Update 312826_Infrastructure/aws/secgov/tfvars/sandbox.tfvars - change create_namespace to false

- **Commit:** `4ee877df`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-01 - Update aws/secgov folder according to CoPilot's Code Reviews

- **Commit:** `18bda303`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-01 - Update aws/secgov folder according to CoPilot's Code Reviews

- **Commit:** `796f4071`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-01 - Update aws/secgov folder according to CoPilot's Code Reviews

- **Commit:** `d623c997`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-01 - Update create_namespace to true in 312826_Infrastructure/aws/secgov/tfvars/sandbox.tfvars

- **Commit:** `f26e2a95`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-01 - Update aws/secgov folder to integrate Kubernetes Service Account

- **Commit:** `eb3072ff`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-01 - Add secgov folder in aws folder, and add ot_secgov_aws_deployment.yml file for new Workflow

- **Commit:** `5fb3738e`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-01 - Update 312826_Infrastructure/aws/secgov/tfvars/sandbox.tfvars - change create_namespace to false

- **Commit:** `5a8ae5d3`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-01 - Update aws/secgov folder according to CoPilot's Code Reviews

- **Commit:** `c44be4e9`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-01 - Update aws/secgov folder according to CoPilot's Code Reviews

- **Commit:** `4f53353d`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-01 - Update aws/secgov folder according to CoPilot's Code Reviews

- **Commit:** `ebcc2ff3`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-01 - Update create_namespace to true in 312826_Infrastructure/aws/secgov/tfvars/sandbox.tfvars

- **Commit:** `1801fe78`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-01 - Update aws/secgov folder to integrate Kubernetes Service Account

- **Commit:** `7b9c2d01`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
## 2026-04-01 - Add secgov folder in aws folder, and add ot_secgov_aws_deployment.yml file for new Workflow

- **Commit:** `4d4275df`
- **Author:** sofia_l_valenzuela <sofia.l.m.valenzuela@accenture.com>
- **Full message:**

  
  ---
