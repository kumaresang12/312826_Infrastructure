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

        # S3 monitoring poller configuration
        self.alerts_s3_bucket: str = os.getenv(
            "ALERTS_S3_BUCKET", "riai-monitoring-952787156724-us-east-1-an"
        )
        self.alerts_s3_prefix: str = os.getenv("ALERTS_S3_PREFIX", "monitoring/")
        self.alerts_s3_config_key: str = os.getenv(
            "ALERTS_S3_CONFIG_KEY", "config/healthstatus-poller.json"
        )
        self.alerts_s3_state_key: str = os.getenv(
            "ALERTS_S3_STATE_KEY", "config/healthstatus-poller-state.json"
        )
        self.alerts_poll_interval_seconds: int = int(
            os.getenv("ALERTS_POLL_INTERVAL_SECONDS", "300")
        )
        self.alerts_poller_enabled: bool = os.getenv(
            "ALERTS_POLLER_ENABLED", ""
        ).lower() in ("true", "1", "yes")

        # SMTP email sender configuration (Proofpoint relay)
        self.smtp_enabled: bool = os.getenv("SMTP_ENABLED", "").lower() in ("true", "1", "yes")
        self.smtp_host: str = os.getenv("SMTP_HOST", "smtp-eu.ser.proofpoint.com")
        self.smtp_port: int = int(os.getenv("SMTP_PORT", "587"))
        self.smtp_user_id: str = os.getenv(
            "SMTP_USER_ID", "423522d0-3fa9-491b-a02a-86a6aedf7154"
        )
        self.smtp_from_address: str = os.getenv(
            "SMTP_FROM_ADDRESS", "healthstatus-noreply@accenture.com"
        )
        self.smtp_secret_arn: str = os.getenv(
            "SMTP_SECRET_ARN",
            "arn:aws:secretsmanager:us-east-1:952787156724:secret:dev/smtp_appcredentials-fZAUyD",
        )
        # Safety: when set, ALL emails go to this address instead of the real recipient
        self.smtp_test_recipient: str = os.getenv("SMTP_TEST_RECIPIENT", "")

        # Bedrock LLM for admin chat
        # "haiku" = Claude 3.5 Haiku (fast, cheap — default POC model)
        # "sonnet" = Claude Sonnet 4.6 (smarter, for complex requests)
        self.chat_model_key: str = os.getenv("CHAT_MODEL_KEY", "haiku")
        self.chat_enabled: bool = os.getenv("CHAT_ENABLED", "true").lower() in ("true", "1", "yes")


settings = Settings()
