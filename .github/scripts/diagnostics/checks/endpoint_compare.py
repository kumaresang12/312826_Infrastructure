"""Public endpoint health comparison checks.

Performs HTTP health probes against public-facing endpoints derived from
Ingress resources and compares responses across environments (optional).

Detects:
  - Endpoints returning non-2xx status codes
  - Endpoints that are unreachable (timeout / connection error)
  - Differing health status between current and reference environment
"""

from __future__ import annotations

import logging
import ssl
import urllib.error
import urllib.request
from typing import TYPE_CHECKING

from diagnostics.models import Finding, Severity, Status

if TYPE_CHECKING:
    from diagnostics.runner import ReadOnlyKubectl

COMPONENT = "endpoint-health"

# HTTP probe settings
HTTP_TIMEOUT_SECONDS = 10
EXPECTED_STATUS_CODES = {200, 301, 302, 307, 308}

# Well-known health paths to probe per host
DEFAULT_HEALTH_PATHS = [
    "/",
    "/health",
    "/healthz",
    "/api/health",
]


def run_checks(
    kctl: "ReadOnlyKubectl",
    logger: logging.Logger,
    namespaces: list[str],
    extra_urls: list[str] | None = None,
    reference_urls: list[str] | None = None,
) -> list[Finding]:
    """Discover and probe public endpoints, optionally compare to reference env."""
    findings: list[Finding] = []

    # 1. Discover endpoints from Ingress resources
    discovered_hosts = _discover_ingress_hosts(kctl, logger, namespaces)

    # 2. Build probe URL list
    urls_to_probe: list[str] = []
    for host in discovered_hosts:
        for path in DEFAULT_HEALTH_PATHS:
            urls_to_probe.append(f"https://{host}{path}")

    if extra_urls:
        urls_to_probe.extend(extra_urls)

    if not urls_to_probe:
        findings.append(Finding(
            id="EP-001",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary="No public endpoints discovered from Ingress resources",
            commands_run=kctl.drain_commands_log(),
        ))
        return findings

    logger.info("Probing %d endpoint URL(s) from %d host(s)", len(urls_to_probe), len(discovered_hosts))

    # 3. Probe each URL
    results: dict[str, _ProbeResult] = {}
    reachable = 0
    unreachable = 0
    unhealthy = 0

    for url in urls_to_probe:
        result = _probe_url(url, logger)
        results[url] = result
        if result.error:
            unreachable += 1
        elif result.status_code not in EXPECTED_STATUS_CODES:
            unhealthy += 1
        else:
            reachable += 1

    # 4. Emit findings
    if unreachable > 0:
        unreachable_urls = [f"{url} ({results[url].error})" for url in urls_to_probe if results[url].error]
        findings.append(Finding(
            id="EP-002",
            component=COMPONENT,
            severity=Severity.WARN if unreachable < len(urls_to_probe) else Severity.CRITICAL,
            status=Status.DEGRADED if unreachable < len(urls_to_probe) else Status.FAILING,
            summary=f"{unreachable}/{len(urls_to_probe)} endpoint(s) unreachable",
            evidence="; ".join(unreachable_urls[:10]),
            recommendation="Check DNS, TLS certificates, ingress controller health, and network connectivity",
            commands_run=kctl.drain_commands_log(),
        ))

    if unhealthy > 0:
        unhealthy_urls = [
            f"{url} (HTTP {results[url].status_code})"
            for url in urls_to_probe
            if not results[url].error and results[url].status_code not in EXPECTED_STATUS_CODES
        ]
        findings.append(Finding(
            id="EP-003",
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.DEGRADED,
            summary=f"{unhealthy}/{len(urls_to_probe)} endpoint(s) returned non-2xx/redirect status",
            evidence="; ".join(unhealthy_urls[:10]),
            recommendation="Verify backend services are running and responding correctly",
            commands_run=kctl.drain_commands_log(),
        ))

    if reachable > 0 and unreachable == 0 and unhealthy == 0:
        findings.append(Finding(
            id="EP-002",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary=f"All {reachable} probed endpoint(s) are reachable and returning expected status codes",
            commands_run=kctl.drain_commands_log(),
        ))

    # 5. Reference comparison (optional)
    if reference_urls:
        _compare_with_reference(logger, results, reference_urls, findings, kctl)

    return findings


# ---------- Ingress host discovery --------------------------------------------


def _discover_ingress_hosts(
    kctl: "ReadOnlyKubectl",
    logger: logging.Logger,
    namespaces: list[str],
) -> list[str]:
    """Extract unique hostnames from Ingress resources."""
    hosts: list[str] = []

    for ns in namespaces:
        ing_data = kctl.get_json("ingress", "-n", ns)
        if ing_data is None:
            continue

        for ing in ing_data.get("items", []):
            rules = ing.get("spec", {}).get("rules", [])
            for rule in rules:
                host = rule.get("host", "")
                if host and host not in hosts:
                    hosts.append(host)

    return hosts


# ---------- HTTP probing ------------------------------------------------------


class _ProbeResult:
    __slots__ = ("status_code", "error", "body_snippet")

    def __init__(self, status_code: int = 0, error: str = "", body_snippet: str = ""):
        self.status_code = status_code
        self.error = error
        self.body_snippet = body_snippet


def _probe_url(url: str, logger: logging.Logger) -> _ProbeResult:
    """Perform an HTTP GET and return the result."""
    ctx = ssl.create_default_context()
    req = urllib.request.Request(url, method="GET")
    req.add_header("User-Agent", "eks-diagnostics/1.0")

    try:
        with urllib.request.urlopen(req, timeout=HTTP_TIMEOUT_SECONDS, context=ctx) as resp:
            body = resp.read(512).decode("utf-8", errors="replace")
            return _ProbeResult(status_code=resp.status, body_snippet=body[:200])

    except urllib.error.HTTPError as e:
        return _ProbeResult(status_code=e.code)

    except urllib.error.URLError as e:
        reason = str(e.reason) if e.reason else str(e)
        logger.debug("Probe failed for %s: %s", url, reason)
        return _ProbeResult(error=reason[:150])

    except Exception as e:
        logger.debug("Probe error for %s: %s", url, e)
        return _ProbeResult(error=str(e)[:150])


# ---------- Reference environment comparison ----------------------------------


def _compare_with_reference(
    logger: logging.Logger,
    current_results: dict[str, _ProbeResult],
    reference_urls: list[str],
    findings: list[Finding],
    kctl: "ReadOnlyKubectl",
) -> None:
    """Probe reference URLs and compare with current environment results.

    Reference URLs should use the same paths but with a different hostname.
    The comparison is positional: ref_urls[i] is compared to the i-th current URL.
    """
    ref_results: dict[str, _ProbeResult] = {}
    for url in reference_urls:
        ref_results[url] = _probe_url(url, logger)

    mismatches: list[str] = []
    current_urls = list(current_results.keys())

    for i, ref_url in enumerate(reference_urls):
        if i >= len(current_urls):
            break

        curr_url = current_urls[i]
        curr = current_results[curr_url]
        ref = ref_results[ref_url]

        # Compare reachability
        if not curr.error and ref.error:
            mismatches.append(f"{curr_url} OK but ref {ref_url} unreachable")
        elif curr.error and not ref.error:
            mismatches.append(f"{curr_url} unreachable but ref {ref_url} OK (HTTP {ref.status_code})")
        elif not curr.error and not ref.error:
            if curr.status_code != ref.status_code:
                mismatches.append(
                    f"{curr_url} HTTP {curr.status_code} vs ref {ref_url} HTTP {ref.status_code}"
                )

    if mismatches:
        findings.append(Finding(
            id="EP-004",
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.DEGRADED,
            summary=f"{len(mismatches)} endpoint(s) differ between current and reference environment",
            evidence="; ".join(mismatches[:10]),
            recommendation="Investigate differences — the current environment may have issues the reference does not",
            commands_run=kctl.drain_commands_log(),
        ))
    else:
        findings.append(Finding(
            id="EP-004",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary="Endpoint responses match between current and reference environment",
            commands_run=kctl.drain_commands_log(),
        ))
