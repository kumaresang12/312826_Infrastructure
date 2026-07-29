"""Health and readiness endpoints — unauthenticated."""

from __future__ import annotations

import logging

from fastapi import APIRouter

from ..services.json_store import read_json_async

router = APIRouter(tags=["health"])


@router.get("/api/health")
async def health():
    """Lightweight liveness check. No auth required. Returns only liveness status."""
    return {"status": "ok"}


@router.get("/api/ready")
async def ready():
    """Readiness check: storage readable."""
    issues = []

    # Check storage readability without leaking paths or secrets
    try:
        data = await read_json_async("environments.json")
        if not isinstance(data, list):
            issues.append("Storage data format unexpected")
    except Exception as e:
        logging.getLogger(__name__).error("Readiness storage check failed: %s", e)
        issues.append("Storage not readable")

    if issues:
        from fastapi.responses import JSONResponse
        return JSONResponse(
            status_code=503, content={"status": "not_ready", "issues": issues}
        )

    return {"status": "ready"}
