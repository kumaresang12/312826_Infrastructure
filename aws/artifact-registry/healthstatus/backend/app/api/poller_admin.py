"""
Admin endpoints for the S3 monitoring poller configuration.

Allows admins to view/edit the environment mapping and check poller status,
all from the healthstatus admin panel.
"""

from __future__ import annotations

from typing import Optional

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel

from ..auth import require_admin_session
from ..models.auth import AuthPrincipal
from ..services.s3_poller import get_poller_config, get_poller_status, save_poller_config

router = APIRouter(prefix="/api/admin/poller", tags=["poller-admin"])


# --- Models ---

class PolledEnvironmentInput(BaseModel):
    """Input model for a single polled environment entry."""
    s3_folder: str
    environment_id: Optional[str] = None
    tier: Optional[str] = None
    enabled: bool = True
    note: Optional[str] = None


class PollerConfigResponse(BaseModel):
    """Full poller config response."""
    version: str = "1.0"
    description: str = ""
    polled_environments: list[dict] = []


# --- Endpoints ---

@router.get("/status")
async def poller_status(
    _principal: AuthPrincipal = Depends(require_admin_session),
):
    """Get the current poller runtime status (running, last poll, errors)."""
    return get_poller_status()


@router.get("/config")
async def get_config(
    _principal: AuthPrincipal = Depends(require_admin_session),
):
    """Get the current poller S3 config (environment mappings)."""
    return get_poller_config()


@router.put("/config/environments")
async def update_environments(
    environments: list[PolledEnvironmentInput],
    _principal: AuthPrincipal = Depends(require_admin_session),
):
    """Replace the full list of polled environments in the S3 config."""
    config = get_poller_config()
    config["polled_environments"] = [e.model_dump() for e in environments]
    save_poller_config(config)
    return config


@router.post("/config/environments")
async def add_environment(
    env: PolledEnvironmentInput,
    _principal: AuthPrincipal = Depends(require_admin_session),
):
    """Add a single environment to the poller config."""
    config = get_poller_config()
    polled = config.get("polled_environments", [])

    # Check for duplicate s3_folder
    existing = next((e for e in polled if e["s3_folder"] == env.s3_folder), None)
    if existing:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"S3 folder '{env.s3_folder}' already exists in config",
        )

    polled.append(env.model_dump())
    config["polled_environments"] = polled
    save_poller_config(config)
    return env.model_dump()


@router.put("/config/environments/{s3_folder}")
async def update_environment(
    s3_folder: str,
    env: PolledEnvironmentInput,
    _principal: AuthPrincipal = Depends(require_admin_session),
):
    """Update a single environment entry by s3_folder."""
    config = get_poller_config()
    polled = config.get("polled_environments", [])

    existing = next((e for e in polled if e["s3_folder"] == s3_folder), None)
    if not existing:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"S3 folder '{s3_folder}' not found in config",
        )

    idx = polled.index(existing)
    polled[idx] = env.model_dump()
    config["polled_environments"] = polled
    save_poller_config(config)
    return env.model_dump()


@router.delete("/config/environments/{s3_folder}", status_code=204)
async def delete_environment(
    s3_folder: str,
    _principal: AuthPrincipal = Depends(require_admin_session),
):
    """Remove an environment from the poller config."""
    config = get_poller_config()
    polled = config.get("polled_environments", [])
    original_len = len(polled)
    polled = [e for e in polled if e["s3_folder"] != s3_folder]

    if len(polled) == original_len:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"S3 folder '{s3_folder}' not found in config",
        )

    config["polled_environments"] = polled
    save_poller_config(config)
