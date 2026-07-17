"""FastAPI application entry point."""

from __future__ import annotations

import logging
import uuid

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from pythonjsonlogger.json import JsonFormatter
from starlette.middleware.base import BaseHTTPMiddleware

from .api import admin as admin_router
from .api import auth as auth_router
from .api import chat as chat_router
from .api import display as display_router
from .api import health as health_router
from .api import monitoring as monitoring_router
from .api import poller_admin as poller_admin_router
from .api import simulator as simulator_router
from .api import viewer_notifications as viewer_notifications_router
from .config import settings

# Structured JSON logging
_log_handler = logging.StreamHandler()
_log_handler.setFormatter(
    JsonFormatter(
        fmt="%(asctime)s %(levelname)s %(name)s %(message)s",
        rename_fields={"asctime": "timestamp", "levelname": "level"},
    )
)
logging.root.handlers.clear()
logging.root.addHandler(_log_handler)
logging.root.setLevel(getattr(logging, settings.log_level, logging.INFO))

logger = logging.getLogger(__name__)

app = FastAPI(
    title="reinvention.ai Platform Status",
    version="0.1.0",
    root_path=settings.api_root_path,
)

# CORS — config-driven
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


class RequestIDMiddleware(BaseHTTPMiddleware):
    """Inject a unique request ID into logs and response headers."""

    async def dispatch(self, request: Request, call_next):
        request_id = request.headers.get("X-Request-ID") or uuid.uuid4().hex[:16]
        # Store on request state for handlers to access
        request.state.request_id = request_id
        logger_ctx = logging.LoggerAdapter(
            logging.getLogger("app.request"),
            {"request_id": request_id},
        )
        logger_ctx.info(
            "%s %s",
            request.method,
            request.url.path,
        )
        response = await call_next(request)
        response.headers["X-Request-ID"] = request_id
        return response


app.add_middleware(RequestIDMiddleware)

# Routers
app.include_router(health_router.router)
app.include_router(auth_router.router)
app.include_router(display_router.router)
app.include_router(admin_router.router)
app.include_router(monitoring_router.router)
app.include_router(poller_admin_router.router)
app.include_router(simulator_router.router)
app.include_router(chat_router.router)
app.include_router(viewer_notifications_router.router)


@app.on_event("startup")
async def _startup():
    from .services.s3_poller import start_poller
    from .services.email_sender import start_email_sender

    logger.info(
        "reinvention.ai Platform Status API starting (env=%s, oidc=%s, local_dev_bypass=%s, poller=%s, smtp=%s)",
        settings.app_env,
        settings.oidc_enabled,
        settings.local_dev_auth_bypass,
        settings.alerts_poller_enabled,
        settings.smtp_enabled,
    )
    start_poller()
    start_email_sender()


@app.on_event("shutdown")
async def _shutdown():
    from .services.s3_poller import stop_poller
    from .services.email_sender import stop_email_sender

    logger.info("Shutting down — stopping background services")
    stop_poller()
    stop_email_sender()
