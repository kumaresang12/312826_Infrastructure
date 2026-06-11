# AWS Environment Monitor with Bedrock-Based Analysis and SES Report Delivery

## 1. Introduction

This document describes how to deploy an automated environment monitoring solution in AWS where:

1. A scheduled monitor Lambda runs API sanity tests.
2. The monitor Lambda sends test results to an Amazon Bedrock Agent for analysis when delivery is enabled.
3. The Bedrock Agent invokes an email Lambda / S3 Lambda action based on runtime switches.
4. The email Lambda sends the final HTML report via Amazon SES to one or more recipients.
5. The S3 Lambda writes the structured JSON test report to an S3 bucket.
6. Optional fallback notifications are sent via Amazon SNS.

This architecture separates test execution, AI analysis, and notification delivery into independent components for better maintainability and operational clarity.

## 2. High-Level Architecture

```mermaid
flowchart LR
    A[EventBridge Scheduler] -->|Invoke| B[Monitor Lambda]
    B -->|bedrock:InvokeAgent| C[Bedrock Agent]
    C -->|Action Group: action_send_email| D[Email Lambda]
    C -->|Action Group: action_s3_write| I[S3 Lambda]
    D -->|ses:SendEmail| E[Amazon SES]
    E --> F[Recipients]
    I -->|s3:PutObject| J[S3 Bucket]

    B -. Optional fallback .-> G[SNS Topic]

    B --> H[CloudWatch Logs]
    D --> H
    I --> H
```

### Flow Summary

1. EventBridge Scheduler triggers env_monitor_prod with environment payload.
2. env_monitor_prod executes API checks and prepares test summary.
3. Lambda invokes env_monitor_agent_prod (Bedrock Agent) only if at least one of ses_email_enabled or s3_results_enabled is true.
4. Bedrock Agent calls action_send_email action group on env_email_prod only if ses_email_enabled is true.
5. env_email_prod sends report through SES to recipients.
6. Bedrock Agent calls action_s3_write action group on env_s3_prod if s3_results_enabled is true.
7. env_s3_prod writes structured JSON report to S3.
8. SNS can optionally be used for additional alerting.

### Delivery Control Switches

The monitor Lambda supports delivery controls with environment defaults and per-invocation overrides:

- DEFAULT_SES_EMAIL_ENABLED: global default for SES email sending via Bedrock action group.
- DEFAULT_S3_RESULTS_ENABLED: global default for S3 result persistence via Bedrock action group.
- ses_email_enabled: event payload override for DEFAULT_SES_EMAIL_ENABLED.
- s3_results_enabled: event payload override for DEFAULT_S3_RESULTS_ENABLED.

Resolution order per switch:
1. Lambda event payload override (if provided)
2. Lambda environment variable default

Bedrock invocation gating:
- Bedrock invocation requires DEFAULT_AGENT_ENABLED=true and notification activation.
- Bedrock invocation is skipped when both effective switches are false: ses_email_enabled=false and s3_results_enabled=false.

---

## 3. Setup Prerequisites

1. AWS account with access to IAM, Lambda, EventBridge Scheduler, SNS, SES, and Bedrock.
2. Bedrock model access enabled for Claude 3.7 (and referenced inference profiles/models).
3. SES identities verified for sender/reply-to/recipient addresses.
4. Lambda deployment package containing:
   - monitoring_lambda.monitoring_lambda.lambda_handler
   - monitoring_lambda.email_lambda.lambda_handler

---

## 4. Step-by-Step Setup

### Step 1: Create IAM Role for Monitor Lambda

Create IAM role:
- Name: env_monitor_lambda_prod

Add tags:
- Purpose: Env Monitor
- CreatedBy: carsten.brixius

Attach AWS managed policy:
- AWSLambdaBasicExecutionRole

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "logs:CreateLogGroup",
        "logs:CreateLogStream",
        "logs:PutLogEvents"
      ],
      "Resource": "*"
    }
  ]
}
```

Add inline policy LambdaInvokeFunction:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "LambdaInvokePermission",
      "Effect": "Allow",
      "Action": [
        "lambda:InvokeFunction"
      ],
      "Resource": "arn:aws:lambda:*:*:function:*"
    }
  ]
}
```

Add inline policy LambdaSnsPublish:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": "sns:Publish",
      "Resource": "arn:aws:sns:*:*:*"
    }
  ]
}
```

Add inline policy LambdaBedrockInvokeAgent:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AmazonInvokeBedrock",
      "Effect": "Allow",
      "Action": [
        "bedrock:InvokeAgent",
        "bedrock:InvokeModel",
        "bedrock:InvokeModelWithResponseStream",
        "bedrock:GetAgent",
        "bedrock:GetAgentAlias"
      ],
      "Resource": [
        "arn:aws:bedrock:*:*:agent/*",
        "arn:aws:bedrock:*:*:agent-alias/*/*",
        "arn:aws:bedrock:*:*:foundation-model/*"
      ]
    }
  ]
}
```

Add inline policy SsmReadParameters:

```json
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Action": [
                "ssm:GetParameter",
                "ssm:GetParameters"
            ],
            "Resource": "arn:aws:ssm:*:*:parameter/*/riai/*"
        }
    ]
}
```

### Step 2: Create Monitor Lambda env_monitor_prod

Create Lambda:
- Name: env_monitor_prod
- Runtime: Python 3.14
- Timeout: 10 minutes
- Execution role: env_monitor_lambda_prod
- Handler: monitoring_lambda.monitoring_lambda.lambda_handler

Add tags:
- Purpose: Env Monitor
- CreatedBy: carsten.brixius

Set environment variables:

```text
DEFAULT_AGENT_ALIAS_ID=EUHJGVOOQE
DEFAULT_AGENT_ENABLED=true
DEFAULT_AGENT_ID=F1HD1LJRJW
DEFAULT_AGENT_READ_TIMEOUT_SECONDS=300
DEFAULT_AGENT_REGION=us-east-1
DEFAULT_SES_EMAIL_ENABLED=true
DEFAULT_S3_RESULTS_ENABLED=true
DEFAULT_SEND_REPORT_ONLY_ON_FAILURE=false
DEFAULT_SNS_ENABLED=false
DEFAULT_SNS_TOPIC_ARN=arn:aws:sns:us-east-1:787673060237:env_monitor
ENVIRONMENT_NAME=devops11
REGION_NAME=us-east-1
SIMULATED_FAILURE=false
```

Environment variable notes:
- DEFAULT_AGENT_REGION is required for Bedrock agent selection.
- REGION_NAME represents the region being tested; currently informational only.

Add Lambda resource-based policy statement (to: AWS service):
- Statement ID: schedulerInvokeFunction
- Principal: scheduler.amazonaws.com
- Effect: Allow
- Action: lambda:InvokeFunction
- Conditions: None

Test payload example (devops11):

```json
{
  "environment_name": "devops11",
  "region_name": "us-east-1",
  "ses_email_enabled": true,
  "s3_results_enabled": true
}
```

Note:
- source, recipient, and reply_to can also be passed in payload; if omitted, email Lambda defaults are used.
- ses_email_enabled and s3_results_enabled are optional per-invocation overrides.

### Step 3: Configure SNS (Optional)

1. Create a 'standard' topic (or reuse existing), for example env_monitor.
2. Tags: Add 'Purpose'='Env Monitor' and 'CreatedBy'='carsten.brixius'
3. Create email subscription(s) for intended recipients.
4. Confirm each subscription from recipient mailbox.
5. Set topic ARN in env_monitor_prod as DEFAULT_SNS_TOPIC_ARN.

### Step 4: Configure SES Identities

1. Create SES identities for sender email address.
2. Tags: Add 'Purpose'='Env Monitor' and 'CreatedBy'='carsten.brixius'
3. Complete verification for all identities.
4. Use verified emails in env_email_prod variables and/or runtime payload fields.

### Step 5: Create EventBridge Scheduler IAM Role

Create role:
- Name: env_monitor_scheduler_prod

Trust policy:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Service": "scheduler.amazonaws.com"
      },
      "Action": "sts:AssumeRole"
    }
  ]
}
```

Permission policy SchedulerInvokeLambda:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "LambdaInvokePermission",
      "Effect": "Allow",
      "Action": [
        "lambda:InvokeFunction"
      ],
      "Resource": "arn:aws:lambda:*:*:function:*"
    }
  ]
}
```

### Step 6: Create EventBridge Scheduler

Create schedule:
- Name: devops11_env_monitor_scheduler
- Description: Trigger env monitor lambda
- Occurrence: Recurring schedule
- Target: Lambda env_monitor_prod
- Execution role: env_monitor_scheduler_prod
- Action after schedule completion: None

Payload example:

```json
{
  "environment_name": "devops11",
  "region_name": "us-east-1",
  "scheduler": "devops11_admin",
  "reply_to": "devops11_admin_no_reply@accenture.com", "ses_email_enabled": false,
  "s3_results_enabled": true
}
```

Notes:
- environment_name and region_name are optional but recommended.
- If omitted, env_monitor_prod uses its defaults.
- To monitor multiple environments, create one scheduler per environment/region pair.
- source, recipient, and reply_to may also be included in payload.
- ses_email_enabled and s3_results_enabled may also be included in payload.
- If omitted, env_email_prod uses default email variables.

### Step 7: Create IAM Role for Email Lambda

Create IAM role:
- Name: env_monitor_email_prod

Add tags:
- Purpose: Env Monitor
- CreatedBy: carsten.brixius

Attach AWS managed policy:
- AWSLambdaBasicExecutionRole

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "logs:CreateLogGroup",
        "logs:CreateLogStream",
        "logs:PutLogEvents"
      ],
      "Resource": "*"
    }
  ]
}
```

Add inline policy LambdaSesSendMail:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "SESSendMail",
      "Effect": "Allow",
      "Action": [
        "ses:Get*",
        "ses:List*",
        "ses:BatchGetMetricData",
        "ses:SendEmail"
      ],
      "Resource": "*"
    }
  ]
}
```

Trusted relationships
```json
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Principal": {
                "Service": "lambda.amazonaws.com"
            },
            "Action": "sts:AssumeRole"
        }
    ]
}
```

### Step 8: Create Email Lambda env_email_prod

Create Lambda:
- Name: env_email_prod
- Runtime: Python 3.14
- Timeout: 1 minute
- Execution role: env_monitor_email_prod
- Handler: monitoring_lambda.email_lambda.lambda_handler

Add tags:
- Purpose: Env Monitor
- CreatedBy: carsten.brixius

Set environment variables:

```PlainText
DEFAULT_RECIPIENT_EMAIL=<recipient>@accenture.com
DEFAULT_REPLY_TO_EMAIL=<reply_to>@accenture.com
DEFAULT_SOURCE_EMAIL=<source>@accenture.com
```

Add Lambda resource-based policy statement (to: AWS service):
- Statement ID: agentsInvokeFunction
- Principal: bedrock.amazonaws.com
- Source ARN: arn:aws:bedrock:us-east-1:787673060237:agent/*
- Effect: Allow
- Action: lambda:invokeFunction
- Conditions: None

Test payload example (TestEmail):

```json
{
  "actionGroup": "action_send_email",
  "function": "send_test_report_email",
  "messageVersion": 1,
  "parameters": [
    {
      "name": "source",
      "value": "<source>@accenture.com"
    },
    {
      "name": "recipient",
      "value": "<recipient>@accenture.com"
    },
    {
      "name": "reply_to",
      "value": "no_reply@accenture.com"
    },
    {
      "name": "subject",
      "value": "=== AWS Test eMail Subject #1 ==="
    },
    {
      "name": "email_body",
      "value": "<html><body><h1>AWS Test eMail Header</h1><p>AWS Test eMail payload #1.</p></body></html>"
    }
  ]
}
```

Notes:
- source, recipient, and reply_to can be passed in payload.
- If omitted, env_email_prod falls back to default environment variables.

### Step 9: Create IAM Role for S3 Lambda

Create IAM role:
- Name: env_monitor_s3_prod

Add tags:
- Purpose: Env Monitor
- CreatedBy: carsten.brixius

Attach AWS managed policy:
- AWSLambdaBasicExecutionRole

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "logs:CreateLogGroup",
        "logs:CreateLogStream",
        "logs:PutLogEvents"
      ],
      "Resource": "*"
    }
  ]
}
```

Add inline policy LambdaS3Access:

```json
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Sid": "S3AccessPermissions",
            "Effect": "Allow",
            "Action": [
                "s3:PutObject",
                "s3:GetObject",
                "s3:ListBucket"
            ],
            "Resource": [
                "arn:aws:s3:::riai-monitoring-787673060237-us-east-1-an",
                "arn:aws:s3:::riai-monitoring-787673060237-us-east-1-an/*"
            ]
        },
        {
            "Sid": "DenyInsecureConnections",
            "Effect": "Deny",
            "Action": "s3:*",
            "Resource": [
                "arn:aws:s3:::riai-monitoring-787673060237-us-east-1-an",
                "arn:aws:s3:::riai-monitoring-787673060237-us-east-1-an/*"
            ],
            "Condition": {
                "Bool": {
                    "aws:SecureTransport": "false"
                }
            }
        },
        {
            "Sid": "DenyOldTLSVersions",
            "Effect": "Deny",
            "Action": "s3:*",
            "Resource": [
                "arn:aws:s3:::riai-monitoring-787673060237-us-east-1-an",
                "arn:aws:s3:::riai-monitoring-787673060237-us-east-1-an/*"
            ],
            "Condition": {
                "NumericLessThan": {
                    "s3:TlsVersion": "1.2"
                }
            }
        },
        {
            "Sid": "RequireSSEForUploads",
            "Effect": "Deny",
            "Action": "s3:PutObject",
            "Resource": "arn:aws:s3:::riai-monitoring-787673060237-us-east-1-an/*",
            "Condition": {
                "StringNotEquals": {
                    "s3:x-amz-server-side-encryption": "AES256"
                }
            }
        }
    ]
}
```

Trusted relationships
```json
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Principal": {
                "Service": "lambda.amazonaws.com"
            },
            "Action": "sts:AssumeRole"
        }
    ]
}
```

### Step 10: Create S3 bucket

Create S3 bucket:
- Type: General purpose
- Bucket name prefix: riai-monitoring
  (riai-monitoring-952787156724-us-east-1-an)
- ACLs disabled
- Block all public access
- Bucket Versioning: Disable

Add tags:
- Purpose: Env Monitor
- CreatedBy: carsten.brixius

### Step 11: Create S3 Lambda env_s3_prod

Create Lambda:
- Name: env_s3_prod
- Runtime: Python 3.14
- Timeout: 1 minute
- Execution role: env_monitor_s3_prod
- Handler: monitoring_lambda.s3_results_lambda.lambda_handler

Add tags:
- Purpose: Env Monitor
- CreatedBy: carsten.brixius

Set environment variables:

```PlainText
DEFAULT_S3_RESULTS_BUCKET=<S3 bucket name>
DEFAULT_S3_RESULTS_BASE_PREFIX=monitoring/
```

Add Lambda resource-based policy statement:
- Statement ID: agentsInvokeFunction
- Principal: bedrock.amazonaws.com
- Source ARN: arn:aws:bedrock:us-east-1:787673060237:agent/*
- Effect: Allow
- Action: lambda:invokeFunction
- Conditions: None

Test payload example (ReportToS3):

```json
{
  "actionGroup": "monitoring_results",
  "function": "save_results_to_s3",
  "messageVersion": 1,
  "parameters": [
    {
      "name": "environment",
      "value": "dev01"
    },
    {
      "name": "results_json",
      "value": "{\"schema_version\":\"1.0\",\"summary\":{\"environment\":\"dev01\",\"region\":\"eu-central-1\",\"component\":\"monitoring_lambda\",\"test_date_time_utc\":\"2026-06-02 14:30:22 UTC\",\"overall_status\":\"FAILED\",\"return_code\":1,\"duration_seconds\":12.45,\"run_id\":\"test-run-001\",\"total_checks\":5,\"passed\":3,\"failed\":1,\"skipped\":1,\"agent_id\":\"AGENT123\",\"agent_alias_id\":\"ALIAS456\"},\"checks\":[{\"check_name\":\"health_endpoint\",\"subject\":\"/api/health\",\"status\":\"PASSED\",\"response_time_ms\":145,\"details\":null},{\"check_name\":\"auth_token\",\"subject\":\"/api/auth/token\",\"status\":\"PASSED\",\"response_time_ms\":312,\"details\":null},{\"check_name\":\"chat_completion\",\"subject\":\"/api/v1/chat/completions\",\"status\":\"FAILED\",\"response_time_ms\":5023,\"details\":\"ReadTimeoutError: Read timed out after 5000ms waiting for downstream LLM provider response.\"},{\"check_name\":\"embeddings\",\"subject\":\"/api/v1/embeddings\",\"status\":\"SKIPPED\",\"response_time_ms\":null,\"details\":\"Skipped due to preceding chat_completion failure.\"},{\"check_name\":\"models_list\",\"subject\":\"/api/v1/models\",\"status\":\"PASSED\",\"response_time_ms\":89,\"details\":null}],\"root_cause_analysis\":[{\"check_name\":\"chat_completion\",\"analysis\":\"Connection timeout to downstream LLM provider (Azure OpenAI endpoint). The request exceeded the 5000ms read timeout threshold. This indicates either provider-side latency or network connectivity issues between the EKS cluster and the Azure OpenAI endpoint.\"}],\"reference\":\"https://acn-reinvention-ai.atlassian.net/wiki/spaces/RIAI/pages/170786829/Public+API+Sanity+Test+Cases\",\"disclaimer\":\"This report was automatically generated and analyzed by an AWS GenAI Agent (Agent: anthropic.claude-sonnet-4-20250514-v1:0).\"}"
    }
  ]
}
```

### Step 12: Create IAM Role for Bedrock Agent

Create role:
- Name: env_monitor_agent_prod

Add tags:
- Purpose: Env Monitor
- CreatedBy: carsten.brixius

Add inline policy BedrockInvokeModel:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AmazonBedrockAgentInferenceProfilesCrossRegionPolicyProd",
      "Effect": "Allow",
      "Action": [
        "bedrock:InvokeModel",
        "bedrock:InvokeModelWithResponseStream",
        "bedrock:GetInferenceProfile",
        "bedrock:GetFoundationModel"
      ],
      "Resource": [
        "arn:aws:bedrock:us-east-1:787673060237:inference-profile/us.anthropic.claude-3-5-haiku-20241022-v1:0",
        "arn:aws:bedrock:us-east-1:787673060237:inference-profile/anthropic.claude-3-5-haiku-20241022-v1:0",
        "arn:aws:bedrock:us-east-1:787673060237:inference-profile/us.anthropic.claude-3-7-sonnet-20250219-v1:0",
        "arn:aws:bedrock:*::foundation-model/anthropic.claude-3-7-sonnet-20250219-v1:0",
        "arn:aws:bedrock:*::foundation-model/anthropic.claude-3-5-haiku-20241022-v1:0",
        "arn:aws:bedrock:*::foundation-model/anthropic.claude-3-5-sonnet-20240620-v1:0",
        "arn:aws:bedrock:*::foundation-model/anthropic.claude-3-sonnet-20240229-v1:0",
        "arn:aws:bedrock:*::foundation-model/anthropic.claude-sonnet-4-20250514-v1:0",
        "arn:aws:bedrock:*:787673060237:inference-profile/us.anthropic.claude-sonnet-4-20250514-v1:0",
        "arn:aws:bedrock:*:787673060237:inference-profile/eu.anthropic.claude-sonnet-4-20250514-v1:0",
        "arn:aws:bedrock:*:787673060237:inference-profile/us.anthropic.claude-sonnet-4-5-20250929-v1:0",
        "arn:aws:bedrock:*:787673060237:inference-profile/eu.anthropic.claude-sonnet-4-5-20250929-v1:0",
        "arn:aws:bedrock:*:787673060237:inference-profile/global.anthropic.claude-sonnet-4-5-20250929-v1:0",
        "arn:aws:bedrock:*::foundation-model/anthropic.claude-sonnet-4-5-20250929-v1:0",
        "arn:aws:bedrock:us-east-1:787673060237:inference-profile/us.amazon.nova-lite-v1:0",
        "arn:aws:bedrock:*::foundation-model/amazon.nova-lite-v1:0",
        "arn:aws:bedrock:us-east-1:787673060237:inference-profile/eu.amazon.nova-pro-v1:0",
        "arn:aws:bedrock:*::foundation-model/amazon.nova-pro-v1:0"
      ]
    }
  ]
}
```
Note: Replace <AWS_region> and <AWS_account_ID> placeholders with project specific AWS account details.


Trust policy:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AllowAccessToBedrockAgentcore",
      "Effect": "Allow",
      "Principal": {
        "Service": "bedrock.amazonaws.com"
      },
      "Action": "sts:AssumeRole"
    }
  ]
}
```

Reference execution role example:
- AmazonBedrockExecutionRoleForAgents_RC6S0AP0UI

### Step 13: Create Bedrock Agent env_monitor_agent_prod

Create agent:
- Name: env_monitor_agent_prod
- Service role: env_monitor_agent_prod
- Model: "US Anthropic Claude Sonnet 4.5" (see chapter 7 for manual instructions)
- Instructions: agent_instructions.txt

Add tags:
- Purpose: Env Monitor
- CreatedBy: carsten.brixius

Add action group #1 (email lambda):
- Action group name: action_send_email
- Existing Lambda function: env_email_prod
- Action group function: send_test_report_email

Configure parameters:
- Required: subject, email_body
- Optional: source, recipient, reply_to

Execution rule:
- send_test_report_email is called only when input field ses_email_enabled is true.

Add action group #2 (S3 lambda):
- Action group name: action_s3_write
- Existing Lambda function: env_s3_prod
- Action group function: save_results_to_s3

Configure parameters:
- Required: environment, results_json

Execution rule:
- save_results_to_s3 is called only when input field s3_results_enabled is true.

Finalize:
1. Save
2. Prepare
3. Create Alias

Output identifiers:
- Agent ID: 1YXAOVRRT8
- Alias ID: HYO4JOQSMI

Update env_monitor_prod environment variables with these values:
- DEFAULT_AGENT_ID=1YXAOVRRT8
- DEFAULT_AGENT_ALIAS_ID=HYO4JOQSMI

---

## 5. End-to-End Validation Checklist

1. Invoke env_email_prod with TestEmail payload and verify SES delivery.
2. Invoke env_s3_prod with ReportToS3 payload and verify object in S3 bucket.
3. Invoke env_monitor_prod with devops11 payload.
4. Confirm monitor logs show Bedrock invocation only when ses_email_enabled or s3_results_enabled is enabled.
5. Confirm Bedrock trace shows action group invocation of env_email_prod only when ses_email_enabled=true.
6. Confirm Bedrock trace shows action group invocation of env_s3_prod only when s3_results_enabled=true.
7. Confirm recipient receives final AI-generated report.
8. Confirm S3 bucket contains structured JSON report under monitoring-results/<environment>/.
9. Confirm optional SNS behavior when DEFAULT_SNS_ENABLED=true.

---

## 6. Operations and Best Practices

1. Keep IAM permissions as narrow as possible after initial rollout.
2. Add CloudWatch alarms for Lambda errors, timeout spikes, and scheduler failures.
3. Use structured correlation IDs across monitor and email Lambdas for tracing.
4. Keep Bedrock Agent ID and Alias ID synchronized with monitor Lambda environment variables.
5. Re-verify SES identities when sender/recipient addresses change.
6. For multi-environment rollout, replicate scheduler + payload per environment.

---

## 7. Update bedrock model via cmd line

Sample request to update bedrock model to Claude Sonnet 4.5:

```Shell
aws bedrock-agent update-agent --agent-id 1YXAOVRRT8 --agent-name "env_monitor_agent_prod" --foundation-model "us.anthropic.claude-sonnet-4-5-20250929-v1:0" --region us-east-1 --agent-resource-role-arn arn:aws:iam::787673060237:role/env_monitor_agent_prod
```