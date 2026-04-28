# Component API Sanity Checks

Automated health/availability checks for RI.AI platform components.  
These checks are designed to be reusable across GitHub Actions workflows, monitoring Lambdas, and local manual validation.

## Components

| Component | Script | Health Endpoint | Auth | Test Case |
|-----------|--------|-----------------|------|-----------|
| **Tools API** | `tools_api/tools_api_sanity.py` | `GET /health` | None (public) | TC-PUB-TOOLS-API-001 |
| **Enterprise Memory** | `enterprise_memory/enterprise_memory_sanity.py` | `GET /` | None (public) | TC-PUB-EM-001 |

## How to Run Locally

### Prerequisites

- Python 3.10+
- Network access to the target environment (external URL or `kubectl port-forward`)
- No additional pip packages required (stdlib only)

### Tools API

```bash
# Via external ALB URL
export REGION_NAME="us-east-1"
export ENVIRONMENT_NAME="demo01"
export TOOLS_API_ENDPOINT="https://demo01.riai-le.accenture.com/riai/tools"
python .github/scripts/tools_api/tools_api_sanity.py

# Via kubectl port-forward (default localhost:8000)
kubectl port-forward svc/tools-api 8000:8000 -n tools &
export TOOLS_API_ENDPOINT="http://127.0.0.1:8000"
python .github/scripts/tools_api/tools_api_sanity.py
```

### Enterprise Memory

```bash
# Via external ALB URL
export REGION_NAME="us-east-1"
export ENVIRONMENT_NAME="demo01"
export ENTERPRISE_MEMORY_ENDPOINT="https://demo01.riai-le.accenture.com/riai/enterprise-memory"
python .github/scripts/enterprise_memory/enterprise_memory_sanity.py

# Via kubectl port-forward
kubectl port-forward svc/enterprise-memory-app 8000:8000 -n enterprise-memory &
export ENTERPRISE_MEMORY_ENDPOINT="http://127.0.0.1:8000"
python .github/scripts/enterprise_memory/enterprise_memory_sanity.py
```

## Environment Variables

| Variable | Component | Default | Description |
|----------|-----------|---------|-------------|
| `TOOLS_API_ENDPOINT` | Tools API | `http://127.0.0.1:8000` | Base URL (external ALB or localhost) |
| `TOOLS_API_CONNECTION_TIMEOUT` | Tools API | `15` | HTTP timeout in seconds |
| `ENTERPRISE_MEMORY_ENDPOINT` | Enterprise Memory | `http://127.0.0.1:8000` | Base URL (external ALB or localhost) |
| `ENTERPRISE_MEMORY_CONNECTION_TIMEOUT` | Enterprise Memory | `15` | HTTP timeout in seconds |
| `REGION_NAME` | Both | `unknown-region` | AWS region for logging context |
| `ENVIRONMENT_NAME` | Both | `unknown-environment` | Environment name for logging context |

## Expected Successful Output

### Tools API

```
================================================================================
Environment: demo01 | Cloud: AWS | Region: us-east-1
Component: TOOLS-API | Test: https://demo01.riai-le.accenture.com/riai/tools
================================================================================
Running sanity script for 'TOOLS-API' ...
===> [TC-PUB-TOOLS-API-001] Checking TOOLS-API health at https://demo01.riai-le.accenture.com/riai/tools/health <===
--> TOOLS-API health check passed (Response time: 123 ms)
====================               TOOLS-API                ====================
| TC-PUB-TOOLS-API-001 : Health Check -> PASSED [123 ms] [endpoint=.../health; status=healthy; region=US-EAST]
| Overall sanity check for component 'TOOLS-API': PASSED
================================================================================
```

### Enterprise Memory

```
================================================================================
Environment: demo01 | Cloud: AWS | Region: us-east-1
Component: ENTERPRISE-MEMORY | Test: https://demo01.riai-le.accenture.com/riai/enterprise-memory
================================================================================
Running sanity script for 'ENTERPRISE-MEMORY' ...
===> [TC-PUB-EM-001] Checking ENTERPRISE-MEMORY availability at .../enterprise-memory/ <===
--> ENTERPRISE-MEMORY root endpoint check passed (Response time: 150 ms)
====================           ENTERPRISE-MEMORY            ====================
| TC-PUB-EM-001 : Root Endpoint Check -> PASSED [150 ms] [endpoint=.../enterprise-memory/; status=healthy]
| Overall sanity check for component 'ENTERPRISE-MEMORY': PASSED
================================================================================
```

## GitHub Actions Workflow

Both checks are integrated into the `All AWS Check Availability Workflow`:

1. Go to **Actions** → **All AWS Check Availability Workflow**
2. Click **Run workflow**
3. Select target environment (e.g., `devops15`)
4. Enable **Check Tools API availability** and/or **Check Enterprise Memory availability**
5. Click **Run workflow**

The checks use the external ALB URL pattern `https://<env>.riai-le.accenture.com/riai/<component>/...` — no port-forwarding or Kubernetes prerequisites needed.
- Tools API: `GET /riai/tools/health`
- Enterprise Memory: `GET /riai/enterprise-memory/` (root — `/health` may require auth)

## Bruno Collections (Manual Testing)

Bruno request collections are available for manual testing in a GUI:

| Collection | Path |
|------------|------|
| Tools API | `.github/api_testing/ri.ai_tools_api/` |
| Enterprise Memory | `.github/api_testing/ri.ai_enterprise_memory/` |

### Setup

1. Install [Bruno](https://www.usebruno.com/)
2. Open the collection folder in Bruno
3. Select the `demo01` environment (or create a new one for your target env)
4. Run the health check request

## Validation Details

### Tools API

- **Primary check:** HTTP 200 + JSON body with `{"status": "healthy"}`
- **Secondary check:** `region` field (non-fatal warning if mismatched)
- **Expected response:** `{"status": "healthy", "region": "US-EAST"}`

### Enterprise Memory

- **Primary check:** HTTP 200 + non-empty response body via `GET /` (root endpoint)
- **Secondary check:** If JSON with `status` field, must be one of: `healthy`, `ok`, `up`
- **Why GET / instead of /health?** The `/health` endpoint may require authentication and can return 401. The root endpoint is publicly accessible.
- **Body validation note:** Response format has not been formally stabilised; validation is intentionally lenient to avoid false negatives from schema changes

## Current Limitations & TODO

- **Public endpoints only:** Only unauthenticated endpoints are tested (Tools API `/health`, Enterprise Memory `/`).
- **Keycloak audience claim issue:** Keycloak-generated access tokens currently lack the expected audience claim, which causes 401 responses on protected endpoints. This blocks authenticated endpoint testing, including Enterprise Memory `/health`.
- **TODO:** Add authenticated checks (including Enterprise Memory `/health`) after the Keycloak client configuration is fixed (audience mapper).
- **TODO:** Validate additional Enterprise Memory response fields once the health schema is stabilised.
- **TODO:** Add checks for additional Tools API endpoints (e.g., tool listing) once public/stable endpoints are confirmed.
