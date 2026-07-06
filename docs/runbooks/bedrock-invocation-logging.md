---
post_title: "Bedrock Model Invocation Logging Setup"
author1: "RI.AI SRE DevOps Team"
post_slug: "bedrock-invocation-logging"
post_date: "2026-04-21"
summary: "Enable Bedrock Model Invocation Logging to CloudWatch Logs via AWS CLI, creating the required IAM role and log group."
---

## Purpose

Enable Amazon Bedrock Model Invocation Logging so that all
model calls (via LiteLLM or direct) are logged to CloudWatch.
This is a prerequisite for the LLM Observability Dashboard
and the saved Logs Insights queries.

## Prerequisites

- AWS CLI v2 installed and authenticated
- Permissions: `iam:CreateRole`, `iam:PutRolePolicy`, `logs:CreateLogGroup`, `bedrock:PutModelInvocationLoggingConfiguration`
- Target region where Bedrock models are invoked (default: `us-east-1`)

## Scope

This is **per-region, per-account**. Run once per account where
Bedrock models are invoked. Multiple environments in the same
account share the same logging config.

| Account | Region | Status |
|---------|--------|--------|
| SANDBOX (787673060237) | us-east-1 | ✅ Done 2026-04-21 |
| ENGINEERING (952787156724) | us-east-1 | ✅ Done 2026-04-21 |
| STAGING (219024422597) | us-east-1 | ✅ Done 2026-04-21 |
| PRODUCTION | us-east-1 | To do |

## Pre-flight Checks

### 1. Verify CLI access and get account ID

```powershell
aws sts get-caller-identity --region us-east-1
```

Capture the `Account` value as `<account-id>`.

### 2. Check if logging is already enabled

```powershell
aws bedrock get-model-invocation-logging-configuration --region us-east-1
```

If a configuration already exists, decide whether to overwrite or skip.

## Step 1 — Create CloudWatch Log Group

```powershell
aws logs create-log-group --log-group-name /aws/bedrock/model-invocations --region us-east-1
aws logs put-retention-policy --log-group-name /aws/bedrock/model-invocations --retention-in-days 30 --region us-east-1
```

If the log group already exists, skip this step.

## Step 2 — Create IAM Role for Bedrock

Create the role with trust policy:

```powershell
aws iam create-role --role-name bedrock-model-invocation-logging --assume-role-policy-document '{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": { "Service": "bedrock.amazonaws.com" },
      "Action": "sts:AssumeRole",
      "Condition": {
        "StringEquals": { "aws:SourceAccount": "<account-id>" },
        "ArnLike": { "aws:SourceArn": "arn:aws:bedrock:us-east-1:<account-id>:*" }
      }
    }
  ]
}'
```

Attach inline permissions policy:

```powershell
aws iam put-role-policy --role-name bedrock-model-invocation-logging --policy-name CloudWatchLogsDelivery --policy-document '{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [ "logs:CreateLogStream", "logs:PutLogEvents" ],
      "Resource": "arn:aws:logs:us-east-1:<account-id>:log-group:/aws/bedrock/model-invocations:*"
    }
  ]
}'
```

If the role already exists, skip this step. IAM is global — one
role per account regardless of region.

## Step 3 — Enable Model Invocation Logging

```powershell
aws bedrock put-model-invocation-logging-configuration --region us-east-1 --logging-config '{
  "cloudWatchConfig": {
    "logGroupName": "/aws/bedrock/model-invocations",
    "roleArn": "arn:aws:iam::<account-id>:role/bedrock-model-invocation-logging"
  },
  "textDataDeliveryEnabled": true,
  "imageDataDeliveryEnabled": false,
  "embeddingDataDeliveryEnabled": false,
  "videoDataDeliveryEnabled": false
}'
```

## Verification

```powershell
aws bedrock get-model-invocation-logging-configuration --region us-east-1
aws logs describe-log-groups --log-group-name-prefix /aws/bedrock/model-invocations --region us-east-1
aws iam get-role --role-name bedrock-model-invocation-logging --query "Role.Arn"
```

## Rollback

To disable logging and clean up:

```powershell
aws bedrock delete-model-invocation-logging-configuration --region us-east-1
aws iam delete-role-policy --role-name bedrock-model-invocation-logging --policy-name CloudWatchLogsDelivery
aws iam delete-role --role-name bedrock-model-invocation-logging
aws logs delete-log-group --log-group-name /aws/bedrock/model-invocations --region us-east-1
```

## Notes

- A misconfigured IAM role does **not** break model invocations — logging fails silently, API calls continue working.
- RIAI uses Bedrock models in `us-east-1` (via LiteLLM). Main infrastructure is in `eu-west-1` — these are independent.
- CloudWatch GenAI dashboards appear automatically once logging is enabled and invocations occur.
- For the invocation table with request-level drill-down, `textDataDeliveryEnabled` must be `true`.
- Be mindful of sensitive data — model inputs/outputs are logged when text delivery is enabled. Consider CloudWatch Logs data masking for production accounts.
- After enabling logging, proceed with the [LLM Observability Dashboard](llm-observability-dashboard.md) runbook.
