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
)

# Local imports (resolved via sys.path above)
from utilities.sanity_base import SanityBase        # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
COMPONENT_NAME: Final[str] = "marketplace"

_base: SanityBase = SanityBase(COMPONENT_NAME, "marketplace-public-routes")
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results

# Derive Marketplace base domain from environment or defaults, ensuring no trailing slash.
_default_marketplace_base_domain = (
    f"https://{_base.SUBDOMAIN_NAME}.{_base.DOMAIN_NAME}"
    if _base.SUBDOMAIN_NAME and _base.DOMAIN_NAME
    else "https://127.0.0.1"
)

MARKETPLACE_BASE_DOMAIN: Final[str] = os.getenv(
    "MARKETPLACE_BASE_DOMAIN",
    _default_marketplace_base_domain,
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

MARKETPLACE_IMAGEGEN_PROBE_PATHS: Final[str] = os.getenv(
    "MARKETPLACE_IMAGEGEN_PROBE_PATHS", "/health,/docs,/openapi.json"
)
MARKETPLACE_NEUMPAPI_PROBE_PATHS: Final[str] = os.getenv(
    "MARKETPLACE_NEUMPAPI_PROBE_PATHS", "/docs,/openapi.json"
)
MARKETPLACE_NEUMPUI_PROBE_PATHS: Final[str] = os.getenv(
    "MARKETPLACE_NEUMPUI_PROBE_PATHS", "/"
)
MARKETPLACE_NEUMPMCP_PROBE_PATHS: Final[str] = os.getenv(
    "MARKETPLACE_NEUMPMCP_PROBE_PATHS", "/mcp"
)
MARKETPLACE_NEUMPMCP_ALLOW_K8S_FALLBACK: Final[bool] = os.getenv(
    "MARKETPLACE_NEUMPMCP_ALLOW_K8S_FALLBACK", "false"
).strip().lower() in {"1", "true", "yes", "y", "on"}

# Routes categorized by expected auth behavior.
MARKETPLACE_UI_ROUTES_CSV: Final[str] = os.getenv("MARKETPLACE_UI_ROUTES", "imagegen,neumpui")
MARKETPLACE_PROTECTED_ROUTES_CSV: Final[str] = os.getenv("MARKETPLACE_PROTECTED_ROUTES", "neumpapi,neumpmcp")

REQUEST_HEADERS: Final[dict[str, str]] = {
    "Connection": "close",
    "User-Agent": "riai-marketplace-sanity/1.0",
    "Accept": "application/json,text/html,*/*",
}


def _split_csv(value: str) -> list[str]:
    return [item.strip() for item in value.split(",") if item.strip()] if value else []


def _normalize_path(path: str) -> str:
    if not path:
        return "/"
    if not path.startswith("/"):
        path = f"/{path}"
    return path.rstrip("/") or "/"


def _probe_paths_csv_to_list(value: str) -> list[str]:
    paths = [item.strip() for item in value.split(",") if item.strip()]
    if not paths:
        return ["/"]
    return paths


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


def _compose_probe_url(base_domain: str, base_route_path: str, probe_suffix: str) -> str:
    base_route_path = _normalize_path(base_route_path)
    probe_suffix = probe_suffix.strip()

    if probe_suffix in {"", "/"}:
        return f"{base_domain}{base_route_path}"

    if not probe_suffix.startswith("/"):
        probe_suffix = f"/{probe_suffix}"

    return f"{base_domain}{base_route_path.rstrip('/')}{probe_suffix}"


def _is_route_k8s_healthy(route_name: str) -> tuple[bool, str]:
    namespace = MARKETPLACE_NAMESPACE
    checks: list[str] = []

    svc = _base.k8s.kubectl("get", "svc", route_name, "-n", namespace, "-o", "name", check=False, timeout=30)
    service_ok = svc.returncode == 0 and bool((svc.stdout or "").strip())
    checks.append(f"service={'ok' if service_ok else 'missing'}")

    ep = _base.k8s.kubectl(
        "get", "endpoints", route_name, "-n", namespace,
        "-o", r"jsonpath={range .subsets[*].addresses[*]}{.ip}{'\n'}{end}",
        check=False,
        timeout=30,
    )
    endpoint_count = len([line.strip() for line in (ep.stdout or "").splitlines() if line.strip()]) if ep.returncode == 0 else 0
    endpoints_ok = endpoint_count > 0
    checks.append(f"endpoints={'ok' if endpoints_ok else 'empty'}({endpoint_count})")

    ing = _base.k8s.kubectl("get", "ingress", route_name, "-n", namespace, "-o", "name", check=False, timeout=30)
    ingress_ok = ing.returncode == 0 and bool((ing.stdout or "").strip())
    checks.append(f"ingress={'ok' if ingress_ok else 'missing'}")

    return (service_ok and endpoints_ok and ingress_ok), "; ".join(checks)


def _allowed_statuses_for_route(route_name: str, *, ui_route: bool) -> set[int]:
    if route_name == "neumpmcp":
        return {200, 202, 400, 401, 403, 405}
    return {200, 301, 302, 303, 307, 308} if ui_route else {200, 401, 403}


def _probe_route(route_name: str, route_base_path: str, *, ui_route: bool, probe_paths: list[str], test_case: str) -> None:
    function_name = f"Route Check: {route_name}"
    route_started_at = perf_counter()
    base_domain = MARKETPLACE_BASE_DOMAIN.rstrip("/")

    class_allowed = _allowed_statuses_for_route(route_name, ui_route=ui_route)
    tested: list[str] = []
    pass_url = ""
    pass_status = 0

    opener = build_opener(_NoRedirect())

    for probe_suffix in probe_paths:
        url = _compose_probe_url(base_domain, route_base_path, probe_suffix)
        try:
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

            status_detail = f"{url} -> HTTP {status_code}"
            if location:
                status_detail += f" (Location={location})"
            tested.append(status_detail)

            if status_code in class_allowed:
                if ui_route and 300 <= status_code < 400 and not location:
                    continue
                pass_url = url
                pass_status = status_code
                break

        except URLError as exc:
            tested.append(f"{url} -> URLError: {exc.reason}")
        except (OSError, ValueError, TimeoutError) as exc:
            tested.append(f"{url} -> {type(exc).__name__}: {exc}")

    response_time_ms = int((perf_counter() - route_started_at) * 1000)

    if pass_url:
        results.add_passed(
            function_name,
            (
                f"pass_url={pass_url}; pass_status={pass_status}; "
                f"tested=[{' | '.join(tested)}]"
            ),
            response_time_ms,
            test_case=test_case,
        )
        return

    if route_name == "neumpmcp" and MARKETPLACE_NEUMPMCP_ALLOW_K8S_FALLBACK:
        k8s_ok, k8s_details = _is_route_k8s_healthy(route_name)
        if k8s_ok:
            results.add_warned(
                function_name,
                (
                    "no valid HTTP probe endpoint confirmed for neumpmcp yet; "
                    f"k8s_route_health=healthy ({k8s_details}); "
                    f"tested=[{' | '.join(tested)}]"
                ),
                response_time_ms,
                test_case=test_case,
            )
            return

    results.add_failed(
        function_name,
        (
            f"no acceptable response from configured probes; expected statuses={sorted(class_allowed)}; "
            f"tested=[{' | '.join(tested)}]"
        ),
        response_time_ms,
        test_case=test_case,
    )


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

    ui_routes = set(_split_csv(MARKETPLACE_UI_ROUTES_CSV))
    protected_routes = set(_split_csv(MARKETPLACE_PROTECTED_ROUTES_CSV))

    required_keys = ["imagegen", "neumpapi", "neumpmcp", "neumpui"]
    missing_keys = [key for key in required_keys if key not in routes or not routes[key]]
    if missing_keys:
        results.add_failed("Route Configuration", f"missing route paths for: {', '.join(missing_keys)}")
        results.print_results()
        return

    route_probe_paths: dict[str, list[str]] = {
        "imagegen": _probe_paths_csv_to_list(MARKETPLACE_IMAGEGEN_PROBE_PATHS),
        "neumpapi": _probe_paths_csv_to_list(MARKETPLACE_NEUMPAPI_PROBE_PATHS),
        "neumpmcp": _probe_paths_csv_to_list(MARKETPLACE_NEUMPMCP_PROBE_PATHS),
        "neumpui": _probe_paths_csv_to_list(MARKETPLACE_NEUMPUI_PROBE_PATHS),
    }

    for route_name in required_keys:
        path = _normalize_path(routes[route_name])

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
            path,
            ui_route=is_ui,
            probe_paths=route_probe_paths.get(route_name, ["/"]),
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
