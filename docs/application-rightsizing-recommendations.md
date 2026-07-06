---
post_title: "Application-Owned Workloads — Right-Sizing Recommendations"
author1: "RI.AI SRE DevOps Team"
post_slug: "application-rightsizing-recommendations"
microsoft_alias: ""
featured_image: ""
categories: []
tags: ["kubernetes", "right-sizing", "cost-optimization", "eks", "applications"]
ai_note: "AI-assisted creation"
summary: "Right-sizing recommendations for application-owned Kubernetes workloads not managed by the infrastructure IaC repo. Intended for sharing with product/application teams."
post_date: "2026-04-08"
---

## Overview

This report covers workloads deployed by application teams that are not managed through the infrastructure IaC repository. These recommendations are based on audits of dev01-riai-eks and devops11-riai-eks clusters.

The SRE/DevOps team cannot action these changes directly. This report should be shared with the respective product teams for implementation.

Source data: `docs/dev01-k8s-resource-rightsizing-report.md` and `docs/devops11-k8s-resource-rightsizing-report.md`

## Cross-Environment Usage Comparison

| Workload | Req CPU | dev01 Avg CPU (m) | dev01 CPU Util % | devops11 Avg CPU (m) | devops11 CPU Util % | Req Mem | dev01 Avg Mem (Mi) | dev01 Mem Util % | devops11 Avg Mem (Mi) | devops11 Mem Util % |
|----------|---------|-------------------|-----------------|---------------------|--------------------|---------|--------------------|-----------------|----------------------|---------------------|
| canvas/canvas-backend | 100m | 1.98 | 2% | 1.57 | 2% | 256Mi | 154.4 | 60% | 263 | 103% |
| canvas/canvas-web | 50m | 0.04 | 0.1% | 0.04 | 0.1% | 64Mi | 7.9 | 12% | 8 | 13% |
| enterprise-memory/app | 250m | 52.11 | 21% | 62.8 | 25% | 512Mi | 461 | 90% | 617.6 | 121% |
| golden-fastapi/template | 100m | 1.65 | 2% | 1.68 | 2% | 128Mi | 83.5 | 65% | 87.4 | 68% |
| integration-hub/api | 1000m | 3.69 | 0.4% | 0.81 | 0.1% | 1024Mi | 161 | 16% | 154.7 | 15% |
| integration-hub-v3 or vs | 1000m/100m* | 1.09 | 0.1%/1% | 4.49 | 4% | 1024Mi/256Mi* | 153.8 | 15%/60% | 55 | 21% |
| security-api/security-api | 250m | 2.08 | 1% | 2.26 | 1% | 256Mi | 46.8 | 18% | 46.9 | 18% |
| tools/tools-api | 250m | 1.14 | 0.5% | 1.23 | 0.5% | 512Mi | 82.9 | 16% | 84 | 16% |
| tools/tools-mcp-server | 250m | 1.2 | 0.5% | 1.2 | 0.5% | 512Mi | 184.9 | 36% | 599.6 | 117% |

\* Different resource config between dev01 (integration-hub-v3: 1/1Gi) and devops11 (integration-hub-vs: 100m/256Mi).

### devops11-only workloads

| Workload | Req CPU | Avg CPU (m) | CPU Util % | Req Mem | Avg Mem (Mi) | Mem Util % |
|----------|---------|-------------|-----------|---------|--------------|-----------|
| codecomplianceasset | 250m | 0.94 | 0.4% | 512Mi | 112.4 | 22% |
| jegapoc/agent-* (×7) | 1 each | ~0.6 each | 0.1% | 2Gi each | ~101Mi each | 5% |
| marketplace/neumpapi | 1000m | 4.46 | 0.4% | 1024Mi | 572.1 | 56% |
| marketplace/neumpui | 500m | 0.01 | 0% | 512Mi | 43 | 8% |
| marketplace/imagegen | 500m | 0.89 | 0.2% | 512Mi | 153.1 | 30% |
| marketplace/helmgen-stream | 250m | 3.29 | 1% | 64Mi | 202 | 316% |
| marketplace/mcpscm | 50m | 11.29 | 23% | 100Mi | 97.1 | 97% |
| marketplace/databasemcp | 100m | 1.07 | 1% | 128Mi | 71.2 | 56% |
| marketplace/security-agent | 250m | 1.04 | 0.4% | 512Mi | 79 | 15% |

## Classification Summary

### Under-Provisioned (utilization > 90% — fix immediately)

| Workload | Resource | Worst Util % | Environments |
|----------|----------|-------------|-------------|
| enterprise-memory/app | Memory | 121% | Both |
| canvas/canvas-backend | Memory | 103% | devops11 |
| tools/tools-mcp-server | Memory | 117% | devops11 |
| marketplace/helmgen-stream | Memory | 316% | devops11 |
| marketplace/mcpscm | Memory | 97% | devops11 |

### Over-Provisioned (utilization < 30% — reduce)

| Workload | Resource | Worst Util % | Environments |
|----------|----------|-------------|-------------|
| canvas/canvas-web | CPU | 0.1% | Both |
| canvas/canvas-web | Memory | 13% | Both |
| integration-hub/api | CPU | 0.4% | Both |
| integration-hub/api | Memory | 16% | Both |
| security-api/security-api | CPU | 1% | Both |
| security-api/security-api | Memory | 18% | Both |
| tools/tools-api | CPU | 0.5% | Both |
| tools/tools-api | Memory | 16% | Both |
| tools/tools-mcp-server | CPU | 0.5% | Both |
| jegapoc/agent-* (×7) | CPU | 0.1% | devops11 |
| jegapoc/agent-* (×7) | Memory | 5% | devops11 |
| codecomplianceasset | CPU | 0.4% | devops11 |
| codecomplianceasset | Memory | 22% | devops11 |
| marketplace/neumpui | CPU | 0% | devops11 |
| marketplace/neumpui | Memory | 8% | devops11 |
| marketplace/imagegen | CPU | 0.2% | devops11 |
| marketplace/security-agent | CPU | 0.4% | devops11 |
| marketplace/security-agent | Memory | 15% | devops11 |
| marketplace/neumpapi | CPU | 0.4% | devops11 |
| golden-fastapi/template | CPU | 2% | Both |
| canvas/canvas-backend | CPU | 2% | Both |
| enterprise-memory/app | CPU | 25% | Both |

### Right-Sized (utilization 30%-70%)

| Workload | Resource | Util % Range | Environments |
|----------|----------|-------------|-------------|
| canvas/canvas-backend | Memory | 60% | dev01 |
| golden-fastapi/template | Memory | 65-68% | Both |
| marketplace/neumpapi | Memory | 56% | devops11 |
| marketplace/databasemcp | Memory | 56% | devops11 |
| tools/tools-mcp-server | Memory | 36% | dev01 |
| marketplace/imagegen | Memory | 30% | devops11 |

### Needs Configuration (no requests/limits defined)

| Workload | Team | Avg CPU (m) | Avg Mem (Mi) |
|----------|------|-------------|--------------|
| marketplace/neumpmcp | Marketplace | 9.89 | 509 |
| marketplace/a2avalidator | Marketplace | 1.91 | 197 |
| marketplace/codecompliance | Marketplace | 1.07 | 87 |
| marketplace/codestructure | Marketplace | 1.07 | 87 |
| marketplace/milvus-mcp | Marketplace | 1.51 | 131 |
| marketplace/objectstoremcp | Marketplace | 10.73 | 101 |
| marketplace/rai-agent | Marketplace | 4.74 | 306 |
| marketplace/secretstoremcp | Marketplace | 10.68 | 100 |
| enterprise-memory/kafka-consumer-1 | Enterprise Memory | N/A | N/A |

## Sizing Methodology

All recommendations use consistent utilization targets:

- **CPU requests**: target ~50% average utilization (request = 2× avg usage, rounded to clean value: 10m, 25m, 50m, 100m, 250m, 500m, 1)
- **Memory requests**: target ~60% average utilization (request = 1.7× avg usage, rounded up to nearest multiple of 64Mi)
- **CPU limits**: target max usage at ~50% of limit (limit = 2× max usage, rounded to clean value)
- **Memory limits**: target max usage at ~60% of limit (limit = 1.7× max usage, rounded up to nearest multiple of 64Mi)
- **Minimums**: 10m CPU request, 64Mi memory request

This approach was chosen because:
- CPU is compressible (throttling, not killing), so 50% avg utilization gives enough burst headroom
- Memory is not compressible (OOM kill), so 60% avg utilization provides a safety margin
- Using the max usage for limits ensures peaks are accommodated without throttling/OOM
- These are dev/sandbox environments; production should be re-evaluated with production traffic patterns

## Recommendations by Namespace

### canvas

| Workload | Avg CPU (m) | Max CPU (m) | Avg Mem (Mi) | Max Mem (Mi) | Rec Req CPU | Rec Req Mem | Rec Lim CPU | Rec Lim Mem |
|----------|-------------|-------------|--------------|--------------|-------------|-------------|-------------|-------------|
| canvas-backend | 2 | 184 | 263 | 409 | 10m | 448Mi | 500m | 704Mi |
| canvas-web | 0.04 | 2.8 | 8 | 12 | 10m | 64Mi | 10m | 64Mi |

Notes: canvas-backend is bursty on CPU (avg 2m, max 184m). Mem 263Mi → req 448Mi (1.7×263=447, round up to 448=7×64). Max 409Mi → lim 704Mi (1.7×409=695, round up to 704=11×64). canvas-web uses minimums.

### enterprise-memory

| Workload | Avg CPU (m) | Max CPU (m) | Avg Mem (Mi) | Max Mem (Mi) | Rec Req CPU | Rec Req Mem | Rec Lim CPU | Rec Lim Mem |
|----------|-------------|-------------|--------------|--------------|-------------|-------------|-------------|-------------|
| enterprise-memory-app (app) | 63 | 309 | 618 | 1033 | 250m | 1088Mi | 1 | 1792Mi |
| enterprise-memory-app (kafka-consumer-1) | N/A | N/A | N/A | N/A | 10m | 64Mi | 25m | 128Mi |

Notes: App mem 618Mi → req 1088Mi (1.7×618=1051, round up to 1088=17×64). Max 1033Mi → lim 1792Mi (1.7×1033=1756, round up to 1792=28×64). kafka-consumer-1 has no usage data, using minimums.

### golden-fastapi

| Workload | Avg CPU (m) | Max CPU (m) | Avg Mem (Mi) | Max Mem (Mi) | Rec Req CPU | Rec Req Mem | Rec Lim CPU | Rec Lim Mem |
|----------|-------------|-------------|--------------|--------------|-------------|-------------|-------------|-------------|
| golden-fastapi-template | 1.7 | 2.3 | 87 | 88 | 10m | 192Mi | 10m | 192Mi |

Notes: Mem 87Mi → req 192Mi (1.7×87=148, round up to 192=3×64). Max 88Mi → lim 192Mi (1.7×88=150, round up to 192=3×64).

### integration-hub

| Workload | Avg CPU (m) | Max CPU (m) | Avg Mem (Mi) | Max Mem (Mi) | Rec Req CPU | Rec Req Mem | Rec Lim CPU | Rec Lim Mem |
|----------|-------------|-------------|--------------|--------------|-------------|-------------|-------------|-------------|
| integration-hub (api) | 3.7 | 37 | 161 | 229 | 10m | 320Mi | 100m | 448Mi |
| integration-hub-v3/vs (api) | 4.5 | 78 | 154 | 172 | 10m | 320Mi | 250m | 320Mi |

Notes: integration-hub mem 161Mi → req 320Mi (1.7×161=274, round up to 320=5×64). Lim: 1.7×229=389 → 448Mi (7×64). v3/vs mem 154Mi → req 320Mi (1.7×154=262, round up to 320=5×64). v3/vs is bursty on CPU (max 78m).

### jegapoc (devops11 only)

| Workload | Avg CPU (m) | Max CPU (m) | Avg Mem (Mi) | Max Mem (Mi) | Rec Req CPU | Rec Req Mem | Rec Lim CPU | Rec Lim Mem |
|----------|-------------|-------------|--------------|--------------|-------------|-------------|-------------|-------------|
| agent-* (×7 agents) | 0.6 each | 1.7 each | 101 each | 105 each | 10m each | 192Mi each | 10m each | 192Mi each |

Notes: 7 agents × current 1CPU/2Gi = 7 CPUs / 14Gi reserved. With new values: 7 × 10m/192Mi = 70m / 1344Mi. Savings: 6930m CPU / 12992Mi mem.

### codecomplianceasset (devops11 only)

| Workload | Avg CPU (m) | Max CPU (m) | Avg Mem (Mi) | Max Mem (Mi) | Rec Req CPU | Rec Req Mem | Rec Lim CPU | Rec Lim Mem |
|----------|-------------|-------------|--------------|--------------|-------------|-------------|-------------|-------------|
| codecomplianceasset | 0.94 | 1.3 | 112 | 112 | 10m | 192Mi | 10m | 192Mi |

Notes: Mem 112Mi → req 192Mi (1.7×112=190, round up to 192=3×64).

### marketplace (devops11 only)

| Workload | Avg CPU (m) | Max CPU (m) | Avg Mem (Mi) | Max Mem (Mi) | Rec Req CPU | Rec Req Mem | Rec Lim CPU | Rec Lim Mem |
|----------|-------------|-------------|--------------|--------------|-------------|-------------|-------------|-------------|
| neumpapi | 4.5 | 120 | 572 | 752 | 10m | 1024Mi | 250m | 1280Mi |
| neumpui | 0.01 | 5.1 | 43 | 54 | 10m | 128Mi | 10m | 128Mi |
| imagegen | 0.89 | 1.2 | 153 | 160 | 10m | 320Mi | 10m | 320Mi |
| helmgen-stream | 3.3 | 3.7 | 202 | 204 | 10m | 384Mi | 10m | 384Mi |
| mcpscm | 11.3 | 13 | 97 | 100 | 25m | 192Mi | 25m | 192Mi |
| databasemcp-mcp-server | 1.1 | 14 | 71 | 74 | 10m | 128Mi | 50m | 128Mi |
| security-agent | 1 | 1.8 | 79 | 80 | 10m | 192Mi | 10m | 192Mi |
| neumpmcp | 9.9 | 78 | 509 | 770 | 25m | 896Mi | 250m | 1344Mi |
| a2avalidator | 1.9 | 62 | 197 | 208 | 10m | 384Mi | 250m | 384Mi |
| codecompliance | 1.1 | 1.2 | 87 | 89 | 10m | 192Mi | 10m | 192Mi |
| codestructure | 1.1 | 1.2 | 87 | 89 | 10m | 192Mi | 10m | 192Mi |
| milvus-mcp | 1.5 | 2 | 131 | 137 | 10m | 256Mi | 10m | 256Mi |
| objectstoremcp | 10.7 | 12.5 | 101 | 108 | 25m | 192Mi | 25m | 192Mi |
| rai-agent | 4.7 | 5.5 | 306 | 308 | 10m | 576Mi | 25m | 576Mi |
| secretstoremcp | 10.7 | 13 | 100 | 104 | 25m | 192Mi | 25m | 192Mi |

Notes: neumpapi mem 572Mi → req 1024Mi (1.7×572=972, round up to 1024=16×64). neumpmcp is bursty (max 78m CPU, max 770Mi mem). a2avalidator is bursty on CPU (max 62m).

### security-api

| Workload | Avg CPU (m) | Max CPU (m) | Avg Mem (Mi) | Max Mem (Mi) | Rec Req CPU | Rec Req Mem | Rec Lim CPU | Rec Lim Mem |
|----------|-------------|-------------|--------------|--------------|-------------|-------------|-------------|-------------|
| security-api | 2.3 | 3.1 | 47 | 48 | 10m | 128Mi | 10m | 128Mi |

Notes: Mem 47Mi → req 128Mi (1.7×47=80, round up to 128=2×64).

### tools

| Workload | Avg CPU (m) | Max CPU (m) | Avg Mem (Mi) | Max Mem (Mi) | Rec Req CPU | Rec Req Mem | Rec Lim CPU | Rec Lim Mem |
|----------|-------------|-------------|--------------|--------------|-------------|-------------|-------------|-------------|
| tools-api | 1.2 | 28 | 84 | 85 | 10m | 192Mi | 100m | 192Mi |
| tools-mcp-server | 1.2 | 517 | 600 | 664 | 10m | 1024Mi | 1 | 1152Mi |

Notes: tools-mcp-server is very bursty on CPU (avg 1.2m, max 517m). Mem 600Mi → req 1024Mi (1.7×600=1020, round up to 1024=16×64). Max 664Mi → lim 1152Mi (1.7×664=1129, round up to 1152=18×64).

## Key Observations

1. CPU is over-provisioned across all application workloads. Most use less than 5% of their CPU request.
2. The jegapoc namespace is the single largest waste: 7 CPUs and 14Gi reserved for workloads using almost nothing. Consider whether this PoC should remain deployed.
3. Enterprise Memory consistently exceeds its memory request across both environments. This is the most urgent fix.
4. The Marketplace namespace has the most workloads without any resource configuration (8 deployments). This should be addressed as a team-wide practice.
5. Memory is the more critical dimension — several workloads are under-provisioned on memory while being massively over-provisioned on CPU.

## How to Apply Changes

Resource requests and limits are set in the Kubernetes deployment manifests or Helm values for each application. Each team should:

1. Update their deployment YAML or Helm values with the recommended values
2. Deploy to a non-production environment first
3. Monitor for 1 week using `kubectl top pods` or CloudWatch Container Insights
4. Adjust if needed, then roll to production

For questions about this analysis, contact the SRE DevOps team. The methodology is documented in `docs/runbooks/k8s-resource-rightsizing.md`.
