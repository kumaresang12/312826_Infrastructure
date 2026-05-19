"""Marketplace public-route sanity checks.

Read-only HTTP reachability checks for Marketplace ingress routes.
Designed for the All AWS Check Availability workflow.

Exit code convention:
  0 = OK/PASS
  1 = WARNING (no failures, but warnings present)
  2 = CRITICAL/FAIL (one or more failed checks)
"""

# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import json                                      # noqa: E402  # pylint: disable=wrong-import-position
import os                                        # noqa: E402  # pylint: disable=wrong-import-position
import socket                                    # noqa: E402  # pylint: disable=wrong-import-position
from time import perf_counter                    # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                         # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError     # noqa: E402  # pylint: disable=wrong-import-position
from urllib.parse import urlparse                # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import (                     # noqa: E402  # pylint: disable=wrong-import-position
    HTTPRedirectHandler,
    Request,
    build_opener,
    urlopen,
)

# Local imports (resolved via sys.path above)
from utilities.sanity_base import SanityBase        # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
ENVIRONMENT_NAME: Final[str] = os.getenv("ENVIRONMENT_NAME", "")

MARKETPLACE_BASE_DOMAIN: Final[str] = os.getenv(
    "MARKETPLACE_BASE_DOMAIN",
    f"https://{ENVIRONMENT_NAME}.riai-le.accenture.com" if ENVIRONMENT_NAME else "https://127.0.0.1",
).rstrip("/")

MARKETPLACE_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("MARKETPLACE_CONNECTION_TIMEOUT", "15"))
MARKETPLACE_NAMESPACE: Final[str] = os.getenv("MARKETPLACE_NAMESPACE", "marketplace")
MARKETPLACE_DISCOVER_PATHS_FROM_INGRESS: Final[bool] = os.getenv(
    "MARKETPLACE_DISCOVER_PATHS_FROM_INGRESS", "true"
).strip().lower() in {"1", "true", "yes", "y", "on"}

MARKETPLACE_IMAGEGEN_PATH: Final[str] = os.getenv("MARKETPLACE_IMAGEGEN_PATH", "/riai/marketplace-imagegen")
MARKETPLACE_NEUMPAPI_PATH: Final[str] = os.getenv("MARKETPLACE_NEUMPAPI_PATH", "/riai/marketplace-api")
MARKETPLACE_NEUMPMCP_PATH: Final[str] = os.getenv("MARKETPLACE_NEUMPMCP_PATH", "/riai/marketplace-neumcp")
MARKETPLACE_NEUMPUI_PATH: Final[str] = os.getenv("MARKETPLACE_NEUMPUI_PATH", "/riai/marketplace-ui")

# Routes categorized by expected auth behavior.
MARKETPLACE_UI_ROUTES_CSV: Final[str] = os.getenv("MARKETPLACE_UI_ROUTES", "imagegen,neumpui")
MARKETPLACE_PROTECTED_ROUTES_CSV: Final[str] = os.getenv("MARKETPLACE_PROTECTED_ROUTES", "neumpapi,neumpmcp")

COMPONENT_NAME: Final[str] = "marketplace"

REQUEST_HEADERS: Final[dict[str, str]] = {
    "Connection": "close",
    "User-Agent": "riai-marketplace-sanity/1.0",
    "Accept": "application/json,text/html,*/*",
}

_base: SanityBase = SanityBase(COMPONENT_NAME, MARKETPLACE_BASE_DOMAIN)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results


def _split_csv(value: str) -> list[str]:
    return [item.strip() for item in value.split(",") if item.strip()] if value else []


def _normalize_path(path: str) -> str:
    if not path:
        return "/"
    if not path.startswith("/"):
        path = f"/{path}"
    return path.rstrip("/") or "/"


class _NoRedirect(HTTPRedirectHandler):
    """Disable automatic redirect following to validate first response directly."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):  # noqa: ANN001, ANN201
        return None


def _discover_paths_from_ingress() -> dict[str, str]:
    if not MARKETPLACE_DISCOVER_PATHS_FROM_INGRESS:
        return {}

    discovered: dict[str, str] = {}

    result = _base.k8s.kubectl(
        "get", "ingress", "-n", MARKETPLACE_NAMESPACE, "-o", "json",
        check=False,
        timeout=30,
    )
    if result.returncode != 0:
        logger.warning("Could not discover Marketplace ingress paths from Kubernetes: %s", (result.stderr or result.stdout or "").strip())
        return {}

    try:
        payload = json.loads(result.stdout or "{}")
    except json.JSONDecodeError as exc:
        logger.warning("Could not parse ingress JSON for Marketplace path discovery: %s", exc)
        return {}

    service_to_key: dict[str, str] = {
        "imagegen": "imagegen",
        "neumpapi": "neumpapi",
        "neumpmcp": "neumpmcp",
        "neumpui": "neumpui",
    }

    for ingress in payload.get("items", []):
        rules = ingress.get("spec", {}).get("rules", []) or []
        for rule in rules:
            http_obj = rule.get("http", {})
            for entry in http_obj.get("paths", []) or []:
                backend_service = (
                    entry.get("backend", {})
                    .get("service", {})
                    .get("name", "")
                )
                route_key = service_to_key.get(str(backend_service))
                if not route_key:
                    continue

                raw_path = str(entry.get("path", "")).strip()
                if not raw_path:
                    continue

                normalized = raw_path
                normalized = normalized.replace("(/|$)(.*)", "")
                normalized = normalized.replace("(/|$)", "")
                normalized = normalized.strip()

                if normalized.startswith("/()"):
                    continue

                normalized = _normalize_path(normalized)

                if route_key not in discovered:
                    discovered[route_key] = normalized

    return discovered


def _build_route_map() -> dict[str, str]:
    routes: dict[str, str] = {
        "imagegen": _normalize_path(MARKETPLACE_IMAGEGEN_PATH),
        "neumpapi": _normalize_path(MARKETPLACE_NEUMPAPI_PATH),
        "neumpmcp": _normalize_path(MARKETPLACE_NEUMPMCP_PATH),
        "neumpui": _normalize_path(MARKETPLACE_NEUMPUI_PATH),
    }

    discovered = _discover_paths_from_ingress()
    if discovered:
        routes.update(discovered)
        results.add_passed(
            "Route Discovery",
            f"ingress-derived paths merged: {discovered}",
        )
    else:
        results.add_warned(
            "Route Discovery",
            "using configured/default route paths (no ingress discovery data)",
        )

    return routes


def _check_domain_resolution() -> None:
    function_name = "Domain Resolution"

    try:
        host = urlparse(MARKETPLACE_BASE_DOMAIN).hostname or ""
        if not host:
            results.add_failed(function_name, f"invalid MARKETPLACE_BASE_DOMAIN: {MARKETPLACE_BASE_DOMAIN}")
            return

        addresses = socket.getaddrinfo(host, 443)
        unique_ips = sorted({entry[4][0] for entry in addresses if entry and len(entry) >= 5})
        if not unique_ips:
            results.add_failed(function_name, f"host did not resolve to any address: {host}")
            return

        results.add_passed(function_name, f"{host} resolved to {', '.join(unique_ips[:4])}")

    except (socket.gaierror, OSError, ValueError) as exc:
        results.add_failed(function_name, f"domain resolution failed: {type(exc).__name__}: {exc}")


def _probe_route(route_name: str, url: str, *, ui_route: bool, test_case: str) -> None:
    function_name = f"Route Check: {route_name}"
    request_started_at = perf_counter()

    class_allowed = {200, 301, 302, 303, 307, 308} if ui_route else {200, 401, 403}

    try:
        opener = build_opener(_NoRedirect())
        request = Request(url, method="GET", headers=REQUEST_HEADERS)

        try:
            with opener.open(request, timeout=MARKETPLACE_CONNECTION_TIMEOUT) as response:
                status_code = response.status
                _ = response.read()
                location = response.headers.get("Location", "")
        except HTTPError as http_exc:
            status_code = int(http_exc.code)
            _ = http_exc.read().decode("utf-8", errors="replace") if http_exc.fp else ""
            location = http_exc.headers.get("Location", "") if http_exc.headers else ""

        response_time_ms = int((perf_counter() - request_started_at) * 1000)

        if status_code in class_allowed:
            if ui_route and 300 <= status_code < 400 and not location:
                results.add_failed(
                    function_name,
                    f"endpoint={url}; HTTP {status_code} redirect missing Location header",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            if ui_route:
                details = f"endpoint={url}; HTTP {status_code}"
                if location:
                    details += f"; location={location}"
            else:
                details = f"endpoint={url}; HTTP {status_code}; accepted protected-route status"

            results.add_passed(function_name, details, response_time_ms, test_case=test_case)
            return

        results.add_failed(
            function_name,
            f"endpoint={url}; unexpected HTTP status {status_code}; expected one of {sorted(class_allowed)}",
            response_time_ms,
            test_case=test_case,
        )

    except URLError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(function_name, f"endpoint={url}; URLError: {exc.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError, TimeoutError) as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(function_name, f"endpoint={url}; {type(exc).__name__}: {exc}", response_time_ms, test_case=test_case)


def _derive_exit_code() -> int:
    payload = results.to_dict()
    checks = payload.get("checks", [])
    statuses = [str(check.get("status", "")) for check in checks if isinstance(check, dict)]

    if any(status == "FAILED" for status in statuses):
        return 2
    if any(status == "WARNED" for status in statuses):
        return 1
    return 0


def marketplace_sanity_main() -> None:
    _base.context_info()

    _check_domain_resolution()

    routes = _build_route_map()

    base = MARKETPLACE_BASE_DOMAIN.rstrip("/")
    ui_routes = set(_split_csv(MARKETPLACE_UI_ROUTES_CSV))
    protected_routes = set(_split_csv(MARKETPLACE_PROTECTED_ROUTES_CSV))

    required_keys = ["imagegen", "neumpapi", "neumpmcp", "neumpui"]
    missing_keys = [key for key in required_keys if key not in routes or not routes[key]]
    if missing_keys:
        results.add_failed("Route Configuration", f"missing route paths for: {', '.join(missing_keys)}")
        results.print_results()
        return

    for route_name in required_keys:
        path = _normalize_path(routes[route_name])
        full_url = f"{base}{path}"

        is_ui = route_name in ui_routes
        is_protected = route_name in protected_routes

        if not is_ui and not is_protected:
            results.add_warned(
                f"Route Classification: {route_name}",
                "route not listed in UI or protected sets; defaulting to protected-route policy",
            )
            is_protected = True

        if is_ui and is_protected:
            results.add_warned(
                f"Route Classification: {route_name}",
                "route present in both UI and protected sets; using UI policy",
            )
            is_protected = False

        _probe_route(
            route_name,
            full_url,
            ui_route=is_ui,
            test_case=f"TC-PUB-MARKETPLACE-{route_name.upper()}",
        )

    results.print_results()


if __name__ == "__main__":
    try:
        marketplace_sanity_main()
        exit_code = _derive_exit_code()
        logger.info("'%s' sanity script completed with return code %d.", COMPONENT_NAME_FRIENDLY, exit_code)
        sys.exit(exit_code)
    except (OSError, ValueError, RuntimeError) as exc:
        logger.error("Unhandled error in Marketplace sanity: %s: %s", type(exc).__name__, exc)
        logger.debug("Traceback details:", exc_info=True)
        sys.exit(2)
