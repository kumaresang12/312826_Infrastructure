---
post_title: "LLM Observability CloudWatch Dashboard Runbook"
author1: "RI.AI SRE DevOps Team"
post_slug: "llm-observability-dashboard"
post_date: "2026-04-21"
summary: "Step-by-step guide to create a CloudWatch dashboard for monitoring Bedrock LLM invocations, token usage, latency, errors, and invocation logs."
---

## Purpose

Create a CloudWatch dashboard that provides visibility into
LLM usage across the RIAI platform via Amazon Bedrock:

- Invocation volume, latency, and errors (CloudWatch Metrics)
- Token consumption by model (CloudWatch Metrics)
- Quota usage and throttling (CloudWatch Metrics)
- Invocation details, large prompts, and failures (Logs Insights)

The dashboard uses `SEARCH` expressions to auto-discover all
active Bedrock models — no hardcoded ModelIds.

## Prerequisites

- AWS CLI v2 installed and authenticated
- Permissions: `cloudwatch:PutDashboard`, `logs:StartQuery`, `logs:GetQueryResults`
- Bedrock Model Invocation Logging enabled (see [Bedrock Invocation Logging runbook](bedrock-invocation-logging.md))
- Log group: `/aws/bedrock/model-invocations` in `us-east-1`

## Resource Naming

| Resource | Name Pattern | Example |
|----------|-------------|---------|
| Dashboard | `{account}-riai-llm-observability` | `sandbox-riai-llm-observability` |
| Log Group | `/aws/bedrock/model-invocations` | (shared per account) |

Example: [CloudWatch Dashboard](https://us-east-1.console.aws.amazon.com/cloudwatch/home?region=us-east-1#dashboards/dashboard/sandbox-riai-llm-observability)

## Step 1 — Verify Bedrock Metrics Are Available

```powershell
aws cloudwatch list-metrics --namespace AWS/Bedrock --metric-name Invocations --region us-east-1 --query "Metrics[].Dimensions[?Name=='ModelId'].Value[]"
```

This returns the list of active ModelIds. If empty, no Bedrock
calls have been made yet.

## Step 2 — Create/Update the Dashboard

The full dashboard definition is maintained in
[llm-observability-dashboard.json](llm-observability-dashboard.json)
alongside this runbook. Each `put-dashboard` call replaces the
entire dashboard.

```powershell
aws cloudwatch put-dashboard --dashboard-name <account>-riai-llm-observability --dashboard-body file://docs/runbooks/llm-observability-dashboard.json --region us-east-1
```

## Row 1 — At-a-Glance (Single Value Sparklines)

The top row shows 6 single-value widgets with sparklines for
quick health assessment. All use `SEARCH` expressions to
aggregate across all models automatically.

| Widget | Metric | Aggregation | Why |
|--------|--------|-------------|-----|
| Total Invocations | `Invocations` | SUM across models | Overall call volume |
| Latency p95 (ms) | `InvocationLatency` | AVG of p95 per model | Response time health |
| Input Tokens | `InputTokenCount` | SUM across models | Prompt token consumption |
| Output Tokens | `OutputTokenCount` | SUM across models | Generation token consumption |
| Throttles | `InvocationThrottles` | SUM across models | Rate limit pressure |
| Success Rate % | `Invocations / (Invocations + ClientErrors + ServerErrors) * 100` | Calculated | Overall success rate — full width |

### SEARCH Expression Notes

All sparkline widgets use `SEARCH('{AWS/Bedrock,ModelId} MetricName="...", 'Sum', 300)`
to auto-discover models. Two patterns were needed:

- **Aggregation**: `SUM(FILL(e1,0))` — `FILL` is required before `SUM`
  because SEARCH returns sparse time series per model. Without `FILL`,
  `SUM` returns empty.
- **Missing metrics**: For metrics that may have no data (e.g. Throttles
  when no throttling occurs), the expression
  `SUM(FILL(e1,0)) + 0 * SUM(FILL(e0,0))` borrows timestamps from a
  metric that always has data (Invocations), forcing the result to 0
  instead of null.

## Row 2 — Invocations & Latency (Time Series)

Three time-series widgets showing per-model breakdown. All use
`SEARCH` expressions so new models appear automatically.

| Widget | Metric | Statistic | Notes |
|--------|--------|-----------|-------|
| Invocation Count by Model | `Invocations` | Sum | One line per ModelId |
| Invocation Latency by Model | `InvocationLatency` | p95 (p50/p99 toggleable) | Response time distribution |
| Time to First Token by Model | `TimeToFirstToken` | p95 | Streaming responsiveness — only populated for ConverseStream/InvokeModelWithResponseStream |

## Row 3 — Tokens & Errors (Time Series)

| Widget | Metric | Statistic | Notes |
|--------|--------|-----------|-------|
| Input Tokens by Model | `InputTokenCount` | Sum | Which models consume the most prompt tokens |
| Output Tokens by Model | `OutputTokenCount` | Sum | Which models generate the most output |
| Errors & Throttles | `InvocationClientErrors`, `InvocationServerErrors`, `InvocationThrottles` | Sum | Stacked — all error types in one view |

## Row 4 — Quota Usage (Time Series)

| Widget | Metric | Statistic | Notes |
|--------|--------|-----------|-------|
| Estimated TPM Quota Usage by Model | `EstimatedTPMQuotaUsage` | Sum | Full-width — shows how close each model is to its tokens-per-minute rate limit |

## Row 5 — Invocation Logs (Logs Insights)

These widgets query the `/aws/bedrock/model-invocations` log group
directly. They require Bedrock Model Invocation Logging to be enabled.

| Widget | Type | Query/Metric | Notes |
|--------|------|-------------|-------|
| Recent Invocations | Log Table | `fields @timestamp, modelId, input.inputTokenCount, output.outputTokenCount \| sort @timestamp desc \| limit 20` | Live feed of the last 20 calls |
| Top Models by Total Tokens | Log Bar | `stats sum(input.inputTokenCount + output.outputTokenCount) as totalTokens by modelId \| sort totalTokens desc` | Which models consume the most tokens overall |
| Token Distribution per Request by Model | Log Table | `stats count(*) as requests, avg(...) as avgIn, max(...) as maxIn, avg(...) as avgOut, max(...) as maxOut by modelId` | Full breakdown — count, avg, max per model |
| Avg Tokens per Request by Model | Log Bar | `stats avg(input.inputTokenCount) as avgInput, avg(output.outputTokenCount) as avgOutput by modelId` | Average prompt/response size per model |
| Avg Latency per Model (ms) | Metric Bar | `InvocationLatency` Average via SEARCH | Full-width — latency is not in log entries, only available as a CloudWatch metric |

### Log Field Names

Bedrock invocation log fields are nested — not top-level:
- `input.inputTokenCount` (not `inputTokenCount`)
- `output.outputTokenCount` (not `outputTokenCount`)
- `modelId` — full ARN including inference profile
- `identity.arn` — the IAM caller (IRSA role, IAM user, etc.)

## Row 6 — Large Prompts & Errors (Logs Insights)

| Widget | Type | Query | Notes |
|--------|------|-------|-------|
| Large Prompts (>2000 input tokens) | Table | `filter input.inputTokenCount > 2000 \| fields @timestamp, modelId, input.inputTokenCount, output.outputTokenCount \| sort inputTokens desc \| limit 20` | Identifies oversized prompts eating tokens |
| Failed Invocations | Table | `filter ispresent(errorCode) \| fields @timestamp, modelId, errorCode, requestId \| sort @timestamp desc \| limit 20` | Errors with code and requestId for tracing — no `errorMessage` field exists in Bedrock logs |

## Saved Queries

22 pre-built Logs Insights queries are saved in the account,
accessible from CloudWatch → Logs Insights → Saved Queries.
Created via `aws logs put-query-definition`.

### Cross-Model (7 queries)

| Name | Purpose |
|------|---------|
| `bedrock/all/recent-invocations` | Latest 50 calls across all models |
| `bedrock/all/errors-by-model` | Error breakdown — which models fail and why |
| `bedrock/all/hourly-usage` | Hourly usage trends per model |
| `bedrock/all/large-prompts` | Prompts with >2000 input tokens |
| `bedrock/all/top-callers` | Who's calling Bedrock the most (by identity.arn) |
| `bedrock/all/slow-requests` | Requests taking >10s |
| `bedrock/all/success-rate` | Overall success rate % |

### Per-Model (3 queries × 5 models)

Each model has `all`, `errors`, and `token-stats` queries using
`like` patterns so they match without hardcoding full ARNs.

| Model | Pattern | Queries |
|-------|---------|---------|
| Claude Sonnet 4.5 | `claude-sonnet-4-5` | `all`, `errors`, `token-stats` |
| Claude Haiku 4.5 | `claude-haiku-4-5` | `all`, `errors`, `token-stats` |
| Claude Sonnet 3.7 | `claude-3-7-sonnet` | `all`, `errors`, `token-stats` |
| Qwen 3 | `qwen3-next` | `all`, `errors`, `token-stats` |
| Cohere Embed | `cohere.embed` | `all`, `errors`, `token-stats` |

### Adding Queries for New Models

```powershell
aws logs put-query-definition --name "bedrock/<model>/all" --log-group-names "/aws/bedrock/model-invocations" --query-string "filter modelId like '<pattern>' | fields @timestamp, input.inputTokenCount as inputTokens, output.outputTokenCount as outputTokens, errorCode | sort @timestamp desc | limit 50" --region us-east-1
aws logs put-query-definition --name "bedrock/<model>/errors" --log-group-names "/aws/bedrock/model-invocations" --query-string "filter modelId like '<pattern>' and ispresent(errorCode) | fields @timestamp, errorCode, requestId | sort @timestamp desc" --region us-east-1
aws logs put-query-definition --name "bedrock/<model>/token-stats" --log-group-names "/aws/bedrock/model-invocations" --query-string "filter modelId like '<pattern>' | stats count(*) as calls, avg(input.inputTokenCount) as avgIn, max(input.inputTokenCount) as maxIn, avg(output.outputTokenCount) as avgOut, max(output.outputTokenCount) as maxOut" --region us-east-1
```
