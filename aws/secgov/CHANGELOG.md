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
