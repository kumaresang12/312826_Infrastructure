# Public API Sanity Test Cases

## Purpose
This document defines QA test cases for the public sanity checks executed by the monitoring workflow in `sanity_monitor.py`.

## Execution Context
- Monitor component: `public_api_sanity`
- Execution order:
  1. Canvas backend public endpoints
  2. OPA public health endpoint
  3. MinIO public health and console endpoints
  4. Keycloak public endpoints
  5. Keycloak authentication token endpoint (environment-specific)
  6. LiteLLM public endpoints
  7. Temporal public endpoint
  8. Integration Hub connectivity endpoint
- Optional test: simulated failure (only when `SIMULATED_FAILURE=true`)
- Timeout for all HTTP checks: `CONNECTION_TIMEOUT` (default `15` seconds)

## URL Pattern Variables
- `<env>` = deployment environment name (from `ENVIRONMENT_NAME`)
- Canvas base: `https://<env>.riai-le.accenture.com/riai/canvas-backend`
- OPA base endpoint: `https://<env>.riai-le.accenture.com/api/security-api/v1/policies/health`
- MinIO public base: `https://<env>-minio.riai-le.accenture.com`
- MinIO public console target base: `https://<env>.riai-le.accenture.com/minio-console`
- Keycloak public base: `https://<env>.riai-le.accenture.com/keycloak`
- Keycloak token endpoint pattern: `<keycloak_url>/realms/<keycloak_realm>/protocol/openid-connect/token` (where values are resolved from SSM)
- LiteLLM public base: `http://<env>.riai-le.accenture.com`
- Temporal public endpoint: `https://<env>.riai-le.accenture.com/temporal`
- Integration Hub connectivity endpoint: `https://<env>.riai-le.accenture.com/riai/integration-hub`

## Test Cases

| Test Case ID | Component Name | URL To Be Tested (Public Pattern + Path) | Request Type | Expected Response and Assertions | Success Conditions |
|---|---|---|---|---|---|
| TC-PUB-BASE-URL-001 | BASE URL | / | HTTP GET | HTTP `404 - Not found` | Pass if status is `404 - Not found` (information exposure) |
| TC-PUB-BASE-RIAI-URL-001 | BASE URL | /riai | HTTP GET | HTTP `404 - Not found` | Pass if status is `404 - Not found` (information exposure) |
| TC-PUB-CANVAS-001 | CANVAS | `<canvas_base>/` | HTTP GET | HTTP `200`; JSON payload exactly `{ "message": "Server successfully running" }` | Pass if status is `200` and payload matches exactly |
| TC-PUB-CANVAS-002 | CANVAS | `<canvas_base>/health` | HTTP GET | HTTP `200`; JSON payload exactly `{ "status": "ok" }` | Pass if status is `200` and payload matches exactly |
| TC-PUB-CANVAS-003 | CANVAS | `<canvas_base>/v1/health/` | HTTP GET | HTTP `200`; JSON field `status == "ok"`; JSON field `checked_at` matches regex `^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{6}Z$` | Pass if all assertions are true |
| TC-PUB-CANVAS-004 | CANVAS | `<canvas_base>/v1/health/db` | HTTP GET | HTTP `200`; JSON field `status == "ok"`; JSON field `db == "connected"`; JSON field `checked_at` matches regex `^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{6}[+-]\d{2}:\d{2}$` | Pass if all assertions are true |
| TC-PUB-CANVAS-005 | CANVAS | `<canvas_base>/v1/health/ready` | HTTP GET | HTTP `200`; JSON field `status == "ready"`; JSON object `checks` exists and `checks.database == true` | Pass if all assertions are true |
| TC-SEC-API-OPA-001 | OPA | `https://<env>.riai-le.accenture.com/api/security-api/v1/policies/health` | HTTP GET | HTTP `200`; JSON field `status == "healthy"`; JSON field `timestamp` is positive integer; JSON field `dependencies` equals `{ "opa": "up", "jwt_mapper": "up" }` | Pass if all assertions are true |
| TC-PUB-MINIO-001 | MINIO | `<minio_public_base>/minio/health/live` | HTTP GET | HTTP `200` | Pass if status is `200` |
| TC-PUB-MINIO-002 | MINIO | `<minio_public_base>/minio/health/cluster` | HTTP GET | HTTP `200` | Pass if status is `200` |
| TC-PUB-MINIO-003 | MINIO | `<minio_public_base>/minio-console/login/` | HTTP GET | Console reachability expected. Valid responses: HTTP `2xx/3xx`; additionally, HTTP `401` is accepted as auth-protected but reachable | Pass if response proves console is reachable (`2xx/3xx` or `401`) |
| TC-PUB-MINIO-004 | MINIO | Source: `<minio_public_base>/minio/` -> Target: `https://<env>.riai-le.accenture.com/minio-console` | HTTP GET | Step 1 source must return redirect status in `[301,302,303,307,308]`; `Location` header must resolve to expected target URL. Step 2 target request should return HTTP `200`; HTTP `401`/`403` are accepted as auth/protection enforced | Pass if redirect chain is correct and target is reachable (`200` or accepted protected response `401/403`) |
| TC-PUB-KEYCLOAK-001 | KeyCloak | `<keycloak_base>/health/ready` and `<keycloak_base>/health/live` | HTTP GET | For both endpoints: HTTP `200`; JSON field `status` equals `UP` (case-insensitive); payload includes list field `checks` or `events` | Pass only if both ready and live checks pass |
| TC-PUB-KEYCLOAK-002 | KeyCloak | `<keycloak_base>/realms/<realm>/.well-known/openid-configuration` | HTTP GET | HTTP `200`; JSON contains keys: `issuer`, `authorization_endpoint`, `token_endpoint`, `jwks_uri`; `issuer` ends with `/realms/<realm>` | Pass if all required keys exist and issuer suffix matches |
| TC-PUB-KEYCLOAK-003 | KeyCloak | `<keycloak_base>/realms/<realm>` | HTTP GET | HTTP `200`; response must be valid JSON realm metadata | Pass if status is `200` and JSON parsing succeeds |
| TC-PUB-KEYCLOAK-AUTH-001 | KeyCloak | `<keycloak_url>/realms/<keycloak_realm>/protocol/openid-connect/token` | HTTP POST (`application/x-www-form-urlencoded`) | Body includes `grant_type=client_credentials`, `client_id`, `client_secret`, `audience=integration-hub-backend-core`; expected HTTP `200`; JSON schema assertions: required fields `access_token`, `expires_in`, `refresh_expires_in`, `token_type`, `not-before-policy`, `scope`; type assertions for each field; `token_type == "Bearer"` | Pass if HTTP is `200` and all schema assertions are true |
| TC-PUB-LITELLM-001 | LITELLM | `<litellm_public_base>/litellm/public/model_hub/info` | HTTP GET | HTTP `200`; JSON contains keys `docs_title`, `custom_docs_description`, `litellm_version`, `useful_links`; `docs_title == "LiteLLM API"`; `custom_docs_description == null`; `useful_links == {}`; `litellm_version` matches regex `^\d+\.\d+\.\d+$` | Pass if all assertions are true |
| TC-PUB-LITELLM-002 | LITELLM | `<litellm_public_base>/litellm/health/liveliness` and `<litellm_public_base>/litellm/health/readiness` | HTTP GET | Both endpoints return HTTP `200` | Pass only if both liveliness and readiness checks return `200` |
| TC-PUB-TEMPORAL-001 | Temporal | `https://<env>.riai-le.accenture.com/temporal` | HTTP GET | HTTP `200` expected from Temporal public login/UI endpoint | Pass if status is `200` |
| TC-PUB-INTHUB-001 | Integration Hub | `https://<env>.riai-le.accenture.com/riai/integration-hub` | HTTP GET | Endpoint is expected to be auth-protected and responsive with HTTP `401` | Pass if status is `401` (including `HTTPError 401`) |

## Additional Notes for QA
- Some checks use browser-like request headers (`User-Agent`, `Accept`, `Accept-Language`) to match real browser access behavior for public UI endpoints.
- Failure handling includes transport and protocol errors (`HTTPError`, `URLError`, JSON parse and value validation errors).
- `TC-PUB-KEYCLOAK-AUTH-001` currently runs only for `devops11` in the monitor implementation.
- The simulated failure test is not part of normal success criteria and should remain disabled for production monitoring runs.

## Optional Simulated Failure Test (Non-Production)
| Test Case ID | Component Name | URL To Be Tested | Request Type | Expected Response and Assertions | Success Conditions |
|---|---|---|---|---|---|
| TC-SIM-FAIL-001 | Simulated Failure | N/A | N/A | Injects one random synthetic failure and one skipped dependent check when `SIMULATED_FAILURE=true` | Pass only for negative-path testing of alerting and downstream handling |
