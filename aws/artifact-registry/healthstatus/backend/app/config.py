"""Application configuration loaded from environment variables."""

from __future__ import annotations

import logging
import os
from pathlib import Path

from dotenv import load_dotenv

# Load .env from backend directory (local development only)
_backend_dir = Path(__file__).resolve().parent.parent
load_dotenv(_backend_dir / ".env")

_log = logging.getLogger(__name__)


class Settings:
    """Application settings driven by environment variables.

    Production secrets (viewer/admin passwords, session secret, monitoring token)
    have been removed. Authentication is handled exclusively by the ALB OIDC
    action (Accenture ESO / Keycloak). No app-local credentials are needed.
    """

    def __init__(self) -> None:
        self.app_env: str = os.getenv("APP_ENV", "local")
        self.log_level: str = os.getenv("LOG_LEVEL", "INFO")
        self.api_root_path: str = os.getenv("API_ROOT_PATH", "")
        # OIDC / ALB authentication
        self.oidc_enabled: bool = os.getenv("OIDC_ENABLED", "").lower() in ("true", "1", "yes")
        self.oidc_issuer: str = os.getenv("OIDC_ISSUER", "")
        self.oidc_client_id: str = os.getenv("OIDC_CLIENT_ID", "sre-utils")
        self.aws_region: str = os.getenv("AWS_DEFAULT_REGION", "us-east-1")
        # Local development auth bypass — MUST NOT be set in ECS/production
        self.local_dev_auth_bypass: bool = os.getenv("LOCAL_DEV_AUTH_BYPASS", "").lower() in ("true", "1", "yes")
        self.cors_origins: list[str] = [
            o.strip()
            for o in os.getenv("CORS_ORIGINS", "http://localhost:5173").split(",")
            if o.strip()
        ]
        _raw_data_dir = os.getenv("DATA_DIR", "")
        if _raw_data_dir:
            # Resolve relative paths against backend dir, not cwd
            p = Path(_raw_data_dir)
            self.data_dir = p if p.is_absolute() else (_backend_dir / p).resolve()
        else:
            self.data_dir = _backend_dir / "data"
        _raw_outbox_dir = os.getenv("OUTBOX_DIR", "")
        if _raw_outbox_dir:
            p = Path(_raw_outbox_dir)
            self.outbox_dir = p if p.is_absolute() else (_backend_dir / p).resolve()
        else:
            self.outbox_dir = self.data_dir / "outbox" / "html"


settings = Settings()
