"""Helpers for loading local LLM perf credentials from an ignored config file.

The credentials file is expected to be JSON and grouped by provider, e.g.:
{
  "anthropic": {"api_endpoint": "...", "api_key": "..."},
  "azure_anthropic": {...}
}
"""

from __future__ import annotations

import json
import os
from pathlib import Path
from typing import Any, Final


CREDENTIALS_FILE_ENV: Final[str] = "LLM_PERF_CREDENTIALS_FILE"
DEFAULT_CREDENTIALS_FILE_NAME: Final[str] = "llm_perf_credentials.json"


class LlmPerfCredentialsError(ValueError):
    """Raised when the local credentials file is missing or invalid."""


_CACHE: dict[str, Any] | None = None


def _credentials_path() -> Path:
    configured_path = os.getenv(CREDENTIALS_FILE_ENV)
    if configured_path:
        return Path(configured_path)
    return Path(__file__).resolve().parent / DEFAULT_CREDENTIALS_FILE_NAME


def _load_credentials() -> dict[str, Any]:
    global _CACHE  # noqa: PLW0603
    if _CACHE is not None:
        return _CACHE

    credentials_path = _credentials_path()
    if not credentials_path.is_file():
        raise LlmPerfCredentialsError(
            "LLM perf credentials file not found at "
            f"'{credentials_path}'. Create it from 'llm_perf_credentials.example.json' "
            "and keep it out of source control."
        )

    try:
        raw = credentials_path.read_text(encoding="utf-8")
    except OSError as exc:
        raise LlmPerfCredentialsError(
            f"Failed to read credentials file '{credentials_path}': {exc}"
        ) from exc

    try:
        data = json.loads(raw)
    except json.JSONDecodeError as exc:
        raise LlmPerfCredentialsError(
            "Credentials file contains invalid JSON at "
            f"line {exc.lineno}, column {exc.colno}: {exc.msg}"
        ) from exc

    if not isinstance(data, dict):
        raise LlmPerfCredentialsError(
            "Credentials file root must be a JSON object grouped by provider."
        )

    _CACHE = data
    return data


def require_provider_values(provider_name: str, required_keys: list[str]) -> dict[str, str]:
    """Return required non-empty string values for one provider.

    Raises:
        LlmPerfCredentialsError: if provider/key is missing or empty.
    """
    data = _load_credentials()
    provider_data = data.get(provider_name)

    if not isinstance(provider_data, dict):
        raise LlmPerfCredentialsError(
            f"Provider '{provider_name}' is missing in credentials file or is not an object."
        )

    resolved: dict[str, str] = {}
    for key in required_keys:
        value = provider_data.get(key)
        if not isinstance(value, str) or not value.strip():
            raise LlmPerfCredentialsError(
                "Missing or empty credentials value "
                f"'{provider_name}.{key}' in local credentials file."
            )
        resolved[key] = value.strip()

    return resolved
