"""Environment catalog models."""

from __future__ import annotations

from typing import Optional

from .base import CamelModel

from .enums import LifecycleStatus, Visibility


class IdentityRegistration(CamelModel):
    """Internal-only identity metadata. Never returned in display APIs."""

    internal_only: bool = True
    state: Optional[str] = None
    client_app_id: Optional[str] = None
    object_id: Optional[str] = None
    realm_url: Optional[str] = None
    air_id: Optional[str] = None
    ad_domain: Optional[str] = None
    hola: Optional[bool] = None



class Environment(CamelModel):
    """Full environment record from merged catalog."""

    id: str
    display_name: str
    tier: str
    purpose: str
    base_url: Optional[str] = None
    lifecycle_status: LifecycleStatus = LifecycleStatus.in_use
    infra_type: Optional[str] = None
    platform: str = "AWS EKS"
    aws_account_id: Optional[str] = None
    aws_account_name: Optional[str] = None
    region: str = "us-east-1"
    auto_deploy: bool = False
    approval_required: bool = False
    approval_description: Optional[str] = None
    visibility: Visibility = Visibility.internal
    identity_status: str = "not_configured"
    source_status: str = "ci_cd_only"
    needs_review: bool = False
    collapsed_by_default: bool = False
    display_order: int = 100
    identity_registration: Optional[IdentityRegistration] = None

