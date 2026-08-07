# Public API Sanity Test Cases

## Purpose
This document defines QA test cases for the public sanity checks executed by the monitoring workflow in `sanity_monitor.py`.

## Execution Context
- Monitor component: `public_api_sanity`
- Execution order:
  1. Canvas backend public endpoints
  2. Canvas front-end public endpoint
  3. OPA public health endpoint
  4. MinIO public health and console endpoints
  5. Keycloak public endpoints
  6. Keycloak authentication token checks (environment-specific): Integration Hub and Enterprise Memory
  7. LiteLLM public endpoints
  8. Temporal public endpoint
  9. Integration Hub connectivity endpoint
  10. Tools API public health endpoint
  11. Enterprise Memory public health endpoint
- Optional test: simulated failure (only when `SIMULATED_FAILURE=true`)
- Timeout for all HTTP checks: `CONNECTION_TIMEOUT` (default `15` seconds)

## URL Pattern Variables
- `<sub_domain>` = sub domain name (from `SUBDOMAIN_NAME`)
- `<domain>` = domain name (from `DOMAIN_NAME`)
- Canvas backend base: `https://<sub_domain>.<domain>/riai/canvas-backend`
- Canvas front-end base: `https://<sub_domain>.<domain>/riai/canvas-web`
- OPA base endpoint: `https://<sub_domain>.<domain>/api/security-api/v1/policies/health`
- MinIO public base: `https://<sub_domain>-minio.<domain>`
- MinIO public console target base: `https://<sub_domain>.<domain>/minio-console`
- Keycloak public base: `https://<sub_domain>.<domain>/keycloak`
- Keycloak token endpoint pattern: `<keycloak_url>/realms/<keycloak_realm>/protocol/openid-connect/token` (where values are resolved from SSM)
- LiteLLM public base: `https://<sub_domain>.<domain>/litellm`
- Temporal public endpoint: `https://<sub_domain>.<domain>/temporal`
- Integration Hub connectivity endpoint: `https://<sub_domain>.<domain>/riai/integration-hub`
- Tools API public health endpoint: `https://<sub_domain>.<domain>/riai/tools/health`
- Enterprise Memory public health endpoint: `https://<sub_domain>.<domain>/riai/enterprise-memory`

## Test Cases

| Test Case ID | Component Name | URL To Be Tested (Public Pattern + Path) | Request Type | Expected Response and Assertions | Success Conditions |
|---|---|---|---|---|---|
| TC-PUB-BASE-URL-001 | BASE URL | / | HTTP GET | HTTP `404 - Not found` | Pass if status is `404 - Not found` (information exposure) |
| TC-PUB-BASE-RIAI-URL-001 | BASE URL | /riai | HTTP GET | HTTP `404 - Not found` | Pass if status is `404 - Not found` (information exposure) |
| TC-PUB-CANVAS-BACKEND-001 | CANVAS | `<canvas_backend_base>/` | HTTP GET | Endpoint is expected to be auth-protected and responsive with HTTP `403` | Pass if status is `403` (including `HTTPError 403`) |
| TC-PUB-CANVAS-BACKEND-002 | CANVAS | `<canvas_backend_base>/health` | HTTP GET | Endpoint is expected to be auth-protected and responsive with HTTP `403` | Pass if status is `403` (including `HTTPError 403`) |
| TC-PUB-CANVAS-BACKEND-003 | CANVAS | `<canvas_backend_base>/v1/health/` | HTTP GET | Endpoint is expected to be auth-protected and responsive with HTTP `403` | Pass if status is `403` (including `HTTPError 403`) |
| TC-PUB-CANVAS-BACKEND-004 | CANVAS | `<canvas_backend_base>/v1/health/db` | HTTP GET | Endpoint is expected to be auth-protected and responsive with HTTP `403` | Pass if status is `403` (including `HTTPError 403`) |
| TC-PUB-CANVAS-BACKEND-005 | CANVAS | `<canvas_backend_base>/v1/health/ready` | HTTP GET | Endpoint is expected to be auth-protected and responsive with HTTP `403` | Pass if status is `403` (including `HTTPError 403`) |
| TC-PUB-CANVAS-WEB-001 | CANVAS WEB | `<canvas_front_end_base>` | HTTP GET | Endpoint is expected to be publicly reachable and return HTTP `200` | Pass if status is `200` |
| TC-SEC-API-OPA-001 | OPA | `https://<sub_domain>.<domain>/api/security-api/v1/policies/health` | HTTP GET | HTTP `200`; JSON field `status == "healthy"`; JSON field `timestamp` is positive integer; JSON field `dependencies` equals `{ "opa": "up", "jwt_mapper": "up" }` | Pass if all assertions are true |
| TC-PUB-MINIO-001 | MINIO | `<minio_public_base>/minio/health/live` | HTTP GET | HTTP `200` | Pass if status is `200` |
| TC-PUB-MINIO-002 | MINIO | `<minio_public_base>/minio/health/cluster` | HTTP GET | HTTP `200` | Pass if status is `200` |
| TC-PUB-MINIO-003 | MINIO | `<minio_public_base>/minio-console/login/` | HTTP GET | Console reachability expected. Valid responses: HTTP `2xx/3xx`; additionally, HTTP `401` is accepted as auth-protected but reachable | Pass if response proves console is reachable (`2xx/3xx` or `401`) |
| TC-PUB-MINIO-004 | MINIO | Source: `<minio_public_base>/minio/` -> Target: `https://<sub_domain>.<domain>/minio-console` | HTTP GET | Two valid outcomes: (A) redirect flow: Step 1 source returns `[301,302,303,307,308]` with `Location` resolving to expected target; Step 2 target returns `200` or protected `401`/`403`. (B) optional route not configured: source probe returns `404`. `404` on redirect target is not accepted. | Pass if either outcome A or B is observed |
| TC-PUB-KEYCLOAK-001 | KeyCloak | `<keycloak_base>/health/ready` and `<keycloak_base>/health/live` | HTTP GET | For both endpoints: HTTP `200`; JSON field `status` equals `UP` (case-insensitive); payload includes list field `checks` or `events` | Pass only if both ready and live checks pass |
| TC-PUB-KEYCLOAK-002 | KeyCloak | `<keycloak_base>/realms/<realm>/.well-known/openid-configuration` | HTTP GET | HTTP `200`; JSON contains keys: `issuer`, `authorization_endpoint`, `token_endpoint`, `jwks_uri`; `issuer` ends with `/realms/<realm>` | Pass if all required keys exist and issuer suffix matches |
| TC-PUB-KEYCLOAK-003 | KeyCloak | `<keycloak_base>/realms/<realm>` | HTTP GET | HTTP `200`; response must be valid JSON realm metadata | Pass if status is `200` and JSON parsing succeeds |
| TC-PUB-AUTH-INT-HUB-001 | Integration Hub | `<keycloak_url>/realms/<keycloak_realm>/protocol/openid-connect/token` | HTTP POST (`application/x-www-form-urlencoded`) | SSM parameters resolved from `/<sub_domain>/riai/integration_hub/keycloak/*`; body includes `grant_type=client_credentials`, `client_id`, `client_secret`, `audience=integration-hub-backend-core`; expected HTTP `200`; JSON schema assertions: required fields `access_token`, `expires_in`, `refresh_expires_in`, `token_type`, `not-before-policy`, `scope`; type assertions for each field; `token_type == "Bearer"`; JWT `exp` claim must be at least 3 minutes in the future | Pass if HTTP is `200`, all schema assertions are true, and token expiry is valid |
| TC-PUB-AUTH-ENT-MEM-001 | Enterprise Memory | `<keycloak_url>/realms/<keycloak_realm>/protocol/openid-connect/token` | HTTP POST (`application/x-www-form-urlencoded`) | SSM parameters resolved from `/<sub_domain>/riai/enterprise_memory/keycloak/*`; body includes `grant_type=client_credentials`, `client_id`, `client_secret`, `audience=integration-hub-backend-core`; expected HTTP `200`; JSON schema assertions: required fields `access_token`, `expires_in`, `refresh_expires_in`, `token_type`, `not-before-policy`, `scope`; type assertions for each field; `token_type == "Bearer"`; JWT `exp` claim must be at least 3 minutes in the future | Pass if HTTP is `200`, all schema assertions are true, and token expiry is valid |
| TC-PUB-LITELLM-001 | LITELLM | `<litellm_public_base>/public/model_hub/info` | HTTP GET | HTTP `200`; JSON contains keys `docs_title`, `custom_docs_description`, `litellm_version`, `useful_links`; `docs_title == "LiteLLM API"`; `custom_docs_description == null`; `useful_links == {}`; `litellm_version` matches regex `^\d+\.\d+\.\d+$` | Pass if all assertions are true |
| TC-PUB-LITELLM-002 | LITELLM | `<litellm_public_base>/health/liveliness` and `<litellm_public_base>/health/readiness` | HTTP GET | Both endpoints return HTTP `200` | Pass only if both liveliness and readiness checks return `200` |
| TC-PUB-LITELLM-003 | LITELLM | `<litellm_public_base>/azure-anthropic` | HTTP GET | Endpoint is expected to be protected or optionally not configured. Valid responses: HTTP `401` or HTTP `404` | Pass if status is `401` or `404` (including `HTTPError 401/404`) |
| TC-PUB-LITELLM-004 | LITELLM | `<litellm_public_base>/azure-anthropic-files` | HTTP GET | Endpoint is expected to be protected or optionally not configured. Valid responses: HTTP `401` or HTTP `404` | Pass if status is `401` or `404` (including `HTTPError 401/404`) |
| TC-PUB-TEMPORAL-001 | Temporal | `https://<sub_domain>.<domain>/temporal` | HTTP GET | HTTP `200` expected from Temporal public login/UI endpoint | Pass if status is `200` |
| TC-PUB-INT-HUB-001 | Integration Hub | `https://<sub_domain>.<domain>/riai/integration-hub` | HTTP GET | Endpoint is expected to be auth-protected and responsive with HTTP `401` | Pass if status is `401` (including `HTTPError 401`) |
| TC-PUB-TOOLS-API-001 | Tools API | `https://<sub_domain>.<domain>/riai/tools/health` | HTTP GET | HTTP `200`; JSON field `status == "healthy"`; JSON field `region` is a non-empty string | Pass if all assertions are true |
| TC-ENT-MEM-API-001 | Enterprise Memory | `https://<sub_domain>.<domain>/riai/enterprise-memory` | HTTP GET | HTTP `200`; JSON field `service == "Enterprise Memory ETL System"`; JSON field `status == "healthy"`; JSON field `version` matches regex `^\d+\.\d+\.\d+$`; JSON fields `architecture` and `database` are non-empty strings | Pass if all assertions are true |

## Additional Notes for QA
- Some checks use browser-like request headers (`User-Agent`, `Accept`, `Accept-Language`) to match real browser access behavior for public UI endpoints.
- Failure handling includes transport and protocol errors (`HTTPError`, `URLError`, JSON parse and value validation errors).
- `TC-PUB-AUTH-INT-HUB-001` and `TC-PUB-AUTH-ENT-MEM-001` currently run only for `devops11` in the monitor implementation. Both use the shared `check_keycloak_authentication` function with SSM-resolved parameters and produce distinct result entries.
- The simulated failure test is not part of normal success criteria and should remain disabled for production monitoring runs.

## Optional Simulated Failure Test (Non-Production)
| Test Case ID | Component Name | URL To Be Tested | Request Type | Expected Response and Assertions | Success Conditions |
|---|---|---|---|---|---|
| TC-SIM-FAIL-001 | Simulated Failure | N/A | N/A | Injects one random synthetic failure and one skipped dependent check when `SIMULATED_FAILURE=true` | Pass only for negative-path testing of alerting and downstream handling |
