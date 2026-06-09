# Component API Sanity Checks

Automated health/availability checks for RI.AI platform components.  
These checks are designed to be reusable across GitHub Actions workflows, monitoring Lambdas, and local manual validation.

## Components

### API Sanity Checks (HTTP)

| Component | Script | Health Endpoint | Auth | Test Case |
|-----------|--------|-----------------|------|-----------|
| **Tools API** | `tools_api/tools_api_sanity.py` | `GET /health` | None (public) | TC-PUB-TOOLS-API-001 |
| **Enterprise Memory** | `enterprise_memory/enterprise_memory_sanity.py` | `GET /` | None (public) | TC-PUB-EM-001 |

### Kubernetes Component Validation Checks

These checks validate that the underlying Kubernetes resources are healthy **before** any HTTP-level test runs. They use the shared `KubernetesPrerequisiteChecks` framework from `utilities/k8s_prerequisite_checks.py`.

> **Important:** K8s validation and API sanity checks are different layers.
> K8s checks verify infrastructure resources (namespaces, deployments, pods, secrets);
> API checks verify that HTTP endpoints respond correctly.
> Both layers run independently.

| Component | Script | Namespace | Service | Default Port |
|-----------|--------|-----------|---------|--------------|
| **Tools API** | `tools_api/tools_api_k8s_prerequisites.py` | `tools` | `tools-api` | `8000` (configurable) |
| **Integration Hub** | `integration_hub/integration_hub_k8s_prerequisites.py` | `integration-hub` | `integration-hub` | `8000` (configurable) |
| **Enterprise Memory** | `enterprise_memory/enterprise_memory_k8s_prerequisites.py` | `enterprise-memory` | `enterprise-memory-app` | `8000` (configurable) |

Each K8s validation script checks (per resource: PASS / FAIL / WARN):

| # | Check | Behaviour |
|---|-------|-----------|
| 1 | Required environment variables | FAIL if missing |
| 2 | Namespace exists | FAIL if missing; stops remaining checks |
| 3 | Service exists | FAIL if missing |
| 4 | Service port | FAIL if expected port absent; lists available ports if env var is unset |
| 5 | Service endpoints | FAIL if no backing endpoints |
| 6 | Deployment exists, replicas ready | FAIL if not ready; WARN if 0 desired replicas |
| 7 | Pod health (Running / Ready) | FAIL if pods not ready |
| 8 | Container restart count | WARN if restarts ≥ threshold (default 5) |
| 9 | Ingress resources | WARN if expected host/path mismatch; never hard-fails |
| 10 | ConfigMaps exist (key names only) | FAIL if expected ConfigMap missing |
| 11 | Secrets exist (by name only) | FAIL if expected Secret missing; values never printed |
| 12 | Recent pod logs | Diagnostic only (masked); collected when pods are unhealthy |

All operations are **read-only** — no `kubectl apply/delete/patch/edit`.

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
export SUBDOMAIN_NAME="demo01"
export DOMAIN_NAME="riai-le.accenture.com"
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
export SUBDOMAIN_NAME="demo01"
export DOMAIN_NAME="riai-le.accenture.com"
export ENTERPRISE_MEMORY_ENDPOINT="https://demo01.riai-le.accenture.com/riai/enterprise-memory"
python .github/scripts/enterprise_memory/enterprise_memory_sanity.py

# Via kubectl port-forward
kubectl port-forward svc/enterprise-memory-app 8000:8000 -n enterprise-memory &
export ENTERPRISE_MEMORY_ENDPOINT="http://127.0.0.1:8000"
python .github/scripts/enterprise_memory/enterprise_memory_sanity.py
```

### Integration Hub (K8s Validation)

```bash
# Requires an active kubectl context pointing at the target EKS cluster
export ENVIRONMENT_NAME="demo01"
export REGION_NAME="us-east-1"

# Core (defaults are usually correct; override only when non-standard):
# export INTEGRATION_HUB_NAMESPACE="integration-hub"
# export INTEGRATION_HUB_SERVICE_NAME="integration-hub"
# export INTEGRATION_HUB_SERVICE_PORT="8000"        # omit to list available ports
# export INTEGRATION_HUB_DEPLOYMENT_NAME="integration-hub"

# Optional extended checks:
# export INTEGRATION_HUB_EXPECTED_INGRESS_HOST="demo01.riai-le.accenture.com"
# export INTEGRATION_HUB_EXPECTED_INGRESS_PATH="/riai/integration-hub"
# export INTEGRATION_HUB_EXPECTED_CONFIGMAPS="ih-config,ih-feature-flags"
# export INTEGRATION_HUB_EXPECTED_SECRETS="ih-db-credentials,ih-api-key"
# export INTEGRATION_HUB_RESTART_WARN_THRESHOLD="5"
# export INTEGRATION_HUB_COLLECT_LOGS="true"
# export INTEGRATION_HUB_LOG_TAIL_LINES="50"

python .github/scripts/integration_hub/integration_hub_k8s_prerequisites.py
```

### Enterprise Memory (K8s Validation)

```bash
export ENVIRONMENT_NAME="demo01"
export REGION_NAME="us-east-1"

# Core:
# export ENTERPRISE_MEMORY_NAMESPACE="enterprise-memory"
# export ENTERPRISE_MEMORY_SERVICE_NAME="enterprise-memory-app"
# export ENTERPRISE_MEMORY_SERVICE_PORT="8000"       # omit to list available ports
# export ENTERPRISE_MEMORY_DEPLOYMENT_NAME="enterprise-memory-app"

# Optional extended checks:
# export ENTERPRISE_MEMORY_EXPECTED_INGRESS_HOST="demo01.riai-le.accenture.com"
# export ENTERPRISE_MEMORY_EXPECTED_INGRESS_PATH="/riai/enterprise-memory"
# export ENTERPRISE_MEMORY_EXPECTED_CONFIGMAPS="em-config"
# export ENTERPRISE_MEMORY_EXPECTED_SECRETS="em-db-credentials"
# export ENTERPRISE_MEMORY_RESTART_WARN_THRESHOLD="5"
# export ENTERPRISE_MEMORY_COLLECT_LOGS="true"
# export ENTERPRISE_MEMORY_LOG_TAIL_LINES="50"

python .github/scripts/enterprise_memory/enterprise_memory_k8s_prerequisites.py
```

### Tools API (K8s Validation)

```bash
export ENVIRONMENT_NAME="demo01"
export REGION_NAME="us-east-1"

# Core (defaults are usually correct; override only when non-standard):
# export TOOLS_API_NAMESPACE="tools"
# export TOOLS_API_SERVICE_NAME="tools-api"
# export TOOLS_API_SERVICE_PORT="8000"               # omit to list available ports
# export TOOLS_API_DEPLOYMENT_NAME="tools-api"

# Optional extended checks:
# export TOOLS_API_EXPECTED_INGRESS_HOST="demo01.riai-le.accenture.com"
# export TOOLS_API_EXPECTED_INGRESS_PATH="/riai/tools"
# export TOOLS_API_EXPECTED_CONFIGMAPS="tools-api-config"
# export TOOLS_API_EXPECTED_SECRETS="tools-api-credentials"
# export TOOLS_API_RESTART_WARN_THRESHOLD="5"
# export TOOLS_API_COLLECT_LOGS="true"
# export TOOLS_API_LOG_TAIL_LINES="50"

python .github/scripts/tools_api/tools_api_k8s_prerequisites.py
```

## Environment Variables

### API Sanity Checks

| Variable | Component | Default | Description |
|----------|-----------|---------|-------------|
| `TOOLS_API_ENDPOINT` | Tools API | `http://127.0.0.1:8000` | Base URL (external ALB or localhost) |
| `TOOLS_API_CONNECTION_TIMEOUT` | Tools API | `15` | HTTP timeout in seconds |
| `ENTERPRISE_MEMORY_ENDPOINT` | Enterprise Memory | `http://127.0.0.1:8000` | Base URL (external ALB or localhost) |
| `ENTERPRISE_MEMORY_CONNECTION_TIMEOUT` | Enterprise Memory | `15` | HTTP timeout in seconds |
| `REGION_NAME` | Both | `unknown-region` | AWS region for logging context |
| `ENVIRONMENT_NAME` | Both | `unknown-environment` | Environment name for logging context |

### K8s Component Validation Checks

**Core variables** (both components):

| Variable | Component | Default | Description |
|----------|-----------|---------|-------------|
| `ENVIRONMENT_NAME` | Both | _(empty)_ | Environment name for logging context |
| `REGION_NAME` | Both | _(empty)_ | AWS region for logging context |

**Integration Hub:**

| Variable | Default | Description |
|----------|---------|-------------|
| `INTEGRATION_HUB_NAMESPACE` | `integration-hub` | Kubernetes namespace |
| `INTEGRATION_HUB_SERVICE_NAME` | `integration-hub` | Kubernetes service name |
| `INTEGRATION_HUB_SERVICE_PORT` | _(unset — lists ports)_ | Expected service port; set to validate specific port |
| `INTEGRATION_HUB_DEPLOYMENT_NAME` | _(= service name)_ | Deployment name |
| `INTEGRATION_HUB_EXPECTED_INGRESS_HOST` | _(empty)_ | Expected ingress host (optional) |
| `INTEGRATION_HUB_EXPECTED_INGRESS_PATH` | _(empty)_ | Expected ingress path (optional) |
| `INTEGRATION_HUB_EXPECTED_CONFIGMAPS` | _(empty)_ | Comma-separated ConfigMap names (optional) |
| `INTEGRATION_HUB_EXPECTED_SECRETS` | _(empty)_ | Comma-separated Secret names (optional; values never printed) |
| `INTEGRATION_HUB_RESTART_WARN_THRESHOLD` | `5` | Restart count threshold for WARN |
| `INTEGRATION_HUB_COLLECT_LOGS` | `false` | Collect pod logs when pods are unhealthy |
| `INTEGRATION_HUB_LOG_TAIL_LINES` | `50` | Number of log lines to collect |

**Enterprise Memory:**

| Variable | Default | Description |
|----------|---------|-------------|
| `ENTERPRISE_MEMORY_NAMESPACE` | `enterprise-memory` | Kubernetes namespace |
| `ENTERPRISE_MEMORY_SERVICE_NAME` | `enterprise-memory-app` | Kubernetes service name |
| `ENTERPRISE_MEMORY_SERVICE_PORT` | _(unset — lists ports)_ | Expected service port; set to validate specific port |
| `ENTERPRISE_MEMORY_DEPLOYMENT_NAME` | _(= service name)_ | Deployment name |
| `ENTERPRISE_MEMORY_EXPECTED_INGRESS_HOST` | _(empty)_ | Expected ingress host (optional) |
| `ENTERPRISE_MEMORY_EXPECTED_INGRESS_PATH` | _(empty)_ | Expected ingress path (optional) |
| `ENTERPRISE_MEMORY_EXPECTED_CONFIGMAPS` | _(empty)_ | Comma-separated ConfigMap names (optional) |
| `ENTERPRISE_MEMORY_EXPECTED_SECRETS` | _(empty)_ | Comma-separated Secret names (optional; values never printed) |
| `ENTERPRISE_MEMORY_RESTART_WARN_THRESHOLD` | `5` | Restart count threshold for WARN |
| `ENTERPRISE_MEMORY_COLLECT_LOGS` | `false` | Collect pod logs when pods are unhealthy |
| `ENTERPRISE_MEMORY_LOG_TAIL_LINES` | `50` | Number of log lines to collect |

**Tools API:**

| Variable | Default | Description |
|----------|---------|-------------|
| `TOOLS_API_NAMESPACE` | `tools` | Kubernetes namespace |
| `TOOLS_API_SERVICE_NAME` | `tools-api` | Kubernetes service name |
| `TOOLS_API_SERVICE_PORT` | _(unset — lists ports)_ | Expected service port; set to validate specific port |
| `TOOLS_API_DEPLOYMENT_NAME` | _(= service name)_ | Deployment name |
| `TOOLS_API_EXPECTED_INGRESS_HOST` | _(empty)_ | Expected ingress host (optional) |
| `TOOLS_API_EXPECTED_INGRESS_PATH` | _(empty)_ | Expected ingress path (optional) |
| `TOOLS_API_EXPECTED_CONFIGMAPS` | _(empty)_ | Comma-separated ConfigMap names (optional) |
| `TOOLS_API_EXPECTED_SECRETS` | _(empty)_ | Comma-separated Secret names (optional; values never printed) |
| `TOOLS_API_RESTART_WARN_THRESHOLD` | `5` | Restart count threshold for WARN |
| `TOOLS_API_COLLECT_LOGS` | `false` | Collect pod logs when pods are unhealthy |
| `TOOLS_API_LOG_TAIL_LINES` | `50` | Number of log lines to collect |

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
- **K8s checks require kubectl context:** The K8s validation scripts require an active `kubectl` context with read permissions to namespaces, services, deployments, pods, endpoints, ingress, configmaps, and secrets. In the workflow, this is handled automatically via `aws eks update-kubeconfig`.
- **K8s checks are read-only:** No `kubectl apply`, `delete`, `patch`, or `edit` commands are used. All operations are safe to run against production clusters.
- **Secret values never exposed:** Secret checks verify existence by name only; values are never decoded or printed. Pod log output is passed through `mask_sensitive_data()`.
- **WARN status:** K8s validation reports `WARNED` for non-critical issues (high restart counts, missing optional ingress). WARN does not cause the overall check to fail.
- **TODO:** Add authenticated checks (including Enterprise Memory `/health`) after the Keycloak client configuration is fixed (audience mapper).
- **TODO:** Validate additional Enterprise Memory response fields once the health schema is stabilised.
- **TODO:** Add checks for additional Tools API endpoints (e.g., tool listing) once public/stable endpoints are confirmed.
