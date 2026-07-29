"""
Monitoring ingestion endpoints — require valid ESO/OIDC admin identity.
"""

from __future__ import annotations

import asyncio
import logging
from typing import Any, Optional

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field

from ..auth import require_admin_session
from ..models.auth import AuthPrincipal
from ..services.monitoring_service import process_batch

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/api/monitoring", tags=["monitoring"])


class TestCaseResultInput(BaseModel):
    """Single test case result in a batch submission."""

    testCaseId: str
    testSubject: str = ""
    componentId: str = ""
    rawStatus: str = ""
    mappedStatus: Optional[str] = None
    responseTimeMs: Optional[float] = None
    endpoint: Optional[str] = None
    details: Optional[str] = None


class RootCauseInput(BaseModel):
    """Technical root cause for a failed test."""

    testCaseId: str
    rootCause: str = ""
    technicalDetails: Optional[str] = None
    impact: Optional[str] = None


class MonitoringRunInput(BaseModel):
    """Single monitoring run within a batch."""

    runId: Optional[str] = None
    environmentId: str
    region: str = "us-east-1"
    testDateTime: Optional[str] = None
    overallResult: str = "UNKNOWN"
    durationSeconds: Optional[float] = None
    suite: str = ""
    testName: str = ""
    agentId: Optional[str] = None
    agentAliasId: Optional[str] = None
    results: list[TestCaseResultInput] = []
    technicalRootCauseAnalysis: list[RootCauseInput] = []


class MonitoringBatchInput(BaseModel):
    """Batch monitoring submission."""

    runs: list[MonitoringRunInput] = Field(..., min_length=1)


class MonitoringBatchResponse(BaseModel):
    """Response from batch processing."""

    processed: int
    environmentsUpdated: list[str] = []
    incidentsCreated: list[str] = []
    incidentsResolved: list[str] = []
    actions: list[str] = []


@router.post("/status/batch", response_model=MonitoringBatchResponse)
async def monitoring_batch(
    body: MonitoringBatchInput,
    principal: AuthPrincipal = Depends(require_admin_session),
):
    """
    Ingest a batch of monitoring results.

    Persists run history, updates health checks, recomputes derived
    statuses, evaluates alert rules, and creates/resolves incidents.
    """
    logger.info(
        "Monitoring batch received: %d run(s) from %s",
        len(body.runs),
        principal.subject,
    )

    # Convert Pydantic models to dicts for the service
    batch_dict = {
        "runs": [run.model_dump() for run in body.runs]
    }

    result = await asyncio.to_thread(process_batch, batch_dict)

    if result.get("incidentsCreated"):
        logger.info("Auto-incidents created: %s", result["incidentsCreated"])
    if result.get("incidentsResolved"):
        logger.info("Auto-incidents resolved: %s", result["incidentsResolved"])

    return MonitoringBatchResponse(**result)
