# AWS Environment Monitor with Bedrock-Based Analysis and SES Report Delivery

## 1. Introduction

This document describes how to deploy an automated environment monitoring solution in AWS where:

1. A scheduled monitor Lambda runs API sanity tests.
2. The monitor Lambda sends test results to an Amazon Bedrock Agent for analysis.
3. The Bedrock Agent invokes an email Lambda action.
4. The email Lambda sends the final HTML report via Amazon SES to one or more recipients.
5. Optional fallback notifications are sent via Amazon SNS.

This architecture separates test execution, AI analysis, and notification delivery into independent components for better maintainability and operational clarity.

## 2. High-Level Architecture

```mermaid
flowchart LR
    A[EventBridge Scheduler] -->|Invoke| B[Monitor Lambda]
    B -->|bedrock:InvokeAgent| C[Bedrock Agent]
    C -->|Action Group: action_send_email| D[Email Lambda]
    D -->|ses:SendEmail| E[Amazon SES]
    E --> F[Recipients]

    B -. Optional fallback .-> G[SNS Topic]

    B --> H[CloudWatch Logs]
    D --> H
```

### Flow Summary

1. EventBridge Scheduler triggers env_monitor_prod with environment payload.
2. env_monitor_prod executes API checks and prepares test summary.
3. Lambda invokes env_monitor_agent_prod (Bedrock Agent) for report generation.
4. Bedrock Agent calls action_send_email action group on env_email_prod.
5. env_email_prod sends report through SES to recipients.
6. SNS can optionally be used for additional alerting.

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

Add Lambda resource-based policy statement:
- Statement ID: schedulerInvokeFunction
- Principal: scheduler.amazonaws.com
- Effect: Allow
- Action: lambda:InvokeFunction
- Conditions: None

Test payload example (devops11):

```json
{
  "environment_name": "devops11",
  "region_name": "us-east-1"
}
```

Note:
- source, recipient, and reply_to can also be passed in payload; if omitted, email Lambda defaults are used.

### Step 3: Configure SNS (Optional)

1. Create topic (or reuse existing), for example env_monitor.
2. Create email subscription(s) for intended recipients.
3. Confirm each subscription from recipient mailbox.
4. Set topic ARN in env_monitor_prod as DEFAULT_SNS_TOPIC_ARN.

### Step 4: Configure SES Identities

1. Create SES identities for sender, reply-to, and recipient addresses.
2. Complete verification for all identities.
3. Use verified emails in env_email_prod variables and/or runtime payload fields.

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
  "region_name": "us-east-1"
}
```

Notes:
- environment_name and region_name are optional but recommended.
- If omitted, env_monitor_prod uses its defaults.
- To monitor multiple environments, create one scheduler per environment/region pair.
- source, recipient, and reply_to may also be included in payload.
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

Add Lambda resource-based policy statement:
- Statement ID: agentsInvokeFunction
- Principal: bedrock.amazonaws.com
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

### Step 9: Create IAM Role for Bedrock Agent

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
        "arn:aws:bedrock:<AWS_region>:<AWS_account_ID>:inference-profile/us.anthropic.claude-3-5-haiku-20241022-v1:0",
        "arn:aws:bedrock:<AWS_region>:<AWS_account_ID>:inference-profile/anthropic.claude-3-5-haiku-20241022-v1:0",
        "arn:aws:bedrock:<AWS_region>:<AWS_account_ID>:inference-profile/us.anthropic.claude-3-7-sonnet-20250219-v1:0",
        "arn:aws:bedrock:*::foundation-model/anthropic.claude-3-7-sonnet-20250219-v1:0",
        "arn:aws:bedrock:*::foundation-model/anthropic.claude-3-5-haiku-20241022-v1:0",
        "arn:aws:bedrock:*::foundation-model/anthropic.claude-3-5-sonnet-20240620-v1:0"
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
        "Service": "bedrock-agentcore.amazonaws.com"
      },
      "Action": "sts:AssumeRole"
    }
  ]
}
```

Reference execution role example:
- AmazonBedrockExecutionRoleForAgents_RC6S0AP0UI

### Step 10: Create Bedrock Agent env_monitor_agent_prod

Create agent:
- Name: env_monitor_agent_prod
- Service role: env_monitor_agent_prod
- Model: Claude 3.7
- Instructions: agent_instructions.txt

Add tags:
- Purpose: Env Monitor
- CreatedBy: carsten.brixius

Add action group:
- Action group name: action_send_email
- Existing Lambda function: env_email_prod
- Action group function: send_test_report_email

Configure parameters:
- Required: subject, email_body
- Optional: source, recipient, reply_to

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
2. Invoke env_monitor_prod with devops11 payload.
3. Confirm monitor logs show successful Bedrock invocation.
4. Confirm Bedrock trace shows action group invocation of env_email_prod.
5. Confirm recipient receives final AI-generated report.
6. Confirm optional SNS behavior when DEFAULT_SNS_ENABLED=true.

---

## 6. Operations and Best Practices

1. Keep IAM permissions as narrow as possible after initial rollout.
2. Add CloudWatch alarms for Lambda errors, timeout spikes, and scheduler failures.
3. Use structured correlation IDs across monitor and email Lambdas for tracing.
4. Keep Bedrock Agent ID and Alias ID synchronized with monitor Lambda environment variables.
5. Re-verify SES identities when sender/recipient addresses change.
6. For multi-environment rollout, replicate scheduler + payload per environment.
