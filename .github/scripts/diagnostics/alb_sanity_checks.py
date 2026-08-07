#!/usr/bin/env python3
# pylint: disable=unused-argument
"""ALB Sanity Checks — RIAI environments.

Validates DNS, TLS, and ALB listener configuration for all three per-environment
Application Load Balancers:

  1. Main ALB          ({env}-riai-alb)                — front-door for all RIAI traffic
  2. IH-Agents ALB     ({env}-ih-agents-alb)           — ECS Fargate integration-hub agents
  3. Canvas Codegen ALB({env}-canvas-codegen-apps-alb) — ECS Fargate codegen workspaces

For each ALB the following tests are executed:

  T0.1 Marketplace CDN custom_domain exists and matches expected pattern (main only)
  T0.2 Marketplace CDN custom_domain resolves in DNS (main only)
  T1  CNAME matches expected domain source (Main: SSM base_url host; Others: SSM base_domain)
  T2  CNAME resolves in DNS (not NXDOMAIN)
  T3  CNAME target matches SSM alb_dns_name
  T4  ALB exists in AWS and scheme is reported
  T5  HTTPS listener (port 443) exists and uses HTTPS protocol
  T6  HTTP listener (port 80) is a redirect → not a fixed-response
  T7  Certificate is attached to the HTTPS listener
  T8  Certificate SANs cover the CNAME hostname (wildcard depth check)
  T9  Attached certificate ARN matches optional expected ARN
  T10 Certificate validity window is healthy (warn/fail before expiry)
  T11 End-to-end HTTPS connectivity (TLS 1.2 required; TLS 1.3 optional)
  T12 Route: HTTPS listener rules are retrievable and include one default rule
  T13 Route: Non-default listener rule priorities are unique
  T14 Route: Non-default listener rules include non-empty conditions
  T15 Route: Listener rule actions are well-formed and forward target groups exist
  T16 Route: Broad path rule precedence does not shadow specific routes (heuristic)
  T17 Route: Main ALB contract present (per route)
  T18 Route: Main ALB target groups have healthy targets (per route)
  T19 Route: Main ALB lightweight HTTP behavior probe (per route)
  T20 Route: Main ALB lightweight HTTP response contract check (per route)
  T21 Route: Main ALB negative-path behavior probe (per route)

Environment variables (read via SanityBase):
  ENVIRONMENT_NAME   — env name         (e.g. adobe, demo02)
  SUBDOMAIN_NAME     — subdomain prefix (e.g. adobe-bg, demo02)
  DOMAIN_NAME        — base domain      (e.g. reinventionai.accenture.com)
  REGION_NAME        — AWS region       (e.g. us-east-1)

ALB-specific environment variables:
  SKIP_ALBS                 — comma-separated ALB keys to skip: main,ih-agents,codegen
  IH_AGENTS_CNAME_OVERRIDE  — override the generated ih-agents CNAME
  CODEGEN_CNAME_OVERRIDE    — override the generated codegen CNAME
  MAIN_ALB_CERT_ARN         — optional expected ACM certificate ARN for main ALB
  IH_AGENTS_ALB_CERT_ARN    — optional expected ACM certificate ARN for ih-agents ALB
  CODEGEN_ALB_CERT_ARN      — optional expected ACM certificate ARN for codegen ALB
  ALB_CERT_EXPIRY_WARN_DAYS — optional warning threshold in days (default: 30)
  ALB_CERT_EXPIRY_FAIL_DAYS — optional failure threshold in days (default: 7)
  ALB_T4_ALLOW_INTERNET_FACING — treat internet-facing ALBs as expected in T4 (default: true)
  ALB_ROUTE_HTTP_PROBE_ENABLED — optional toggle for T19 route probes (default: true)
  ALB_ROUTE_HTTP_TIMEOUT_SECONDS — optional timeout for T19 probes (default: 5)
  ALB_ROUTE_HTTP_STRICT_TLS — optional TLS verification for T19 probes (default: true)
  ALB_ROUTE_HTTP_CONTRACT_PROBE_ENABLED — optional toggle for T20 probes (default: true)
  ALB_ROUTE_NEGATIVE_PROBE_ENABLED — optional toggle for T21 probes (default: true)
  ALB_SANITY_JSON_OUTPUT    — file path to write JSON report (optional)

Usage:
    ENVIRONMENT_NAME=adobe SUBDOMAIN_NAME=adobe-bg DOMAIN_NAME=reinventionai.accenture.com \\
        python .github/scripts/diagnostics/alb_sanity_checks.py

    ENVIRONMENT_NAME=demo02 SUBDOMAIN_NAME=demo02 DOMAIN_NAME=riai-le.accenture.com \\
    SKIP_ALBS=codegen \\
        python .github/scripts/diagnostics/alb_sanity_checks.py
"""

from __future__ import annotations

import json
import logging
import os
import socket
import ssl
import sys
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from dataclasses import dataclass
from pathlib import Path
from typing import Optional

# sys.path setup — must happen before importing local packages (utilities.*)
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import boto3                                                                        # noqa: E402  # pylint: disable=wrong-import-position
from botocore.client import BaseClient                                              # noqa: E402  # pylint: disable=wrong-import-position
from botocore.exceptions import ClientError                                         # noqa: E402  # pylint: disable=wrong-import-position

from utilities.sanity_base import SanityBase                                        # noqa: E402  # pylint: disable=wrong-import-position,import-error
from utilities.test_result import TestResult                                        # noqa: E402  # pylint: disable=wrong-import-position,import-error

COMPONENT_NAME = "alb-sanity"

_base: SanityBase = SanityBase(COMPONENT_NAME, "ALB DNS/TLS/Listener Configuration")
logger: logging.Logger = _base.logger
results: TestResult = _base.results


def _int_env(name: str, default: int) -> int:
    """Parse integer env var with safe fallback."""
    raw = os.getenv(name, "").strip()
    if not raw:
        return default
    try:
        return int(raw)
    except ValueError:
        logger.warning("Invalid integer for %s='%s'; using default=%s", name, raw, default)
        return default


def _bool_env(name: str, default: bool) -> bool:
    """Parse boolean env var with permissive true/false values."""
    raw = os.getenv(name, "").strip().lower()
    if not raw:
        return default
    if raw in {"1", "true", "yes", "y", "on"}:
        return True
    if raw in {"0", "false", "no", "n", "off"}:
        return False
    logger.warning("Invalid boolean for %s='%s'; using default=%s", name, raw, default)
    return default


ALB_CERT_EXPIRY_WARN_DAYS = _int_env("ALB_CERT_EXPIRY_WARN_DAYS", 30) # Default: 30 days before expiry is a warning
ALB_CERT_EXPIRY_FAIL_DAYS = _int_env("ALB_CERT_EXPIRY_FAIL_DAYS", 7) # Default: 7 days before expiry is a failure
ALB_T4_ALLOW_INTERNET_FACING = _bool_env("ALB_T4_ALLOW_INTERNET_FACING", True) # Default: internet-facing ALBs are expected
ALB_ROUTE_HTTP_PROBE_ENABLED = _bool_env("ALB_ROUTE_HTTP_PROBE_ENABLED", True) # Default: enable T19 route probes
ALB_ROUTE_HTTP_STRICT_TLS = _bool_env("ALB_ROUTE_HTTP_STRICT_TLS", True) # Default: verify TLS for T19 route probes
ALB_ROUTE_HTTP_TIMEOUT_SECONDS = max(1, _int_env("ALB_ROUTE_HTTP_TIMEOUT_SECONDS", 5)) # Default: 5s timeout for T19 route probes
ALB_ROUTE_HTTP_CONTRACT_PROBE_ENABLED = _bool_env("ALB_ROUTE_HTTP_CONTRACT_PROBE_ENABLED", True) # Default: enable T20 contract probes
ALB_ROUTE_NEGATIVE_PROBE_ENABLED = _bool_env("ALB_ROUTE_NEGATIVE_PROBE_ENABLED", True) # Default: enable T21 negative probes
LITELLM_INTERNAL_ALB_TEST_ENABLED = _bool_env("LITELLM_INTERNAL_ALB_TEST_ENABLED", True) # Default: run internal LiteLLM ALB probe
LITELLM_INTERNAL_ALB_TIMEOUT_SECONDS = max(1, _int_env("LITELLM_INTERNAL_ALB_TIMEOUT_SECONDS", 5)) # Default: 5s timeout

# ---------------------------------------------------------------------------
# ALB-specific config (env vars not covered by SanityBase)
# ---------------------------------------------------------------------------

_skip_raw = os.getenv("SKIP_ALBS", "")
SKIP_ALBS: set[str] = {s.strip() for s in _skip_raw.split(",") if s.strip()}

CNAME_OVERRIDES: dict[str, str] = {
    "ih-agents": os.getenv("IH_AGENTS_CNAME_OVERRIDE", ""),
    "codegen":   os.getenv("CODEGEN_CNAME_OVERRIDE", ""),
}

LITELLM_INTERNAL_ALB_NAME = os.getenv("LITELLM_INTERNAL_ALB_NAME", "").strip()
LITELLM_INTERNAL_ALB_CLUSTER_TAG_KEY = os.getenv("LITELLM_INTERNAL_ALB_CLUSTER_TAG_KEY", "elbv2.k8s.aws/cluster").strip()
LITELLM_INTERNAL_ALB_HEALTH_PATH = os.getenv("LITELLM_INTERNAL_ALB_HEALTH_PATH", "/health/liveliness").strip() or "/health/liveliness"

JSON_OUTPUT: str = os.getenv("ALB_SANITY_JSON_OUTPUT", "")

if ALB_CERT_EXPIRY_FAIL_DAYS > ALB_CERT_EXPIRY_WARN_DAYS:
    logger.warning(
        "ALB_CERT_EXPIRY_FAIL_DAYS (%d) is greater than ALB_CERT_EXPIRY_WARN_DAYS (%d). "
        "Adjusting warning threshold to match fail threshold.",
        ALB_CERT_EXPIRY_FAIL_DAYS,
        ALB_CERT_EXPIRY_WARN_DAYS,
    )
    ALB_CERT_EXPIRY_WARN_DAYS = ALB_CERT_EXPIRY_FAIL_DAYS


# ---------------------------------------------------------------------------
# Data model
# ---------------------------------------------------------------------------

@dataclass
class AlbConfig:
    """Describes one ALB and its expected DNS / SSM properties."""
    label: str           # human label, e.g. "IH-Agents ALB"
    alb_name: str        # AWS resource name, e.g. "adobe-ih-agents-alb"
    cname: str           # expected FQDN, e.g. "adobe-bg-ih-agents.reinventionai.accenture.com"
    ssm_alb_dns: str     # SSM path for raw ALB DNS name
    ssm_base_domain: str # SSM path for base_domain (empty = not applicable)
    expected_cert_arn: str = ""  # optional expected ACM cert ARN


def _main_alb_route_expectations(subdomain: str, domain: str) -> dict[str, list[dict[str, set[str]]]]:
    """Return main-ALB route contracts. Each route may have alternative match variants."""
    return {
        "keycloak": [
            {"paths": {"/keycloak", "/keycloak/*"}, "hosts": set()},
        ],
        "temporal": [
            {"paths": {"/temporal", "/temporal/*"}, "hosts": set()},
        ],
        "litellm": [
            {"paths": {"/litellm", "/litellm/*"}, "hosts": set()},
        ],
        "minio-console": [
            {"paths": {"/minio-console", "/minio-console/*"}, "hosts": set()},
        ],
        # MinIO API can be path-based or host-based depending on deployment mode.
        "minio-api": [
            {"paths": {"/minio", "/minio/*"}, "hosts": set()},
            {"paths": set(), "hosts": {f"{subdomain}-minio.{domain}"}},
        ],
    }



# ---------------------------------------------------------------------------
# ALB configuration factory
# ---------------------------------------------------------------------------

def build_alb_configs(env: str, subdomain: str, domain: str) -> dict[str, AlbConfig]:
    """Return the three standard ALB configs for an environment."""
    ssm_prefix = f"/{env}/riai"
    configs = {
        "main": AlbConfig(
            label="Main ALB",
            alb_name=f"{env}-riai-alb",
            cname=f"{subdomain}.{domain}",
            ssm_alb_dns=f"{ssm_prefix}/alb/dns_name",
            ssm_base_domain="",  # derived directly from subdomain+domain, no SSM override needed
            expected_cert_arn=os.getenv("MAIN_ALB_CERT_ARN", "").strip(),
        ),
        "ih-agents": AlbConfig(
            label="IH-Agents ALB",
            alb_name=f"{env}-ih-agents-alb",
            cname=f"{subdomain}-ih-agents.{domain}",
            ssm_alb_dns=f"{ssm_prefix}/integration_hub/ih-agents/alb_dns_name",
            ssm_base_domain=f"{ssm_prefix}/integration_hub/ih-agents/base_domain",
            expected_cert_arn=os.getenv("IH_AGENTS_ALB_CERT_ARN", "").strip(),
        ),
        "codegen": AlbConfig(
            label="Canvas Codegen ALB",
            alb_name=f"{env}-canvas-codegen-apps-alb",
            cname=f"{subdomain}-codegen-apps.{domain}",
            ssm_alb_dns=f"{ssm_prefix}/canvas/codegen-apps/alb_dns_name",
            ssm_base_domain=f"{ssm_prefix}/canvas/codegen-apps/base_domain",
            expected_cert_arn=os.getenv("CODEGEN_ALB_CERT_ARN", "").strip(),
        ),
    }
    # Apply env-var CNAME overrides
    for key, override in CNAME_OVERRIDES.items():
        if override and key in configs:
            logger.info("Overriding CNAME for '%s': %s", key, override)
            configs[key].cname = override
    return configs


# ---------------------------------------------------------------------------
# Individual test functions
# Each function records its result directly into run_results and returns any
# value needed by downstream tests (ALB ARN, listener ARN, cert ARN).
# ---------------------------------------------------------------------------

def t1_cname_pattern(
    cfg: AlbConfig,
    ssm: BaseClient,
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> None:
    """T1: SSM domain source matches expected CNAME.

    Main ALB source:
      /<env>/riai/environment/base_url (scheme stripped, host compared)

    Non-main ALB source:
      existing component-specific base_domain SSM path
    """
    check_name = "T1: CNAME pattern matches SSM base_domain"
    tc = test_case or cfg.label
    check = f"{tc} [{check_name}]" if tc else check_name

    # Main ALB has no component base_domain path; use environment base_url host.
    if cfg.label == "Main ALB":
        ssm_param = f"/{_base.ENVIRONMENT_NAME}/riai/environment/base_url"
        try:
            raw_base_url = str(ssm.get_parameter(Name=ssm_param)["Parameter"]["Value"]).strip()
        except ClientError as e:
            code = str((e.response or {}).get("Error", {}).get("Code", ""))
            if code == "ParameterNotFound":
                run_results.add_failed(check, f"SSM param not found: {ssm_param}", test_case=None)
            else:
                run_results.add_failed(check, f"Failed to read SSM param {ssm_param}: {e}", test_case=None)
            return

        parsed = urllib.parse.urlparse(raw_base_url)
        # If scheme is missing, parse again by assuming HTTPS for hostname extraction.
        if not parsed.hostname:
            parsed = urllib.parse.urlparse(f"https://{raw_base_url}")
        ssm_hostname = (parsed.hostname or "").strip().lower()
        expected_cname = cfg.cname.strip().lower()

        if not ssm_hostname:
            run_results.add_failed(
                check,
                f"Invalid base_url in {ssm_param}: '{raw_base_url}' (could not derive hostname)",
                test_case=None,
            )
            return

        if ssm_hostname == expected_cname:
            run_results.add_passed(
                check,
                f"{ssm_param} host '{ssm_hostname}' matches expected CNAME '{cfg.cname}'",
                test_case=None,
            )
            return

        run_results.add_failed(
            check,
            (
                f"{ssm_param} host '{ssm_hostname}' != expected CNAME '{cfg.cname}'. "
                f"Subsequent checks continue with expected CNAME."
            ),
            test_case=None,
        )
        return

    if not cfg.ssm_base_domain:
        run_results.add_skipped(check, "No SSM base_domain path defined for this ALB", test_case=None)
        return
    try:
        val = str(ssm.get_parameter(Name=cfg.ssm_base_domain)["Parameter"]["Value"])
    except ClientError as e:
        run_results.add_failed(check, f"SSM param not found: {cfg.ssm_base_domain} — {e}", test_case=None)
        return

    def _canonical_domain(value: str) -> str:
        return value.strip().rstrip(".").lower()

    val_normalized = _canonical_domain(val)
    expected_normalized = _canonical_domain(cfg.cname)

    # Intentional: validate against the routable service CNAME this sanity
    # script expects for the environment, not only against module defaults.
    if val_normalized == expected_normalized:
        run_results.add_passed(check, f"{cfg.ssm_base_domain} = {val}", test_case=None)
    else:
        run_results.add_failed(check,
            f"{cfg.ssm_base_domain}='{val}' != expected CNAME '{cfg.cname}'. "
            f"Update ih_agents_base_domain / codegen_apps_base_domain in tfvars.",
            test_case=None)


def t0_marketplace_custom_domain_main(
    cfg: AlbConfig,
    ssm: BaseClient,
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> None:
    """T0.1/T0.2: Validate marketplace custom domain from SSM (Main ALB only).

    Expected domain pattern:
      <SUBDOMAIN_NAME>-marketplace-cdn.<DOMAIN_NAME>

    Behavior:
      - T0.1 SKIP when parameter is missing, else PASS/FAIL on exact match.
      - T0.2 runs only when parameter exists and validates DNS resolution.
    """
    if cfg.label != "Main ALB":
        return

    tc = test_case or cfg.label
    check_name_1 = "T0.1: Marketplace CDN custom_domain exists and matches expected pattern"
    check_1 = f"{tc} [{check_name_1}]" if tc else check_name_1
    check_name_2 = "T0.2: Marketplace CDN custom_domain resolves in DNS"
    check_2 = f"{tc} [{check_name_2}]" if tc else check_name_2

    ssm_param = f"/{_base.ENVIRONMENT_NAME}/riai/marketplace/cdn/custom_domain"
    expected_domain = f"{_base.SUBDOMAIN_NAME}-marketplace-cdn.{_base.DOMAIN_NAME}"

    try:
        actual = str(ssm.get_parameter(Name=ssm_param)["Parameter"]["Value"]).strip()
    except ClientError as e:
        code = str((e.response or {}).get("Error", {}).get("Code", ""))
        if code == "ParameterNotFound":
            run_results.add_skipped(check_1, f"SSM parameter missing: {ssm_param}", test_case=None)
            run_results.add_skipped(check_2, "Skipped — T0.1 parameter missing", test_case=None)
            return
        run_results.add_failed(check_1, f"Failed to read SSM parameter {ssm_param}: {e}", test_case=None)
        run_results.add_skipped(check_2, "Skipped — T0.1 read failure", test_case=None)
        return

    parsed = urllib.parse.urlparse(actual)
    if not parsed.hostname:
        parsed = urllib.parse.urlparse(f"https://{actual}")
    actual_hostname = (parsed.hostname or "").strip().lower()
    expected_hostname = expected_domain.strip().lower()

    if not actual_hostname:
        run_results.add_failed(
            check_1,
            f"{ssm_param}='{actual}' is invalid (could not derive hostname)",
            test_case=None,
        )
        run_results.add_failed(
            check_2,
            f"DNS resolution skipped due to invalid hostname value in {ssm_param}: '{actual}'",
            test_case=None,
        )
        return

    if actual_hostname == expected_hostname:
        run_results.add_passed(
            check_1,
            f"{ssm_param} host '{actual_hostname}' matches expected '{expected_domain}'",
            test_case=None,
        )
    else:
        run_results.add_failed(
            check_1,
            f"{ssm_param} host '{actual_hostname}' != expected '{expected_domain}' (raw value: '{actual}')",
            test_case=None,
        )

    try:
        infos = socket.getaddrinfo(actual_hostname, None)
        ips: set[str] = {str(item[4][0]) for item in infos}
        run_results.add_passed(check_2, f"Resolved to IPs: {', '.join(sorted(ips))}", test_case=None)
    except socket.gaierror as e:
        run_results.add_failed(check_2, f"DNS resolution failed for '{actual_hostname}': {e}", test_case=None)


def t2_dns_resolution(
    cfg: AlbConfig,
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> set[str]:
    """T2: CNAME resolves in DNS. Returns the resolved IP set (empty set on failure)."""
    check_name = f"T2: CNAME '{cfg.cname}' resolves in DNS"
    tc = test_case or cfg.label
    check = f"{tc} [{check_name}]" if tc else check_name

    try:
        infos = socket.getaddrinfo(cfg.cname, None)
        ips: set[str] = {str(i[4][0]) for i in infos}
        run_results.add_passed(check, f"Resolved to IPs: {', '.join(sorted(ips))}", test_case=None)
        return ips
    except socket.gaierror as e:
        run_results.add_failed(check, f"DNS resolution failed: {e}", test_case=None)
        return set()


def t3_cname_matches_alb(
    cfg: AlbConfig,
    cname_ips: set[str],
    ssm: BaseClient,
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> None:
    """T3: CNAME resolves to IPs that overlap with the SSM alb_dns_name.

    Compares IP sets rather than hostnames — socket.getfqdn() performs a
    reverse PTR lookup and returns EC2 instance names, not ALB DNS names.
    """
    check_name = "T3: CNAME overlaps IPs with SSM alb_dns_name"
    tc = test_case or cfg.label
    check = f"{tc} [{check_name}]" if tc else check_name

    if not cname_ips:
        run_results.add_skipped(check, "Skipped — T2 DNS resolution failed", test_case=None)
        return
    try:
        alb_dns = ssm.get_parameter(Name=cfg.ssm_alb_dns)["Parameter"]["Value"]
    except ClientError as e:
        run_results.add_failed(check, f"SSM param not found: {cfg.ssm_alb_dns} — {e}", test_case=None)
        return

    try:
        alb_infos = socket.getaddrinfo(alb_dns, None)
        alb_ips: set[str] = {str(i[4][0]) for i in alb_infos}
    except socket.gaierror as e:
        run_results.add_failed(check,
            f"Could not resolve SSM alb_dns_name '{alb_dns}': {e}", test_case=None)
        return

    overlap = cname_ips & alb_ips
    if overlap:
        run_results.add_passed(check,
            f"CNAME IPs {sorted(cname_ips)} overlap with ALB '{alb_dns}' IPs {sorted(alb_ips)}",
            test_case=None)
    else:
        run_results.add_failed(check,
            f"CNAME resolves to {sorted(cname_ips)} but SSM alb_dns_name '{alb_dns}' "
            f"resolves to {sorted(alb_ips)}. "
            f"CNAME likely points to the wrong ALB (e.g. main ALB instead of agents ALB).",
            test_case=None)


def t4_alb_exists(
    cfg: AlbConfig,
    elb: BaseClient,
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> Optional[str]:
    """T4: ALB exists in AWS. Returns ALB ARN or None on failure."""
    check_name = f"T4: ALB '{cfg.alb_name}' exists in AWS"
    tc = test_case or cfg.label
    check = f"{tc} [{check_name}]" if tc else check_name

    try:
        resp = elb.describe_load_balancers(Names=[cfg.alb_name])
        alb = resp["LoadBalancers"][0]
        scheme = alb["Scheme"]
        arn = alb["LoadBalancerArn"]
        note = " — internet-facing (public)" if scheme == "internet-facing" else ""
        if scheme == "internet-facing":
            if ALB_T4_ALLOW_INTERNET_FACING:
                run_results.add_passed(
                    check,
                    f"Scheme: {scheme}{note} (allowed by ALB_T4_ALLOW_INTERNET_FACING=true)",
                    test_case=None,
                )
            else:
                run_results.add_warned(check, f"Scheme: {scheme}{note}", test_case=None)
        else:
            run_results.add_passed(check, f"Scheme: {scheme}", test_case=None)
        return arn
    except ClientError as e:
        run_results.add_failed(check, f"ALB not found: {e}", test_case=None)
        return None


def t5_https_listener_exists(
    cfg: AlbConfig,
    alb_arn: Optional[str],
    elb: BaseClient,
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> Optional[str]:
    """T5: HTTPS listener (port 443) exists with HTTPS protocol.

    Returns listener ARN or None on failure.
    """
    check_name = "T5: HTTPS listener (port 443) exists on ALB"
    tc = test_case or cfg.label
    check = f"{tc} [{check_name}]" if tc else check_name

    if not alb_arn:
        run_results.add_skipped(check, "Skipped — ALB ARN not available (T4 failed)", test_case=None)
        return None
    try:
        listeners = elb.describe_listeners(LoadBalancerArn=alb_arn)["Listeners"]
        https = [ln for ln in listeners if ln["Port"] == 443]
        if https:
            listener = https[0]
            protocol = str(listener.get("Protocol", "")).upper()
            if protocol != "HTTPS":
                run_results.add_failed(
                    check,
                    f"Port 443 listener uses protocol '{protocol}' (expected 'HTTPS').",
                    test_case=None,
                )
                return None
            run_results.add_passed(check, f"HTTPS listener ARN: {listener['ListenerArn']}", test_case=None)
            return listener["ListenerArn"]
        ports = [str(ln["Port"]) for ln in listeners]
        run_results.add_failed(check,
            f"No port 443 listener found. Existing ports: {', '.join(ports)}. "
            f"Certificate not configured — ih-agents/codegen module may be partially deployed.",
            test_case=None)
        return None
    except ClientError as e:
        run_results.add_failed(check, f"Failed to describe listeners: {e}", test_case=None)
        return None


def t6_http_redirect_active(
    cfg: AlbConfig,
    alb_arn: Optional[str],
    elb: BaseClient,
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> None:
    """T6: HTTP listener (port 80) uses redirect action, not fixed-response."""
    check_name = "T6: HTTP listener (port 80) redirects to HTTPS"
    tc = test_case or cfg.label
    check = f"{tc} [{check_name}]" if tc else check_name

    if not alb_arn:
        run_results.add_skipped(check, "Skipped — ALB ARN not available (T4 failed)", test_case=None)
        return
    try:
        listeners = elb.describe_listeners(LoadBalancerArn=alb_arn)["Listeners"]
        http = [ln for ln in listeners if ln["Port"] == 80]
        if not http:
            run_results.add_failed(check, "No port 80 listener found.", test_case=None)
            return
        action_type = http[0]["DefaultActions"][0]["Type"]
        if action_type == "redirect":
            run_results.add_passed(check, "Port 80 -> redirect to HTTPS (HTTP_301)", test_case=None)
        else:
            run_results.add_failed(check,
                f"Port 80 default action is '{action_type}' (expected 'redirect'). "
                f"HTTP traffic will not be upgraded to HTTPS.",
                test_case=None)
    except ClientError as e:
        run_results.add_failed(check, f"Failed to describe listeners: {e}", test_case=None)


def t7_certificate_attached(
    cfg: AlbConfig,
    https_listener_arn: Optional[str],
    elb: BaseClient,
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> Optional[str]:
    """T7: Certificate is attached to the HTTPS listener. Returns cert ARN or None."""
    check_name = "T7: TLS certificate attached to HTTPS listener"
    tc = test_case or cfg.label
    check = f"{tc} [{check_name}]" if tc else check_name

    if not https_listener_arn:
        run_results.add_skipped(check, "Skipped — HTTPS listener not available (T5 failed)", test_case=None)
        return None
    try:
        listeners = elb.describe_listeners(ListenerArns=[https_listener_arn])["Listeners"]
        certs = listeners[0].get("Certificates", [])
        if certs:
            cert_arn = certs[0]["CertificateArn"]
            run_results.add_passed(check, f"Certificate ARN: {cert_arn}", test_case=None)
            return cert_arn
        run_results.add_failed(check, "No certificate found on HTTPS listener.", test_case=None)
        return None
    except ClientError as e:
        run_results.add_failed(check, f"Failed to describe listener: {e}", test_case=None)
        return None


def t8_certificate_covers_hostname(
    cfg: AlbConfig,
    cert_arn: Optional[str],
    acm: BaseClient,
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> None:
    """T8: Certificate SANs cover the CNAME hostname (wildcard depth check)."""
    check_name = f"T8: Certificate covers CNAME hostname '{cfg.cname}'"
    tc = test_case or cfg.label
    check = f"{tc} [{check_name}]" if tc else check_name

    if not cert_arn:
        run_results.add_skipped(check, "Skipped — certificate ARN not available (T7 failed)", test_case=None)
        return
    try:
        cert = acm.describe_certificate(CertificateArn=cert_arn)["Certificate"]
        sans: list[str] = cert.get("SubjectAlternativeNames", [cert.get("DomainName", "")])
        cert_status = cert.get("Status", "UNKNOWN")

        if cert_status != "ISSUED":
            run_results.add_failed(check, f"Certificate status is '{cert_status}' (expected ISSUED)", test_case=None)
            return

        def matches(hostname: str, pattern: str) -> bool:
            if pattern.startswith("*."):
                suffix = pattern[2:]
                if hostname.endswith("." + suffix):
                    left = hostname[: -(len(suffix) + 1)]
                    return "." not in left  # single-level wildcard only
                return False
            return hostname.lower() == pattern.lower()

        covered = [s for s in sans if matches(cfg.cname, s)]
        if covered:
            run_results.add_passed(check,
                f"Covered by SAN: {covered[0]}  (all SANs: {', '.join(sans)})", test_case=None)
            return

        # Diagnose depth issue
        cert_wildcards = [s for s in sans if s.startswith("*.")]
        depth_issues = []
        for wc in cert_wildcards:
            suffix = wc[2:]
            if cfg.cname.endswith("." + suffix):
                left = cfg.cname[: -(len(suffix) + 1)]
                if "." in left:
                    depth_issues.append(
                        f"'{cfg.cname}' is {left.count('.') + 2} levels deep under '{suffix}' "
                        f"but '{wc}' only covers 1 level"
                    )
        detail = f"Certificate SANs: {', '.join(sans)}."
        if depth_issues:
            detail += f" Depth issue: {'; '.join(depth_issues)}. Use a single-level hostname."
        else:
            detail += " Hostname does not match any SAN entry."
        run_results.add_failed(check, detail, test_case=None)

    except ClientError as e:
        run_results.add_failed(check, f"Failed to describe certificate: {e}", test_case=None)


def t11_end_to_end_https(
    cfg: AlbConfig,
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> None:
    """T11: End-to-end HTTPS connectivity with explicit TLS version probes.

    Enforces TLS 1.2 support as a required baseline and reports TLS 1.3
    support as optional informational context.
    """
    check_name = f"T11: E2E TLS for '{cfg.cname}' (TLS 1.2 / TLS 1.3)"
    tc = test_case or cfg.label
    check = f"{tc} [{check_name}]" if tc else check_name

    def _handshake_with_context(context: ssl.SSLContext) -> tuple[Optional[str], Optional[str], Optional[str]]:
        """Return (protocol, cipher, error_text) for one TLS handshake attempt."""
        try:
            with socket.create_connection((cfg.cname, 443), timeout=10) as sock:
                with context.wrap_socket(sock, server_hostname=cfg.cname) as ssock:
                    protocol = str(ssock.version() or "unknown")
                    cipher_info = ssock.cipher()
                    cipher_name = str(cipher_info[0]) if cipher_info else "unknown"
                    return protocol, cipher_name, None
        except ssl.SSLCertVerificationError as e:
            return None, None, (
                f"SSL certificate verification failed: {e}. "
                f"Certificate does not cover '{cfg.cname}' — check T8."
            )
        except ssl.SSLError as e:
            return None, None, f"SSL error: {e}"
        except (socket.gaierror, socket.timeout, OSError) as e:
            return None, None, f"Connection failed: {e}"

    # Required baseline: enforce TLS 1.2 support explicitly.
    context_12 = ssl.create_default_context()
    context_12.minimum_version = ssl.TLSVersion.TLSv1_2
    context_12.maximum_version = ssl.TLSVersion.TLSv1_2
    protocol_12, cipher_12, error_12 = _handshake_with_context(context_12)
    if error_12:
        run_results.add_failed(check, f"TLS 1.2 handshake failed (required): {error_12}", test_case=None)
        return

    detail = f"TLS 1.2 supported. Negotiated protocol: {protocol_12}, cipher: {cipher_12};"

    # Optional probe: check whether TLS 1.3 is also available.
    if hasattr(ssl.TLSVersion, "TLSv1_3"):
        context_13 = ssl.create_default_context()
        context_13.minimum_version = ssl.TLSVersion.TLSv1_3
        context_13.maximum_version = ssl.TLSVersion.TLSv1_3
        protocol_13, cipher_13, error_13 = _handshake_with_context(context_13)
        if error_13:
            detail += f" TLS 1.3 optional probe: not supported or unavailable ({error_13})."
        else:
            detail += f" TLS 1.3 supported. Negotiated protocol: {protocol_13}, cipher: {cipher_13}."
    else:
        detail += " TLS 1.3 probe skipped (runtime does not expose TLSv1_3 constant)."

    run_results.add_passed(check, detail, test_case=None)


def t9_certificate_expected_arn(
    cfg: AlbConfig,
    cert_arn: Optional[str],
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> None:
    """T9: Validate attached cert ARN against optional expected ARN config.

    This check enforces exact ARN pinning only when an expected ARN is
    provided via environment configuration.
    """
    check_name = "T9: Attached certificate ARN matches configured expected ARN (optional pinning)"
    tc = test_case or cfg.label
    check = f"{tc} [{check_name}]" if tc else check_name

    if not cfg.expected_cert_arn:
        run_results.add_skipped(
            check,
            "No expected certificate ARN configured for this ALB; exact ARN matching check skipped by design.",
            test_case=None,
        )
        return
    if not cert_arn:
        run_results.add_skipped(check, "Skipped — certificate ARN not available (T7 failed)", test_case=None)
        return

    if cert_arn == cfg.expected_cert_arn:
        run_results.add_passed(check, f"Attached certificate matches expected ARN: {cert_arn}", test_case=None)
    else:
        run_results.add_failed(
            check,
            f"Attached certificate ARN '{cert_arn}' does not match expected '{cfg.expected_cert_arn}'.",
            test_case=None,
        )


def t10_certificate_expiry_window(
    cfg: AlbConfig,
    cert_arn: Optional[str],
    acm: BaseClient,
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> None:
    """T10: Validate certificate expiry against warning/failure windows."""
    check_name = "T10: Certificate validity window is healthy"
    tc = test_case or cfg.label
    check = f"{tc} [{check_name}]" if tc else check_name

    if not cert_arn:
        run_results.add_skipped(check, "Skipped — certificate ARN not available (T7 failed)", test_case=None)
        return

    try:
        cert = acm.describe_certificate(CertificateArn=cert_arn)["Certificate"]
    except ClientError as e:
        run_results.add_failed(check, f"Failed to describe certificate: {e}", test_case=None)
        return

    not_after = cert.get("NotAfter")
    if not not_after:
        run_results.add_failed(check, "Certificate has no NotAfter field in ACM response.", test_case=None)
        return

    if not isinstance(not_after, datetime):
        run_results.add_failed(check, f"Unexpected NotAfter type: {type(not_after).__name__}", test_case=None)
        return

    expiry_utc = not_after if not_after.tzinfo else not_after.replace(tzinfo=timezone.utc)
    now_utc = datetime.now(timezone.utc)
    remaining_days = int((expiry_utc - now_utc).total_seconds() // 86400)

    if remaining_days < 0:
        run_results.add_failed(
            check,
            f"Certificate expired {-remaining_days} day(s) ago on {expiry_utc.isoformat()}.",
            test_case=None,
        )
        return

    if remaining_days <= ALB_CERT_EXPIRY_FAIL_DAYS:
        run_results.add_failed(
            check,
            (
                f"Certificate expires in {remaining_days} day(s) on {expiry_utc.isoformat()} "
                f"(<= fail threshold {ALB_CERT_EXPIRY_FAIL_DAYS} days)."
            ),
            test_case=None,
        )
    elif remaining_days <= ALB_CERT_EXPIRY_WARN_DAYS:
        run_results.add_warned(
            check,
            (
                f"Certificate expires in {remaining_days} day(s) on {expiry_utc.isoformat()} "
                f"(<= warning threshold {ALB_CERT_EXPIRY_WARN_DAYS} days)."
            ),
            test_case=None,
        )
    else:
        run_results.add_passed(
            check,
            (
                f"Certificate expires in {remaining_days} day(s) on {expiry_utc.isoformat()} "
                f"(thresholds: warn<={ALB_CERT_EXPIRY_WARN_DAYS}, fail<={ALB_CERT_EXPIRY_FAIL_DAYS})."
            ),
            test_case=None,
        )


def t12_listener_rules_retrievable(
    cfg: AlbConfig,
    https_listener_arn: Optional[str],
    elb: BaseClient,
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> list[dict]:
    """T12: Retrieve HTTPS listener rules and validate default-rule presence."""
    check_name = "T12 Route: HTTPS listener rules are retrievable with exactly one default rule"
    tc = test_case or cfg.label
    check = f"{tc} [{check_name}]" if tc else check_name

    if not https_listener_arn:
        run_results.add_skipped(check, "Skipped — HTTPS listener not available (T5 failed)", test_case=None)
        return []

    try:
        rules = elb.describe_rules(ListenerArn=https_listener_arn).get("Rules", [])
    except ClientError as e:
        run_results.add_failed(check, f"Failed to describe listener rules: {e}", test_case=None)
        return []

    default_rules = [r for r in rules if str(r.get("Priority", "")).lower() == "default"]
    if len(default_rules) != 1:
        run_results.add_failed(
            check,
            f"Expected exactly one default rule, found {len(default_rules)} (total rules: {len(rules)}).",
            test_case=None,
        )
        return rules

    run_results.add_passed(check, f"Retrieved {len(rules)} rules; default rule count is 1.", test_case=None)
    return rules


def t13_rule_priorities_unique(
    cfg: AlbConfig,
    rules: list[dict],
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> None:
    """T13: Ensure non-default listener priorities are unique."""
    check_name = "T13 Route: Non-default listener rule priorities are unique"
    tc = test_case or cfg.label
    check = f"{tc} [{check_name}]" if tc else check_name

    if not rules:
        run_results.add_skipped(check, "Skipped — listener rules unavailable (T12 failed)", test_case=None)
        return

    priorities = [str(r.get("Priority", "")) for r in rules if str(r.get("Priority", "")).lower() != "default"]
    duplicates = sorted({p for p in priorities if priorities.count(p) > 1})

    if duplicates:
        run_results.add_failed(check, f"Duplicate listener priorities detected: {', '.join(duplicates)}", test_case=None)
        return

    run_results.add_passed(check, f"No duplicate priorities across {len(priorities)} non-default rules.", test_case=None)


def _condition_values(condition: dict) -> list[str]:
    """Extract condition values across legacy and config-based ELB rule schemas."""
    direct = condition.get("Values", []) or []
    if direct:
        return [str(v) for v in direct if str(v).strip()]

    host_values = ((condition.get("HostHeaderConfig") or {}).get("Values") or [])
    if host_values:
        return [str(v) for v in host_values if str(v).strip()]

    path_values = ((condition.get("PathPatternConfig") or {}).get("Values") or [])
    if path_values:
        return [str(v) for v in path_values if str(v).strip()]

    return []


def t14_rules_have_nonempty_conditions(
    cfg: AlbConfig,
    rules: list[dict],
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> None:
    """T14: Validate non-default rules have meaningful, non-empty conditions."""
    check_name = "T14 Route: Non-default listener rules include non-empty conditions"
    tc = test_case or cfg.label
    check = f"{tc} [{check_name}]" if tc else check_name

    if not rules:
        run_results.add_skipped(check, "Skipped — listener rules unavailable (T12 failed)", test_case=None)
        return

    invalid_rules: list[str] = []
    for rule in rules:
        priority = str(rule.get("Priority", ""))
        if priority.lower() == "default":
            continue

        conditions = rule.get("Conditions", []) or []
        if not conditions:
            invalid_rules.append(f"{priority} (no conditions)")
            continue

        has_values = any(_condition_values(c) for c in conditions)
        if not has_values:
            invalid_rules.append(f"{priority} (empty condition values)")

    if invalid_rules:
        run_results.add_failed(
            check,
            f"Invalid non-default rule conditions: {', '.join(invalid_rules)}",
            test_case=None,
        )
        return

    run_results.add_passed(check, "All non-default rules contain non-empty conditions.", test_case=None)


def _extract_forward_target_group_arns(action: dict) -> list[str]:
    """Return all target group ARNs referenced by a forward action."""
    arns: list[str] = []
    direct = action.get("TargetGroupArn")
    if direct:
        arns.append(str(direct))

    forward_cfg = action.get("ForwardConfig") or {}
    for tg in forward_cfg.get("TargetGroups", []) or []:
        arn = tg.get("TargetGroupArn")
        if arn:
            arns.append(str(arn))

    return arns


def _rule_path_values(rule: dict) -> set[str]:
    """Extract all path-pattern values from a listener rule."""
    out: set[str] = set()
    for cond in rule.get("Conditions", []) or []:
        field = str(cond.get("Field", "")).lower()
        if field != "path-pattern":
            continue
        out.update(_condition_values(cond))
    return out


def _rule_host_values(rule: dict) -> set[str]:
    """Extract all host-header values from a listener rule."""
    out: set[str] = set()
    for cond in rule.get("Conditions", []) or []:
        field = str(cond.get("Field", "")).lower()
        if field != "host-header":
            continue
        out.update(_condition_values(cond))
    return out


def t15_rule_actions_well_formed(
    cfg: AlbConfig,
    rules: list[dict],
    elb: BaseClient,
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> None:
    """T15: Validate action schema and referenced forward target groups."""
    check_name = "T15 Route: Listener rule actions are well-formed and target groups exist"
    tc = test_case or cfg.label
    check = f"{tc} [{check_name}]" if tc else check_name

    if not rules:
        run_results.add_skipped(check, "Skipped — listener rules unavailable (T12 failed)", test_case=None)
        return

    allowed_types = {"forward", "redirect", "fixed-response", "authenticate-cognito", "authenticate-oidc"}
    issues: list[str] = []
    target_group_arns: set[str] = set()

    for rule in rules:
        priority = str(rule.get("Priority", "default"))
        actions = rule.get("Actions", []) or []
        if not actions:
            issues.append(f"priority {priority}: no actions")
            continue

        for action in actions:
            action_type = str(action.get("Type", "")).lower()
            if action_type not in allowed_types:
                issues.append(f"priority {priority}: unsupported action type '{action_type}'")
                continue

            if action_type == "forward":
                arns = _extract_forward_target_group_arns(action)
                if not arns:
                    issues.append(f"priority {priority}: forward action missing target group ARN")
                else:
                    target_group_arns.update(arns)
            elif action_type == "redirect":
                if not action.get("RedirectConfig"):
                    issues.append(f"priority {priority}: redirect action missing RedirectConfig")
            elif action_type == "fixed-response":
                fixed = action.get("FixedResponseConfig") or {}
                if not fixed.get("StatusCode"):
                    issues.append(f"priority {priority}: fixed-response action missing StatusCode")

    if issues:
        run_results.add_failed(check, "; ".join(issues), test_case=None)
        return

    if target_group_arns:
        try:
            # API supports batching; keep chunking conservative.
            arns_list = sorted(target_group_arns)
            for i in range(0, len(arns_list), 20):
                chunk = arns_list[i : i + 20]
                elb.describe_target_groups(TargetGroupArns=chunk)
        except ClientError as e:
            run_results.add_failed(check, f"Failed to resolve referenced target groups: {e}", test_case=None)
            return

    run_results.add_passed(
        check,
        f"Validated actions across {len(rules)} rules; referenced target groups: {len(target_group_arns)}.",
        test_case=None,
    )


def _is_broad_path(path_value: str) -> bool:
    normalized = path_value.strip()
    return normalized in {"*", "/*"}


def t16_broad_path_shadowing_heuristic(
    cfg: AlbConfig,
    rules: list[dict],
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> None:
    """T16: Warn when broad path rules may shadow more specific routes."""
    check_name = "T16 Route: Broad path rule precedence heuristic"
    tc = test_case or cfg.label
    check = f"{tc} [{check_name}]" if tc else check_name

    if not rules:
        run_results.add_skipped(check, "Skipped — listener rules unavailable (T12 failed)", test_case=None)
        return

    non_defaults = []
    for rule in rules:
        priority = str(rule.get("Priority", ""))
        if priority.lower() == "default":
            continue
        try:
            priority_num = int(priority)
        except ValueError:
            continue

        host_values: set[str] = set()
        path_values: set[str] = set()
        for cond in rule.get("Conditions", []) or []:
            field = str(cond.get("Field", "")).lower()
            values = _condition_values(cond)
            if field == "host-header":
                host_values.update(values)
            if field == "path-pattern":
                path_values.update(values)

        non_defaults.append((priority_num, host_values, path_values, rule.get("RuleArn", "unknown")))

    non_defaults.sort(key=lambda item: item[0])

    warnings: list[str] = []
    for i, current in enumerate(non_defaults):
        curr_prio, curr_hosts, curr_paths, _ = current
        if not any(_is_broad_path(p) for p in curr_paths):
            continue

        for later in non_defaults[i + 1 :]:
            later_prio, later_hosts, later_paths, _ = later
            if not later_paths:
                continue
            if all(_is_broad_path(p) for p in later_paths):
                continue

            # Potential overlap when either host set is empty (catch-all) or intersects.
            host_overlap = (not curr_hosts or not later_hosts or bool(curr_hosts & later_hosts))
            if host_overlap:
                warnings.append(f"broad rule priority {curr_prio} before specific rule priority {later_prio}")

    if warnings:
        run_results.add_warned(check, "; ".join(warnings), test_case=None)
    else:
        run_results.add_passed(check, "No obvious broad-path shadowing detected.", test_case=None)


def t17_main_alb_route_contracts(
    cfg: AlbConfig,
    rules: list[dict],
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> dict[str, list[dict]]:
    """T17: Ensure main ALB contains expected component route contracts (one row per route)."""
    tc = test_case or cfg.label
    route_expectations = _main_alb_route_expectations(_base.SUBDOMAIN_NAME, _base.DOMAIN_NAME)

    if cfg.label != "Main ALB":
        for route_name in route_expectations:
            check_name = f"T17 Route({route_name}): Main ALB contract present"
            check = f"{tc} [{check_name}]" if tc else check_name
            run_results.add_skipped(check, "Not applicable for non-main ALBs.", test_case=None)
        return {}

    if not rules:
        for route_name in route_expectations:
            check_name = f"T17 Route({route_name}): Main ALB contract present"
            check = f"{tc} [{check_name}]" if tc else check_name
            run_results.add_skipped(check, "Skipped — listener rules unavailable (T12 failed)", test_case=None)
        return {}

    matched_by_contract: dict[str, list[dict]] = {}
    observed_paths: set[str] = set()
    observed_hosts: set[str] = set()

    non_default_rules = [r for r in rules if str(r.get("Priority", "")).lower() != "default"]
    for rule in non_default_rules:
        observed_paths.update(_rule_path_values(rule))
        observed_hosts.update(_rule_host_values(rule))

    for route_name, variants in route_expectations.items():
        check_name = f"T17 Route({route_name}): Main ALB contract present"
        check = f"{tc} [{check_name}]" if tc else check_name
        matched_rules: list[dict] = []
        for rule in non_default_rules:
            paths = _rule_path_values(rule)
            hosts = _rule_host_values(rule)

            for variant in variants:
                expected_paths = variant["paths"]
                expected_hosts = variant["hosts"]
                paths_ok = (not expected_paths) or expected_paths.issubset(paths)
                hosts_ok = (not expected_hosts) or expected_hosts.issubset(hosts)
                if paths_ok and hosts_ok:
                    matched_rules.append(rule)
                    break

        if matched_rules:
            matched_by_contract[route_name] = matched_rules
            run_results.add_passed(
                check,
                f"Found {len(matched_rules)} matching listener rule(s).",
                test_case=None,
            )
        else:
            run_results.add_failed(
                check,
                (
                    f"No matching listener rule found. "
                    f"Observed path patterns: {sorted(observed_paths)}. "
                    f"Observed host patterns: {sorted(observed_hosts)}"
                ),
                test_case=None,
            )

    return matched_by_contract


def t18_main_alb_route_target_health(
    cfg: AlbConfig,
    route_rules: dict[str, list[dict]],
    elb: BaseClient,
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> None:
    """T18: Ensure matched main-ALB route contracts have healthy targets (one row per route)."""
    tc = test_case or cfg.label
    route_expectations = _main_alb_route_expectations(_base.SUBDOMAIN_NAME, _base.DOMAIN_NAME)

    if cfg.label != "Main ALB":
        for route_name in route_expectations:
            check_name = f"T18 Route({route_name}): Target group has healthy targets"
            check = f"{tc} [{check_name}]" if tc else check_name
            run_results.add_skipped(check, "Not applicable for non-main ALBs.", test_case=None)
        return

    for route_name in route_expectations:
        check_name = f"T18 Route({route_name}): Target group has healthy targets"
        check = f"{tc} [{check_name}]" if tc else check_name

        matched_rules = route_rules.get(route_name, [])
        if not matched_rules:
            run_results.add_skipped(check, "Skipped — route contract not satisfied (T17 not passed)", test_case=None)
            continue

        tg_arns: set[str] = set()
        for rule in matched_rules:
            for action in rule.get("Actions", []) or []:
                if str(action.get("Type", "")).lower() == "forward":
                    tg_arns.update(_extract_forward_target_group_arns(action))

        if not tg_arns:
            run_results.add_failed(check, "No forward target groups found for this route.", test_case=None)
            continue

        state_counts: dict[str, int] = {}
        total_healthy = 0
        route_api_error: str = ""
        for tg_arn in sorted(tg_arns):
            try:
                health_descriptions = elb.describe_target_health(TargetGroupArn=tg_arn).get("TargetHealthDescriptions", [])
            except ClientError as e:
                route_api_error = str(e)
                break

            for item in health_descriptions:
                state = str((item.get("TargetHealth") or {}).get("State", "unknown"))
                state_counts[state] = state_counts.get(state, 0) + 1
                if state == "healthy":
                    total_healthy += 1

        if route_api_error:
            run_results.add_failed(check, f"Failed to describe target health: {route_api_error}", test_case=None)
            continue

        if total_healthy > 0:
            run_results.add_passed(
                check,
                f"Healthy targets: {total_healthy}. Target groups: {len(tg_arns)}. States: {state_counts}",
                test_case=None,
            )
        else:
            run_results.add_failed(
                check,
                f"No healthy targets found. Target groups: {len(tg_arns)}. States: {state_counts}",
                test_case=None,
            )


def _is_minio_api_host_mode(route_rules: dict[str, list[dict]], subdomain: str, domain: str) -> bool:
    """Return True when matched minio-api rule uses host-header subdomain mode."""
    expected_host = f"{subdomain}-minio.{domain}".lower()
    for rule in route_rules.get("minio-api", []):
        hosts = {h.lower() for h in _rule_host_values(rule)}
        if expected_host in hosts:
            return True
    return False


def _route_base_url(route_name: str, cfg: AlbConfig, route_rules: dict[str, list[dict]]) -> str:
    """Return canonical route base URL for a main-ALB route.

    Critical path note:
      minio-api can be either path-routed on the main host or host-routed on
      <subdomain>-minio.<domain>. This helper centralizes that decision so T19,
      T20, and T21 probe the same target origin.
    """
    base_main = f"https://{cfg.cname}"
    if route_name == "keycloak":
        return f"{base_main}/keycloak"
    if route_name == "temporal":
        return f"{base_main}/temporal"
    if route_name == "litellm":
        return f"{base_main}/litellm"
    if route_name == "minio-console":
        return f"{base_main}/minio-console"
    if route_name == "minio-api":
        if _is_minio_api_host_mode(route_rules, _base.SUBDOMAIN_NAME, _base.DOMAIN_NAME):
            return f"https://{_base.SUBDOMAIN_NAME}-minio.{_base.DOMAIN_NAME}/minio"
        return f"{base_main}/minio"
    return base_main


def _route_probe_url(route_name: str, cfg: AlbConfig, route_rules: dict[str, list[dict]]) -> str:
    """Build positive-path probe URL used by T19/T20 contract checks."""
    base_route = _route_base_url(route_name, cfg, route_rules)
    if route_name == "keycloak":
        return f"{base_route}/health/live"
    if route_name == "temporal":
        return base_route
    if route_name == "litellm":
        return f"{base_route}/health/liveliness"
    if route_name == "minio-console":
        return f"{base_route}/login/"
    if route_name == "minio-api":
        return f"{base_route}/health/live"
    return base_route


def _probe_status_allowed(route_name: str, status: int) -> bool:
    """Return True when HTTP status is acceptable for the route probe."""
    if route_name == "minio-console":
        return status in {200, 401, 403} or 300 <= status < 400
    return status == 200


def _http_get(url: str, timeout_seconds: int, ssl_context: ssl.SSLContext) -> tuple[int, dict[str, str], bytes, Optional[str]]:
    """Perform a lightweight GET and normalize responses for probe tests.

    Returns:
        (status_code, lowercase_headers, body_bytes, error_text)

    Behavior:
        HTTPError responses are treated as valid HTTP outcomes and return status,
        headers, and body with error_text=None.
        Network/TLS/socket errors return status=0 and error_text populated.
    """
    req = urllib.request.Request(
        url,
        method="GET",
        headers={
            "User-Agent": "alb-sanity-route-probe/1.0",
            "Accept": "*/*",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout_seconds, context=ssl_context) as resp:
            status = int(getattr(resp, "status", 0) or 0)
            headers = {str(k).lower(): str(v) for k, v in resp.headers.items()}
            body = resp.read(4096)
            return status, headers, body, None
    except urllib.error.HTTPError as e:
        status = int(getattr(e, "code", 0) or 0)
        headers = {str(k).lower(): str(v) for k, v in getattr(e, "headers", {}).items()}
        try:
            body = e.read(4096)
        except Exception:  # pylint: disable=broad-except
            body = b""
        return status, headers, body, None
    except (urllib.error.URLError, socket.timeout, ssl.SSLError, OSError) as e:
        return 0, {}, b"", str(e)


def _build_ssl_context(strict_tls: bool) -> ssl.SSLContext:
    """Build TLS context for route probes.

    Uses public SSLContext flags for non-strict mode instead of private ssl APIs.
    """
    context = ssl.create_default_context()
    if not strict_tls:
        context.check_hostname = False
        context.verify_mode = ssl.CERT_NONE
    return context


def t19_main_alb_route_http_behavior(
    cfg: AlbConfig,
    route_rules: dict[str, list[dict]],
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> None:
    """T19: Lightweight HTTP probe per main-ALB route with expected status checks."""
    tc = test_case or cfg.label
    route_expectations = _main_alb_route_expectations(_base.SUBDOMAIN_NAME, _base.DOMAIN_NAME)

    if cfg.label != "Main ALB":
        for route_name in route_expectations:
            check_name = f"T19 Route({route_name}): Lightweight HTTP behavior probe"
            check = f"{tc} [{check_name}]" if tc else check_name
            run_results.add_skipped(check, "Not applicable for non-main ALBs.", test_case=None)
        return

    if not ALB_ROUTE_HTTP_PROBE_ENABLED:
        for route_name in route_expectations:
            check_name = f"T19 Route({route_name}): Lightweight HTTP behavior probe"
            check = f"{tc} [{check_name}]" if tc else check_name
            run_results.add_skipped(check, "Skipped — ALB_ROUTE_HTTP_PROBE_ENABLED=false", test_case=None)
        return

    ssl_context = _build_ssl_context(ALB_ROUTE_HTTP_STRICT_TLS)

    for route_name in route_expectations:
        check_name = f"T19 Route({route_name}): Lightweight HTTP behavior probe"
        check = f"{tc} [{check_name}]" if tc else check_name

        if not route_rules.get(route_name):
            run_results.add_skipped(check, "Skipped — route contract not satisfied (T17 not passed)", test_case=None)
            continue

        url = _route_probe_url(route_name, cfg, route_rules)
        req = urllib.request.Request(
            url,
            method="GET",
            headers={
                "User-Agent": "alb-sanity-route-probe/1.0",
                "Accept": "*/*",
            },
        )
        try:
            with urllib.request.urlopen(req, timeout=ALB_ROUTE_HTTP_TIMEOUT_SECONDS, context=ssl_context) as resp:
                status = int(getattr(resp, "status", 0) or 0)
                if _probe_status_allowed(route_name, status):
                    run_results.add_passed(check, f"GET {url} -> HTTP {status}", test_case=None)
                else:
                    run_results.add_failed(check, f"GET {url} -> HTTP {status} (unexpected)", test_case=None)
        except urllib.error.HTTPError as e:
            status = int(getattr(e, "code", 0) or 0)
            if _probe_status_allowed(route_name, status):
                run_results.add_passed(check, f"GET {url} -> HTTP {status}", test_case=None)
            else:
                run_results.add_failed(check, f"GET {url} -> HTTP {status} ({e.reason})", test_case=None)
        except (urllib.error.URLError, socket.timeout, ssl.SSLError, OSError) as e:
            run_results.add_failed(check, f"GET {url} failed: {e}", test_case=None)


def t20_main_alb_route_http_contract(
    cfg: AlbConfig,
    route_rules: dict[str, list[dict]],
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> None:
    """T20: Validate lightweight HTTP response contracts for each matched route.

    Route-level contracts are intentionally minimal and non-invasive:
      keycloak: 200 + JSON + status=UP
      litellm: 200 + JSON payload (non-empty object preferred)
      temporal: 200 + common content-type
      minio-console: reachable status (non-empty body preferred)
      minio-api: 200 (non-empty body preferred)

      Output format:
         Always includes HTTP status and a brief route-specific summary.
    """
    tc = test_case or cfg.label
    route_expectations = _main_alb_route_expectations(_base.SUBDOMAIN_NAME, _base.DOMAIN_NAME)

    if cfg.label != "Main ALB":
        for route_name in route_expectations:
            check_name = f"T20 Route({route_name}): Lightweight HTTP response contract"
            check = f"{tc} [{check_name}]" if tc else check_name
            run_results.add_skipped(check, "Not applicable for non-main ALBs.", test_case=None)
        return

    if not ALB_ROUTE_HTTP_CONTRACT_PROBE_ENABLED:
        for route_name in route_expectations:
            check_name = f"T20 Route({route_name}): Lightweight HTTP response contract"
            check = f"{tc} [{check_name}]" if tc else check_name
            run_results.add_skipped(check, "Skipped — ALB_ROUTE_HTTP_CONTRACT_PROBE_ENABLED=false", test_case=None)
        return

    ssl_context = _build_ssl_context(ALB_ROUTE_HTTP_STRICT_TLS)

    for route_name in route_expectations:
        check_name = f"T20 Route({route_name}): Lightweight HTTP response contract"
        check = f"{tc} [{check_name}]" if tc else check_name

        if not route_rules.get(route_name):
            run_results.add_skipped(check, "Skipped — route contract not satisfied (T17 not passed)", test_case=None)
            continue

        url = _route_probe_url(route_name, cfg, route_rules)
        status, headers, body, err = _http_get(url, ALB_ROUTE_HTTP_TIMEOUT_SECONDS, ssl_context)
        if err:
            run_results.add_failed(check, f"GET {url} failed: {err}", test_case=None)
            continue

        content_type = headers.get("content-type", "").lower()
        body_text = body.decode("utf-8", errors="replace")

        if route_name == "keycloak":
            if status != 200:
                run_results.add_failed(check, f"HTTP {status} - expected HTTP 200 for keycloak health", test_case=None)
                continue
            if "application/json" not in content_type:
                run_results.add_failed(check, f"HTTP {status} - expected JSON content-type, got '{content_type}'", test_case=None)
                continue
            try:
                payload = json.loads(body_text or "{}")
            except json.JSONDecodeError as e:
                run_results.add_failed(check, f"HTTP {status} - invalid JSON payload: {e}", test_case=None)
                continue
            if str(payload.get("status", "")).upper() == "UP":
                run_results.add_passed(check, f"HTTP {status} - JSON contract OK (status=UP)", test_case=None)
            else:
                run_results.add_failed(check, f"HTTP {status} - expected JSON field status=UP", test_case=None)
            continue

        if route_name == "litellm":
            if status != 200:
                run_results.add_failed(check, f"HTTP {status} - expected HTTP 200 for litellm health", test_case=None)
                continue
            if "application/json" not in content_type:
                run_results.add_failed(check, f"HTTP {status} - expected JSON content-type, got '{content_type}'", test_case=None)
                continue
            try:
                payload = json.loads(body_text or "{}")
            except json.JSONDecodeError as e:
                run_results.add_failed(check, f"HTTP {status} - invalid JSON payload: {e}", test_case=None)
                continue
            if isinstance(payload, dict) and payload:
                run_results.add_passed(check, f"HTTP {status} - JSON contract OK (non-empty object)", test_case=None)
            elif isinstance(payload, (dict, list)):
                run_results.add_passed(check, f"HTTP {status} - JSON payload valid but empty (accepted)", test_case=None)
            else:
                run_results.add_passed(
                    check,
                    f"HTTP {status} - JSON payload valid scalar ({type(payload).__name__}, accepted)",
                    test_case=None,
                )
            continue

        if route_name == "temporal":
            if status == 200 and ("text/html" in content_type or "application/json" in content_type):
                run_results.add_passed(check, f"HTTP {status} - contract OK (content-type '{content_type}')", test_case=None)
            elif status == 200:
                run_results.add_passed(check, f"HTTP {status} - uncommon content-type '{content_type}' (accepted)", test_case=None)
            else:
                run_results.add_failed(check, f"HTTP {status} - expected HTTP 200 for temporal route", test_case=None)
            continue

        if route_name == "minio-console":
            if not _probe_status_allowed(route_name, status):
                run_results.add_failed(check, f"HTTP {status} - unexpected status for minio-console route", test_case=None)
            elif body:
                run_results.add_passed(check, f"HTTP {status} - contract OK (reachable with non-empty body)", test_case=None)
            else:
                run_results.add_passed(check, f"HTTP {status} - reachable with empty response body (accepted)", test_case=None)
            continue

        if route_name == "minio-api":
            if status == 200 and body:
                run_results.add_passed(check, f"HTTP {status} - contract OK (non-empty body)", test_case=None)
            elif status == 200:
                run_results.add_passed(check, f"HTTP {status} - empty response body (accepted for liveness)", test_case=None)
            else:
                run_results.add_failed(check, f"HTTP {status} - expected HTTP 200 for minio-api route", test_case=None)
            continue

        run_results.add_passed(check, f"HTTP {status} - no specific contract defined", test_case=None)


def t21_main_alb_route_negative_path(
    cfg: AlbConfig,
    route_rules: dict[str, list[dict]],
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
    test_case: str = "",
) -> None:
    """T21: Probe invalid sub-path under each matched route.

    Security-oriented expectation:
      Unknown sub-paths should not resolve as successful content. Accept only
            401/403/404 as healthy negative behavior.
            For known UI shell routes that return SPA fallback pages, HTTP 200 with
            text/html is accepted as expected UI fallback behavior.
    """
    tc = test_case or cfg.label
    route_expectations = _main_alb_route_expectations(_base.SUBDOMAIN_NAME, _base.DOMAIN_NAME)

    if cfg.label != "Main ALB":
        for route_name in route_expectations:
            check_name = f"T21 Route({route_name}): Negative-path behavior"
            check = f"{tc} [{check_name}]" if tc else check_name
            run_results.add_skipped(check, "Not applicable for non-main ALBs.", test_case=None)
        return

    if not ALB_ROUTE_NEGATIVE_PROBE_ENABLED:
        for route_name in route_expectations:
            check_name = f"T21 Route({route_name}): Negative-path behavior"
            check = f"{tc} [{check_name}]" if tc else check_name
            run_results.add_skipped(check, "Skipped — ALB_ROUTE_NEGATIVE_PROBE_ENABLED=false", test_case=None)
        return

    ssl_context = _build_ssl_context(ALB_ROUTE_HTTP_STRICT_TLS)

    for route_name in route_expectations:
        check_name = f"T21 Route({route_name}): Negative-path behavior"
        check = f"{tc} [{check_name}]" if tc else check_name

        if not route_rules.get(route_name):
            run_results.add_skipped(check, "Skipped — route contract not satisfied (T17 not passed)", test_case=None)
            continue

        url = f"{_route_base_url(route_name, cfg, route_rules).rstrip('/')}/__alb_sanity_invalid_probe__"
        status, headers, body, err = _http_get(url, ALB_ROUTE_HTTP_TIMEOUT_SECONDS, ssl_context)
        if err:
            run_results.add_failed(check, f"GET {url} failed: {err}", test_case=None)
            continue

        if status in {401, 403, 404}:
            run_results.add_passed(check, f"GET {url} -> HTTP {status}", test_case=None)
        elif route_name in {"temporal", "minio-console"} and status == 200:
            content_type = headers.get("content-type", "").lower()
            if "text/html" in content_type and body:
                run_results.add_passed(
                    check,
                    f"GET {url} -> HTTP 200 SPA fallback (content-type '{content_type}') accepted.",
                    test_case=None,
                )
            else:
                run_results.add_failed(check, f"GET {url} -> HTTP 200 (expected 401/403/404)", test_case=None)
        else:
            run_results.add_failed(check, f"GET {url} -> HTTP {status} (expected 401/403/404)", test_case=None)


def _list_application_load_balancers(elb: BaseClient) -> list[dict]:
    """Return all application load balancers in the current region."""
    albs: list[dict] = []
    marker = ""

    while True:
        kwargs: dict[str, str] = {}
        if marker:
            kwargs["Marker"] = marker

        response = elb.describe_load_balancers(**kwargs)
        albs.extend([lb for lb in response.get("LoadBalancers", []) if str(lb.get("Type", "")) == "application"])

        marker = str(response.get("NextMarker", "") or "")
        if not marker:
            break

    return albs


def _alb_tags_by_arn(elb: BaseClient, alb_arns: list[str]) -> dict[str, dict[str, str]]:
    """Return tag maps keyed by ALB ARN."""
    out: dict[str, dict[str, str]] = {}
    if not alb_arns:
        return out

    for i in range(0, len(alb_arns), 20):
        chunk = alb_arns[i : i + 20]
        response = elb.describe_tags(ResourceArns=chunk)
        for item in response.get("TagDescriptions", []):
            arn = str(item.get("ResourceArn", ""))
            tag_map = {
                str(tag.get("Key", "")): str(tag.get("Value", ""))
                for tag in (item.get("Tags", []) or [])
            }
            out[arn] = tag_map

    return out


def _environment_albs_by_cluster_tag(
    env: str,
    elb: BaseClient,
    cluster_tag_key: str,
    excluded_alb_names: set[str] | None = None,
) -> list[dict]:
    """Return application ALBs that belong to the current environment by cluster tag."""
    expected_cluster = f"{env}-riai-eks"
    excluded = {name.strip().lower() for name in (excluded_alb_names or set()) if name.strip()}

    all_albs = _list_application_load_balancers(elb)
    if not all_albs:
        return []

    arns = [str(lb.get("LoadBalancerArn", "")) for lb in all_albs if lb.get("LoadBalancerArn")]
    tags_by_arn = _alb_tags_by_arn(elb, arns)

    matches: list[dict] = []
    for lb in all_albs:
        name = str(lb.get("LoadBalancerName", ""))
        if name.lower() in excluded:
            continue
        arn = str(lb.get("LoadBalancerArn", ""))
        tag_map = tags_by_arn.get(arn, {})
        if tag_map.get(cluster_tag_key, "") == expected_cluster:
            matches.append(lb)

    return matches


def _discover_litellm_internal_alb(
    env: str,
    elb: BaseClient,
    explicit_alb_name: str,
    cluster_tag_key: str,
    excluded_alb_names: set[str] | None = None,
) -> tuple[Optional[dict], str]:
    """Resolve internal LiteLLM ALB either by explicit name or by tag/name heuristic."""
    expected_cluster = f"{env}-riai-eks"
    excluded = {name.strip().lower() for name in (excluded_alb_names or set()) if name.strip()}

    if explicit_alb_name:
        if explicit_alb_name.strip().lower() in excluded:
            return None, (
                f"explicit name '{explicit_alb_name}' is excluded because it is already covered "
                "by standard ALB tests"
            )
        try:
            response = elb.describe_load_balancers(Names=[explicit_alb_name])
            lbs = response.get("LoadBalancers", []) or []
            if lbs:
                lb = lbs[0]
                arn = str(lb.get("LoadBalancerArn", ""))
                scheme = str(lb.get("Scheme", ""))
                tag_map = _alb_tags_by_arn(elb, [arn]).get(arn, {}) if arn else {}
                cluster_tag_val = tag_map.get(cluster_tag_key, "")

                if scheme != "internal":
                    return None, (
                        f"explicit ALB '{explicit_alb_name}' is '{scheme}', expected 'internal'"
                    )
                if cluster_tag_val != expected_cluster:
                    return None, (
                        f"explicit ALB '{explicit_alb_name}' has {cluster_tag_key}='{cluster_tag_val}' "
                        f"(expected '{expected_cluster}')"
                    )

                return lb, f"explicit name '{explicit_alb_name}'"
            return None, f"explicit name '{explicit_alb_name}' did not return any ALB"
        except ClientError as e:
            return None, f"explicit name lookup failed for '{explicit_alb_name}': {e}"

    all_albs = _list_application_load_balancers(elb)
    litellm_prefiltered = [
        lb
        for lb in all_albs
        if "litellm" in str(lb.get("LoadBalancerName", "")).lower()
        and str(lb.get("Scheme", "")).lower() == "internal"
        and str(lb.get("LoadBalancerName", "")).strip().lower() not in excluded
    ]

    prefiltered_arns = [
        str(lb.get("LoadBalancerArn", ""))
        for lb in litellm_prefiltered
        if lb.get("LoadBalancerArn")
    ]
    tags_by_arn = _alb_tags_by_arn(elb, prefiltered_arns)

    litellm_candidates = [
        lb
        for lb in litellm_prefiltered
        if tags_by_arn.get(str(lb.get("LoadBalancerArn", "")), {}).get(cluster_tag_key, "")
        == expected_cluster
    ]
    if not litellm_candidates:
        return None, (
            f"no internal LiteLLM ALB found with {cluster_tag_key}='{expected_cluster}'"
        )

    # Prefer Kubernetes-managed naming and then deterministic lexical order.
    litellm_candidates.sort(
        key=lambda lb: (
            0 if str(lb.get("LoadBalancerName", "")).startswith("k8s-litellm-") else 1,
            str(lb.get("LoadBalancerName", "")),
        )
    )

    best = litellm_candidates[0]
    reason = f"heuristic match ({cluster_tag_key}={expected_cluster}, scheme=internal, name contains 'litellm')"
    if len(litellm_candidates) > 1:
        reason += f"; selected best from {len(litellm_candidates)} env-local candidates"
    return best, reason


def _http_get_plain(url: str, timeout_seconds: int) -> tuple[int, dict[str, str], bytes, Optional[str]]:
    """Perform a lightweight HTTP GET for non-TLS endpoints."""
    req = urllib.request.Request(
        url,
        method="GET",
        headers={
            "User-Agent": "alb-sanity-litellm-internal/1.0",
            "Accept": "*/*",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout_seconds) as resp:
            status = int(getattr(resp, "status", 0) or 0)
            headers = {str(k).lower(): str(v) for k, v in resp.headers.items()}
            body = resp.read(4096)
            return status, headers, body, None
    except urllib.error.HTTPError as e:
        status = int(getattr(e, "code", 0) or 0)
        headers = {str(k).lower(): str(v) for k, v in getattr(e, "headers", {}).items()}
        try:
            body = e.read(4096)
        except Exception:  # pylint: disable=broad-except
            body = b""
        return status, headers, body, None
    except (urllib.error.URLError, socket.timeout, ssl.SSLError, OSError) as e:
        return 0, {}, b"", str(e)


def run_litellm_internal_alb_tests(
    env: str,
    region: str,
    excluded_alb_names: set[str] | None = None,
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
) -> None:
    """Run connectivity checks for the HTTP-only internal LiteLLM ALB."""
    tc = "LiteLLM Internal ALB"

    if not LITELLM_INTERNAL_ALB_TEST_ENABLED:
        run_results.add_skipped(
            f"{tc} [L0: Internal LiteLLM ALB probe enabled]",
            "Skipped — LITELLM_INTERNAL_ALB_TEST_ENABLED=false",
            test_case=None,
        )
        return

    _run_logger.info("--- %s ---", tc)
    session = boto3.Session(region_name=region)
    elb = session.client("elbv2")

    alb, discovery_detail = _discover_litellm_internal_alb(
        env=env,
        elb=elb,
        explicit_alb_name=LITELLM_INTERNAL_ALB_NAME,
        cluster_tag_key=LITELLM_INTERNAL_ALB_CLUSTER_TAG_KEY,
        excluded_alb_names=excluded_alb_names,
    )

    check_candidates = f"{tc} [L1a: Matching internal LiteLLM ALB found]"
    if alb:
        run_results.add_passed(
            check_candidates,
            f"Matching internal LiteLLM ALB found ({discovery_detail})",
            test_case=None,
        )
    else:
        run_results.add_skipped(
            check_candidates,
            f"No matching internal LiteLLM ALB found ({discovery_detail}); optional check skipped",
            test_case=None,
        )

    check_discovery = f"{tc} [L1b: Internal LiteLLM ALB discovered]"
    if not alb:
        run_results.add_skipped(
            check_discovery,
            (
                "Could not resolve internal LiteLLM ALB. "
                f"Detail: {discovery_detail}. "
                "Set LITELLM_INTERNAL_ALB_NAME to force a specific ALB name."
            ),
            test_case=None,
        )
        return

    alb_name = str(alb.get("LoadBalancerName", ""))
    alb_arn = str(alb.get("LoadBalancerArn", ""))
    alb_dns = str(alb.get("DNSName", ""))
    scheme = str(alb.get("Scheme", ""))

    run_results.add_passed(
        check_discovery,
        f"Resolved ALB '{alb_name}' (scheme={scheme}, dns={alb_dns}) via {discovery_detail}",
        test_case=None,
    )

    check_listener = f"{tc} [L2: HTTP listener (port 80) available]"
    try:
        listeners = elb.describe_listeners(LoadBalancerArn=alb_arn).get("Listeners", [])
    except ClientError as e:
        run_results.add_failed(check_listener, f"Failed to describe listeners: {e}", test_case=None)
        return

    http80 = [ln for ln in listeners if int(ln.get("Port", 0)) == 80 and str(ln.get("Protocol", "")).upper() == "HTTP"]
    if not http80:
        ports = [f"{ln.get('Port')}/{ln.get('Protocol')}" for ln in listeners]
        run_results.add_failed(
            check_listener,
            f"No HTTP listener on port 80 found. Existing listeners: {ports}",
            test_case=None,
        )
        return

    https443 = [ln for ln in listeners if int(ln.get("Port", 0)) == 443]
    if https443:
        run_results.add_warned(
            check_listener,
            f"HTTP listener on port 80 exists; HTTPS/443 is also present ({len(https443)} listener(s)).",
            test_case=None,
        )
    else:
        run_results.add_passed(check_listener, "HTTP listener on port 80 exists and HTTPS/443 is absent.", test_case=None)

    check_dns = f"{tc} [L3: ALB DNS resolves]"
    try:
        infos = socket.getaddrinfo(alb_dns, 80)
        ips = sorted({str(item[4][0]) for item in infos})
        run_results.add_passed(check_dns, f"{alb_dns} resolves to: {', '.join(ips)}", test_case=None)
    except socket.gaierror as e:
        run_results.add_failed(check_dns, f"DNS resolution failed for {alb_dns}: {e}", test_case=None)
        return

    check_connectivity = f"{tc} [L4: ALB HTTP connectivity]"
    l4_known_issue_hint = "Known issue: internal LiteLLM ALB HTTP connectivity can time out in current environments."
    root_url = f"http://{alb_dns}/"
    status_root, _headers_root, _body_root, err_root = _http_get_plain(root_url, LITELLM_INTERNAL_ALB_TIMEOUT_SECONDS)
    if err_root:
        tcp_probe_details: list[str] = []
        for ip in ips:
            try:
                with socket.create_connection((ip, 80), timeout=min(3, LITELLM_INTERNAL_ALB_TIMEOUT_SECONDS)):
                    tcp_probe_details.append(f"{ip}:80 reachable")
            except (socket.timeout, OSError) as tcp_error:
                tcp_probe_details.append(f"{ip}:80 unreachable ({tcp_error})")

        run_results.add_warned(
            check_connectivity,
            (
                f"GET {root_url} failed: {err_root}; "
                f"timeout={LITELLM_INTERNAL_ALB_TIMEOUT_SECONDS}s; "
                f"TCP probes: {'; '.join(tcp_probe_details)}; "
                f"{l4_known_issue_hint}"
            ),
            test_case=None,
        )

    elif status_root == 0:
        run_results.add_warned(
            check_connectivity,
            f"GET {root_url} returned no HTTP status; {l4_known_issue_hint}",
            test_case=None,
        )
    elif status_root >= 500:
        run_results.add_warned(check_connectivity, f"GET {root_url} -> HTTP {status_root} (ALB reachable, backend may be degraded)", test_case=None)
    else:
        run_results.add_passed(check_connectivity, f"GET {root_url} -> HTTP {status_root}", test_case=None)

    check_litellm = f"{tc} [L5: LiteLLM health endpoint over internal ALB]"
    l5_known_issue_hint = "Known issue: LiteLLM health endpoint via internal ALB is currently not required to work."
    health_path = LITELLM_INTERNAL_ALB_HEALTH_PATH
    if not health_path.startswith("/"):
        health_path = f"/{health_path}"
    health_url = f"http://{alb_dns}{health_path}"

    status_health, _headers_health, body_health, err_health = _http_get_plain(
        health_url,
        LITELLM_INTERNAL_ALB_TIMEOUT_SECONDS,
    )
    if err_health:
        run_results.add_warned(
            check_litellm,
            f"GET {health_url} failed: {err_health}; {l5_known_issue_hint}",
            test_case=None,
        )

    else:
        body_preview = body_health.decode("utf-8", errors="replace").strip().replace("\n", " ")[:200]
        if status_health == 200:
            detail = f"GET {health_url} -> HTTP 200"
            if body_preview:
                detail += f"; response preview: {body_preview}"
            run_results.add_passed(check_litellm, detail, test_case=None)
        else:
            detail = f"GET {health_url} -> HTTP {status_health} (expected 200)"
            if body_preview:
                detail += f"; response preview: {body_preview}"
            detail += f"; {l5_known_issue_hint}"
            run_results.add_warned(check_litellm, detail, test_case=None)

    check_additional = "Other Internal ALB [L6: Additional environment ALBs beyond expected set]"
    env_local_albs = _environment_albs_by_cluster_tag(
        env=env,
        elb=elb,
        cluster_tag_key=LITELLM_INTERNAL_ALB_CLUSTER_TAG_KEY,
        excluded_alb_names=None,
    )

    expected_names = {name.strip().lower() for name in (excluded_alb_names or set()) if name.strip()}
    if alb:
        expected_names.add(str(alb.get("LoadBalancerName", "")).strip().lower())

    additional_env_albs = [
        lb for lb in env_local_albs
        if str(lb.get("LoadBalancerName", "")).strip().lower() not in expected_names
    ]

    if additional_env_albs:
        names = sorted({str(lb.get("LoadBalancerName", "")) for lb in additional_env_albs})
        run_results.add_warned(
            check_additional,
            f"Found additional environment ALBs not in expected set: {', '.join(names)}",
            test_case=None,
        )
    else:
        run_results.add_passed(
            check_additional,
            "No additional environment ALBs found beyond expected set.",
            test_case=None,
        )


# ---------------------------------------------------------------------------
# Per-ALB runner — chains all tests for one ALB config
# ---------------------------------------------------------------------------

def run_alb_tests(
    cfg: AlbConfig,
    region: str,
    run_results: TestResult = results,
    _run_logger: logging.Logger = logger,
) -> None:
    """Run all tests for a single ALB, recording results into run_results.

    Critical path:
      T0.1/T0.2 validate optional marketplace custom-domain alignment on Main ALB.
      T12-T16 validate listener/rule structure.
      T17 derives route contract matches used as gate input for T18-T21 on Main ALB.
      T18-T21 are per-route and never early-fail globally.
      Non-main ALBs emit one aggregated skip row for T17-T21.
    """
    _run_logger.info("--- %s (%s) ---", cfg.label, cfg.alb_name)

    session = boto3.Session(region_name=region)
    elb = session.client("elbv2")
    acm = session.client("acm")
    ssm = session.client("ssm")

    tc = cfg.label  # test_case groups all checks under the ALB label in the results table

    t0_marketplace_custom_domain_main(cfg, ssm, run_results, _run_logger, tc)
    t1_cname_pattern(cfg, ssm, run_results, _run_logger, tc)

    cname_ips = t2_dns_resolution(cfg, run_results, _run_logger, tc)
    t3_cname_matches_alb(cfg, cname_ips, ssm, run_results, _run_logger, tc)

    alb_arn = t4_alb_exists(cfg, elb, run_results, _run_logger, tc)
    https_listener_arn = t5_https_listener_exists(cfg, alb_arn, elb, run_results, _run_logger, tc)
    t6_http_redirect_active(cfg, alb_arn, elb, run_results, _run_logger, tc)

    cert_arn = t7_certificate_attached(cfg, https_listener_arn, elb, run_results, _run_logger, tc)
    t8_certificate_covers_hostname(cfg, cert_arn, acm, run_results, _run_logger, tc)
    t9_certificate_expected_arn(cfg, cert_arn, run_results, _run_logger, tc)
    t10_certificate_expiry_window(cfg, cert_arn, acm, run_results, _run_logger, tc)

    t11_end_to_end_https(cfg, run_results, _run_logger, tc)

    rules = t12_listener_rules_retrievable(cfg, https_listener_arn, elb, run_results, _run_logger, tc)
    t13_rule_priorities_unique(cfg, rules, run_results, _run_logger, tc)
    t14_rules_have_nonempty_conditions(cfg, rules, run_results, _run_logger, tc)
    t15_rule_actions_well_formed(cfg, rules, elb, run_results, _run_logger, tc)
    t16_broad_path_shadowing_heuristic(cfg, rules, run_results, _run_logger, tc)

    if cfg.label != "Main ALB":
        check_name = "T17-T21 Routing tests"
        check = f"{tc} [{check_name}]" if tc else check_name
        run_results.add_skipped(check, "Not applicable for non-main ALBs.", test_case=None)
        return

    # Route checks consume matched contracts from T17 and evaluate each route independently.
    route_rules = t17_main_alb_route_contracts(cfg, rules, run_results, _run_logger, tc)
    t18_main_alb_route_target_health(cfg, route_rules, elb, run_results, _run_logger, tc)
    t19_main_alb_route_http_behavior(cfg, route_rules, run_results, _run_logger, tc)
    t20_main_alb_route_http_contract(cfg, route_rules, run_results, _run_logger, tc)
    t21_main_alb_route_negative_path(cfg, route_rules, run_results, _run_logger, tc)


# ---------------------------------------------------------------------------
# Main sanity function — iterates all active ALBs
# ---------------------------------------------------------------------------

def run_checks() -> None:
    """Entry point called by _base.execute(). Runs tests for all active ALBs."""
    _base.context_info()

    env = _base.ENVIRONMENT_NAME
    subdomain = _base.SUBDOMAIN_NAME
    domain = _base.DOMAIN_NAME
    region = _base.REGION_NAME

    if not _base.has_environment_name():
        logger.error("ENVIRONMENT_NAME is not set — cannot run ALB sanity checks.")
        results.add_failed("Environment setup", "ENVIRONMENT_NAME env var is required but not set.")
        return

    configs = build_alb_configs(env, subdomain, domain)
    active = {k: v for k, v in configs.items() if k not in SKIP_ALBS}

    if not active:
        logger.warning("All ALBs skipped via SKIP_ALBS — nothing to test.")
        results.add_skipped("ALB selection", f"All ALBs skipped: SKIP_ALBS={SKIP_ALBS}")
        return

    logger.info("Running ALB sanity checks for env='%s', domain='%s' (%d ALBs)", env, domain, len(active))

    for cfg in active.values():
        run_alb_tests(cfg, region)

    already_covered_alb_names = {cfg.alb_name for cfg in active.values()}
    run_litellm_internal_alb_tests(
        env=env,
        region=region,
        excluded_alb_names=already_covered_alb_names,
        run_results=results,
        _run_logger=logger,
    )

    results.print_results()

    if JSON_OUTPUT:
        data = results.to_dict()
        data["env"] = env
        with open(JSON_OUTPUT, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=2)
        logger.info("JSON report written to %s", JSON_OUTPUT)


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------

if __name__ == "__main__":
    sys.exit(_base.execute(run_checks))
