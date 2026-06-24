"""Google Cloud Vertex AI model discovery helper.

This script authenticates with a service account and retrieves available
Google publisher models from Vertex AI.

Before use, create .github/scripts/llm_perf/llm_perf_credentials from
llm_perf_credentials.example and fill the google_cloud group.
"""

from __future__ import annotations

import importlib
from typing import Any, Final

import requests
from llm_perf_credentials_helper import require_provider_values


_GOOGLE_CLOUD_CONFIG: Final[dict[str, str]] = require_provider_values(
    "google_cloud",
    [
        "sa_type",
        "project_id",
        "private_key_id",
        "private_key",
        "client_email",
        "client_id",
        "auth_uri",
        "token_uri",
        "auth_provider_x509_cert_url",
        "client_x509_cert_url",
        "universe_domain",
        "vertex_location",
    ],
)

# ---------------------------------------------------------------------------
# Google Cloud service account constants
# ---------------------------------------------------------------------------
GCP_SA_TYPE: Final[str] = _GOOGLE_CLOUD_CONFIG["sa_type"]
GCP_PROJECT_ID: Final[str] = _GOOGLE_CLOUD_CONFIG["project_id"]
GCP_PRIVATE_KEY_ID: Final[str] = _GOOGLE_CLOUD_CONFIG["private_key_id"]
GCP_PRIVATE_KEY: Final[str] = _GOOGLE_CLOUD_CONFIG["private_key"]
GCP_CLIENT_EMAIL: Final[str] = _GOOGLE_CLOUD_CONFIG["client_email"]
GCP_CLIENT_ID: Final[str] = _GOOGLE_CLOUD_CONFIG["client_id"]
GCP_AUTH_URI: Final[str] = _GOOGLE_CLOUD_CONFIG["auth_uri"]
GCP_TOKEN_URI: Final[str] = _GOOGLE_CLOUD_CONFIG["token_uri"]
GCP_AUTH_PROVIDER_X509_CERT_URL: Final[str] = _GOOGLE_CLOUD_CONFIG["auth_provider_x509_cert_url"]
GCP_CLIENT_X509_CERT_URL: Final[str] = _GOOGLE_CLOUD_CONFIG["client_x509_cert_url"]
GCP_UNIVERSE_DOMAIN: Final[str] = _GOOGLE_CLOUD_CONFIG["universe_domain"]

# Vertex AI settings
GCP_VERTEX_LOCATION: Final[str] = _GOOGLE_CLOUD_CONFIG["vertex_location"]
GCP_HTTP_TIMEOUT_SECONDS: Final[int] = 30
GCP_SCOPE_CLOUD_PLATFORM: Final[str] = "https://www.googleapis.com/auth/cloud-platform"


def _vertex_model_list_urls(location: str) -> list[str]:
    """Return candidate Vertex AI model-list URLs.

    Some environments resolve only the global host while others may use
    the regional host. We try both and also include a v1beta1 fallback.
    """
    project_scoped_path = f"projects/{GCP_PROJECT_ID}/locations/{location}/publishers/google/models"
    global_project_scoped_path = f"projects/{GCP_PROJECT_ID}/locations/global/publishers/google/models"
    publisher_scoped_path = "publishers/google/models"
    return [
        f"https://aiplatform.googleapis.com/v1/{project_scoped_path}",
        f"https://{location}-aiplatform.googleapis.com/v1/{project_scoped_path}",
        f"https://aiplatform.googleapis.com/v1/{global_project_scoped_path}",
        f"https://{location}-aiplatform.googleapis.com/v1/{global_project_scoped_path}",
        f"https://aiplatform.googleapis.com/v1/{publisher_scoped_path}",
        f"https://{location}-aiplatform.googleapis.com/v1/{publisher_scoped_path}",
        f"https://aiplatform.googleapis.com/v1beta1/{project_scoped_path}",
        f"https://{location}-aiplatform.googleapis.com/v1beta1/{project_scoped_path}",
        f"https://aiplatform.googleapis.com/v1beta1/{global_project_scoped_path}",
        f"https://{location}-aiplatform.googleapis.com/v1beta1/{global_project_scoped_path}",
        f"https://aiplatform.googleapis.com/v1beta1/{publisher_scoped_path}",
        f"https://{location}-aiplatform.googleapis.com/v1beta1/{publisher_scoped_path}",
    ]


def _service_account_info() -> dict[str, str]:
    """Build the service-account payload expected by google-auth."""
    return {
        "type": GCP_SA_TYPE,
        "project_id": GCP_PROJECT_ID,
        "private_key_id": GCP_PRIVATE_KEY_ID,
        "private_key": GCP_PRIVATE_KEY,
        "client_email": GCP_CLIENT_EMAIL,
        "client_id": GCP_CLIENT_ID,
        "auth_uri": GCP_AUTH_URI,
        "token_uri": GCP_TOKEN_URI,
        "auth_provider_x509_cert_url": GCP_AUTH_PROVIDER_X509_CERT_URL,
        "client_x509_cert_url": GCP_CLIENT_X509_CERT_URL,
        "universe_domain": GCP_UNIVERSE_DOMAIN,
    }


def get_vertex_access_token() -> str:
    """Create credentials from constants and return an OAuth access token."""
    try:
        request_module = importlib.import_module("google.auth.transport.requests")
        service_account_module = importlib.import_module("google.oauth2.service_account")
    except ModuleNotFoundError as exc:
        raise ModuleNotFoundError(
            "google-auth is required. Install with: pip install google-auth requests"
        ) from exc

    credentials = service_account_module.Credentials.from_service_account_info(
        _service_account_info(),
        scopes=[GCP_SCOPE_CLOUD_PLATFORM],
    )
    credentials.refresh(request_module.Request())

    if not credentials.token:
        raise RuntimeError("Google auth succeeded but no access token was returned.")
    
    return credentials.token


def get_available_vertex_models(location: str = GCP_VERTEX_LOCATION) -> list[str]:
    """Retrieve available Google publisher model names from Vertex AI.

    Returns:
        A sorted list of model resource names.
    """
    access_token = get_vertex_access_token()
    headers = {"Authorization": f"Bearer {access_token}"}

    last_error: requests.HTTPError | None = None
    last_body: str = ""

    response: requests.Response | None = None
    for url in _vertex_model_list_urls(location):
        current_response = requests.get(
            url,
            headers=headers,
            timeout=GCP_HTTP_TIMEOUT_SECONDS,
        )
        if current_response.ok:
            response = current_response
            break

        if current_response.status_code == 404:
            continue

        try:
            current_response.raise_for_status()
        except requests.HTTPError as exc:
            last_error = exc
            last_body = current_response.text[:1000]
            break

    if response is None:
        if last_error is not None:
            raise RuntimeError(
                f"Vertex model discovery failed with HTTP error: {last_error}. "
                f"Response body (truncated): {last_body}"
            ) from last_error
        raise RuntimeError(
            "Vertex model discovery returned 404 for all known endpoints. "
            "Verify Vertex AI API is enabled, location is correct, and the project has access "
            "to publisher models in that region."
        )

    payload: dict[str, Any] = response.json()
    models: list[dict[str, Any]] = payload.get("publisherModels", payload.get("models", []))
    names = [str(model.get("name", "")).strip() for model in models if model.get("name")]
    return sorted(names)


if __name__ == "__main__":
    available_models = get_available_vertex_models()
    print(f"Found {len(available_models)} model(s).")
    for model_name in available_models:
        print(model_name)
