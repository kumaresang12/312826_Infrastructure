"""Shared Keycloak helper functions for auth and JWT validation flows."""

from __future__ import annotations

import json
import logging
import base64
import hashlib
import secrets
from datetime import datetime, timezone
from typing import Any, Dict, Optional, Tuple
from http.cookiejar import CookieJar
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode, urlparse, parse_qs
from urllib.request import Request, urlopen, build_opener, HTTPCookieProcessor, HTTPRedirectHandler

import jwt
from jwt import InvalidTokenError, PyJWK


try:
    from utilities.utility import mask_sensitive_data as _upstream_mask_sensitive_data
except ImportError:
    _upstream_mask_sensitive_data = None


def _mask_sensitive_data(value: str) -> str:
    """Return masked text when utility import is available, otherwise passthrough."""
    if _upstream_mask_sensitive_data is None:
        return value
    return _upstream_mask_sensitive_data(value)


def helper_epoch_claim_to_iso8601(value: Any) -> str:
    """Convert a numeric JWT epoch claim to UTC ISO-8601 string.

    Args:
        value: JWT claim value (typically iat/exp) expected to be epoch seconds.

    Returns:
        ISO-8601 UTC timestamp string when conversion succeeds, "invalid-epoch"
        for out-of-range numeric values, or "n/a" for non-numeric inputs.
    """
    if isinstance(value, (int, float)):
        try:
            return datetime.fromtimestamp(value, tz=timezone.utc).isoformat()
        except (OSError, OverflowError, ValueError):
            return "invalid-epoch"
    return "n/a"


def helper_http_get_json(
    url: str,
    timeout_seconds: int,
    logger: logging.Logger,
    component_name_friendly: str,
    function_name: str = "FunctionNameNotSpecified",
) -> Dict[str, Any]:
    """Perform a GET request and parse JSON response.

    Args:
        url: Fully qualified URL to query.
        timeout_seconds: Request timeout in seconds.
        logger: Logger instance used for diagnostics.
        component_name_friendly: Human-readable component label for log lines.
        function_name: Logical operation name used in log context.

    Returns:
        Parsed JSON body as a dictionary.

    Raises:
        HTTPError: The server returned an HTTP error response.
        URLError: The request failed before receiving a response.
        OSError: Low-level network/IO error.
        ValueError: Response payload could not be parsed as expected.
        json.JSONDecodeError: Response body is not valid JSON.
        RuntimeError: Response status was non-200.
    """
    logger.debug("HTTP GET %s", url)
    req = Request(url, method="GET")
    try:
        with urlopen(req, timeout=timeout_seconds) as resp:
            status_code = resp.status
            body = resp.read().decode("utf-8")
        if status_code != 200:
            logger.error(
                "--> %s request to %s returned non-200 status: %d",
                component_name_friendly,
                url,
                status_code,
            )
            masked_body = _mask_sensitive_data(body)
            logger.debug("Response body (masked): %s", masked_body)
            raise RuntimeError(f"{function_name} returned non-200 status: {status_code}")
        return json.loads(body)
    except HTTPError as exc:
        logger.error("--> %s HTTPError during %s: %s", component_name_friendly, function_name, exc)
        response_body = exc.read().decode("utf-8") if exc.fp else "No response body"
        masked_body = _mask_sensitive_data(response_body)
        logger.debug("Response details (masked): %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        raise
    except URLError as exc:
        logger.error("--> %s URLError during %s: %s", component_name_friendly, function_name, exc.reason)
        logger.debug("Traceback details:", exc_info=True)
        raise
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        logger.error("--> %s error during %s: %s", component_name_friendly, function_name, exc)
        logger.debug("Traceback details:", exc_info=True)
        raise


def helper_post_form_json(
    url: str,
    form_data: dict[str, str],
    timeout_seconds: int,
    logger: logging.Logger,
    component_name_friendly: str,
    function_name: str,
) -> Dict[str, Any]:
    """Perform a form POST request and parse JSON response.

    Args:
        url: Fully qualified endpoint URL.
        form_data: Form fields sent as application/x-www-form-urlencoded.
        timeout_seconds: Request timeout in seconds.
        logger: Logger instance used for diagnostics.
        component_name_friendly: Human-readable component label for log lines.
        function_name: Logical operation name used in log context.

    Returns:
        Parsed JSON body as a dictionary.

    Raises:
        HTTPError: The server returned an HTTP error response.
        URLError: The request failed before receiving a response.
        OSError: Low-level network/IO error.
        ValueError: Response payload could not be parsed as expected.
        json.JSONDecodeError: Response body is not valid JSON.
        RuntimeError: Response status was non-200.
    """
    body_bytes = urlencode(form_data).encode("utf-8")
    req = Request(
        url,
        data=body_bytes,
        headers={"Content-Type": "application/x-www-form-urlencoded"},
        method="POST",
    )

    try:
        with urlopen(req, timeout=timeout_seconds) as resp:
            status_code = resp.status
            body = resp.read().decode("utf-8")

        if status_code != 200:
            logger.error("--> %s request to %s returned non-200 status: %d", component_name_friendly, url, status_code)
            masked_body = _mask_sensitive_data(body)
            logger.debug("Response body (masked): %s", masked_body)
            raise RuntimeError(f"{function_name} returned non-200 status: {status_code}")

        return json.loads(body)

    except HTTPError as exc:
        logger.error("--> %s HTTPError during %s: %s", component_name_friendly, function_name, exc)
        response_body = exc.read().decode("utf-8") if exc.fp else "No response body"
        masked_body = _mask_sensitive_data(response_body)
        logger.debug("Response details (masked): %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        raise
    except URLError as exc:
        logger.error("--> %s URLError during %s: %s", component_name_friendly, function_name, exc.reason)
        logger.debug("Traceback details:", exc_info=True)
        raise
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        logger.error("--> %s error during %s: %s", component_name_friendly, function_name, exc)
        logger.debug("Traceback details:", exc_info=True)
        raise


def helper_check_oidc_discovery(
    discovery_url: str,
    timeout_seconds: int,
    logger: logging.Logger,
    results: Any,
    component_name_friendly: str,
    test_case: str | None = None,
    function_name: str = "OIDC Discovery",
) -> Tuple[Optional[Dict[str, Any]], Optional[str], Optional[str], Optional[str]]:
    """Fetch OIDC discovery and return discovery metadata.

    Args:
        discovery_url: Fully qualified OIDC discovery endpoint URL.
        timeout_seconds: Request timeout in seconds.
        logger: Logger instance used for diagnostics.
        results: Result collector supporting add_passed/add_failed.
        component_name_friendly: Human-readable component label for log lines.
        test_case: Optional test case identifier used in result entries.
        function_name: Logical operation name used in log context.

    Returns:
        Tuple of (discovery_data, issuer, token_endpoint, jwks_uri). On failure,
        returns (None, None, None, None).
    """
    if test_case:
        logger.info("===> [%s] [%s] Fetching OpenID Connect configuration from %s <===", test_case, function_name, discovery_url)
    else:
        logger.info("===> [%s] Fetching OpenID Connect configuration from %s <===", function_name, discovery_url)

    try:
        data = helper_http_get_json(
            discovery_url,
            timeout_seconds,
            logger,
            component_name_friendly,
            function_name,
        )
        required_fields = ["issuer", "token_endpoint", "jwks_uri"]
        missing = [field for field in required_fields if field not in data]

        if missing:
            logger.error("--> Configuration missing required fields: %s", missing)
            if test_case:
                results.add_failed(function_name, f"OIDC configuration missing fields: {missing}", test_case=test_case)
            else:
                results.add_failed(function_name, f"OIDC configuration missing fields: {missing}")
            return None, None, None, None

        issuer = str(data["issuer"]).strip()
        token_endpoint = str(data["token_endpoint"]).strip()
        jwks_uri = str(data["jwks_uri"]).strip()

        empty_fields: list[str] = []
        if not issuer:
            empty_fields.append("issuer")
        if not token_endpoint:
            empty_fields.append("token_endpoint")
        if not jwks_uri:
            empty_fields.append("jwks_uri")

        if empty_fields:
            logger.error("--> Configuration contains empty required fields: %s", empty_fields)
            if test_case:
                results.add_failed(function_name, f"OIDC configuration has empty fields: {empty_fields}", test_case=test_case)
            else:
                results.add_failed(function_name, f"OIDC configuration has empty fields: {empty_fields}")
            return None, None, None, None

        introspection_endpoint = data.get("introspection_endpoint")

        logger.info("issuer: %s", issuer)
        logger.info("token endpoint: %s", token_endpoint)
        logger.info("JWKS URI: %s", jwks_uri)
        if introspection_endpoint:
            logger.info("introspection endpoint: %s", introspection_endpoint)

        details = f"URL={discovery_url}"
        if test_case:
            results.add_passed(function_name, details=details, test_case=test_case)
        else:
            results.add_passed(function_name, details=details)
        return data, issuer, token_endpoint, jwks_uri
    except (HTTPError, URLError, OSError, ValueError, json.JSONDecodeError, RuntimeError) as exc:
        if test_case:
            results.add_failed(function_name, f"{type(exc).__name__}: {exc}", test_case=test_case)
        else:
            results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        return None, None, None, None


def helper_start_keycloak_broker_auth_s256(
    authorization_endpoint: str,
    client_id: str,
    redirect_uri: str,
    scope: str,
    idp_hint: str,
    timeout_seconds: int,
    logger: logging.Logger,
    results: Any,
    component_name_friendly: str,
    test_case: str | None = None,
    function_name: str = "OIDC Broker Auth Redirect",
) -> Optional[Dict[str, Any]]:
    """Start brokered OIDC auth at Keycloak and follow redirects to Microsoft.

    This helper executes only the first leg of the enterprise sign-in flow:
      app -> Keycloak auth endpoint -> Keycloak broker login -> Microsoft login.
    It dynamically generates state, nonce, and PKCE values (S256), follows
    redirects with cookies, and reports whether the final host is
    login.microsoftonline.com.

    Args:
        authorization_endpoint:
            Keycloak authorization endpoint for the realm.
            Example:
            https://devops18.riai-le.accenture.com/keycloak/realms/riai-sec/protocol/openid-connect/auth
        client_id:
            OIDC client identifier at Keycloak.
            Example: canvas-web-core
        redirect_uri:
            Callback URI configured for the Keycloak client.
            Example:
            https://devops18.riai-le.accenture.com/riai/canvas-backend/auth/callback
        scope:
            OIDC scopes passed to the auth request.
            Example: openid profile email
        idp_hint:
            Optional Keycloak identity-provider alias to force broker routing.
            Example: accenture-oidc
        timeout_seconds:
            Network timeout for HTTP requests and redirects.
            Example: 20
        logger:
            Logger used for operational progress/debug messages.
        results:
            Result collector that supports add_passed/add_failed.
        component_name_friendly:
            Human-readable component label for debug logs.
            Example: KC-AUTH-FLOW
        test_case:
            Optional test-case id attached to result rows.
            Example: KC-AUTH-01A
        function_name:
            Result/log function label.
            Example: OIDC Broker Auth Redirect

    Returns:
        Dictionary on successful initialization, including:
          - authorization_url: full Keycloak auth URL with dynamic query params
          - final_url: URL reached after redirect-following
          - final_host: host from final_url
          - is_microsoft_redirect: True when final_host is login.microsoftonline.com
          - redirect_chain: list of followed redirect URLs
          - generated: state/nonce/code_verifier/code_challenge metadata
          - broker_context: parsed session_code/tab_id when present

        Returns None when request building or redirect traversal fails.

    Notes:
        Example Microsoft target URL pattern reached by this helper:
        https://login.microsoftonline.com/<tenant-id>/oauth2/v2.0/authorize?... 
    """
    def _record_failed(message: str) -> None:
        if test_case:
            results.add_failed(function_name, message, test_case=test_case)
        else:
            results.add_failed(function_name, message)

    def _record_passed(message: str) -> None:
        if test_case:
            results.add_passed(function_name, message, test_case=test_case)
        else:
            results.add_passed(function_name, message)

    def _record_info(msg: str) -> None:
        if test_case:
            logger.info("===> [%s] [%s] %s <===", test_case, function_name, msg)
        else:
            logger.info("===> [%s] %s <===", function_name, msg)

    if not authorization_endpoint.strip():
        _record_failed("authorization_endpoint must not be empty")
        return None
    if not client_id.strip():
        _record_failed("client_id must not be empty")
        return None
    if not redirect_uri.strip():
        _record_failed("redirect_uri must not be empty")
        return None
    if not scope.strip():
        _record_failed("scope must not be empty")
        return None

    state = secrets.token_urlsafe(32)
    nonce = secrets.token_urlsafe(24)
    code_verifier = secrets.token_urlsafe(64)
    challenge_bytes = hashlib.sha256(code_verifier.encode("utf-8")).digest()
    code_challenge = base64.urlsafe_b64encode(challenge_bytes).decode("utf-8").rstrip("=")

    query: dict[str, str] = {
        "client_id": client_id,
        "redirect_uri": redirect_uri,
        "response_type": "code",
        "scope": scope,
        "state": state,
        "nonce": nonce,
        "code_challenge": code_challenge,
        "code_challenge_method": "S256",
    }
    if idp_hint.strip():
        query["kc_idp_hint"] = idp_hint.strip()

    auth_url = f"{authorization_endpoint}?{urlencode(query)}"
    _record_info(f"Starting broker auth request at {authorization_endpoint}")

    redirect_chain: list[str] = []

    class _TrackingRedirectHandler(HTTPRedirectHandler):
        def redirect_request(self, req, fp, code, msg, headers, newurl):  # type: ignore[no-untyped-def]
            redirect_chain.append(str(newurl))
            return super().redirect_request(req, fp, code, msg, headers, newurl)

    cookie_jar = CookieJar()
    opener = build_opener(HTTPCookieProcessor(cookie_jar), _TrackingRedirectHandler())
    request = Request(auth_url, method="GET")

    try:
        with opener.open(request, timeout=timeout_seconds) as response:
            final_url = str(response.geturl())
    except (HTTPError, URLError, OSError, ValueError, RuntimeError) as exc:
        _record_failed(f"{type(exc).__name__}: {exc}")
        return None

    final_host = (urlparse(final_url).hostname or "").lower()
    is_microsoft_redirect = final_host == "login.microsoftonline.com"

    parsed_params = parse_qs(urlparse(final_url).query)
    session_code = parsed_params.get("session_code", [""])[0]
    tab_id = parsed_params.get("tab_id", [""])[0]

    if is_microsoft_redirect:
        _record_passed(f"redirected to Microsoft login host={final_host}; URL={final_url}")
    else:
        _record_failed(
            "Flow did not reach Microsoft login. "
            f"final_host={final_host or 'n/a'}; final_url={final_url}"
        )

    logger.debug(
        "%s broker auth init details: state_len=%d nonce_len=%d verifier_len=%d redirects=%d",
        component_name_friendly,
        len(state),
        len(nonce),
        len(code_verifier),
        len(redirect_chain),
    )

    return {
        "authorization_url": auth_url,
        "final_url": final_url,
        "final_host": final_host,
        "is_microsoft_redirect": is_microsoft_redirect,
        "redirect_chain": redirect_chain,
        "generated": {
            "state": state,
            "nonce": nonce,
            "code_verifier": code_verifier,
            "code_challenge": code_challenge,
            "code_challenge_method": "S256",
        },
        "broker_context": {
            "session_code": session_code,
            "tab_id": tab_id,
        },
    }


def helper_acquire_access_token_client_credentials(
    token_endpoint: str,
    client_id: Optional[str],
    client_secret: Optional[str],
    timeout_seconds: int,
    logger: logging.Logger,
    results: Any,
    component_name_friendly: str,
    function_name: str = "Token Acquisition",
) -> Optional[str]:
    """Acquire an access token using client_credentials grant.

    Args:
        token_endpoint: OAuth2 token endpoint URL.
        client_id: OAuth2 client ID.
        client_secret: OAuth2 client secret.
        timeout_seconds: Request timeout in seconds.
        logger: Logger instance used for diagnostics.
        results: Result collector supporting add_passed/add_failed.
        component_name_friendly: Human-readable component label for log lines.
        function_name: Logical operation name used in log context.

    Returns:
        Access token string on success; otherwise None.
    """
    if not client_id or not client_secret:
        msg = "KEYCLOAK_CLIENT_ID and KEYCLOAK_CLIENT_SECRET must be set for client_credentials flow"
        logger.error("--> %s %s", component_name_friendly, msg)
        results.add_failed(function_name, msg)
        return None

    logger.info("===> [%s] Requesting access token via client_credentials at %s <===", function_name, token_endpoint)

    try:
        payload = helper_post_form_json(
            token_endpoint,
            {
                "grant_type": "client_credentials",
                "client_id": client_id,
                "client_secret": client_secret,
            },
            timeout_seconds,
            logger,
            component_name_friendly,
            function_name,
        )

        access_token = payload.get("access_token")
        if not access_token:
            logger.error("--> %s token response missing 'access_token'", component_name_friendly)
            results.add_failed(function_name, "token response missing 'access_token'")
            return None

        logger.debug("%s received access token (length=%d characters)", component_name_friendly, len(access_token))
        results.add_passed(function_name)
        return str(access_token)

    except (HTTPError, URLError, OSError, ValueError, json.JSONDecodeError, RuntimeError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        return None


def helper_fetch_jwks(
    jwks_uri: str,
    timeout_seconds: int,
    logger: logging.Logger,
    results: Any,
    component_name_friendly: str,
    function_name: str = "JWKS Fetch",
) -> Optional[Dict[str, Any]]:
    """Fetch and validate JWKS document shape.

    Args:
        jwks_uri: Fully qualified JWKS endpoint URL.
        timeout_seconds: Request timeout in seconds.
        logger: Logger instance used for diagnostics.
        results: Result collector supporting add_passed/add_failed.
        component_name_friendly: Human-readable component label for log lines.
        function_name: Logical operation name used in log context.

    Returns:
        Parsed JWKS document dictionary on success; otherwise None.
    """
    logger.info("===> [%s] Fetching JWKS from %s <===", function_name, jwks_uri)

    try:
        data = helper_http_get_json(
            jwks_uri,
            timeout_seconds,
            logger,
            component_name_friendly,
            function_name,
        )
        if "keys" not in data or not isinstance(data["keys"], list) or not data["keys"]:
            logger.error("--> %s JWKS document has no 'keys' entries", component_name_friendly)
            results.add_failed(function_name, "JWKS document missing 'keys'")
            return None

        logger.debug("%s JWKS contains %d keys", component_name_friendly, len(data["keys"]))
        results.add_passed(function_name)
        return data
    except (HTTPError, URLError, OSError, ValueError, json.JSONDecodeError, RuntimeError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        return None


def helper_select_jwk_for_token(
    access_token: str,
    jwks: Dict[str, Any],
    logger: logging.Logger,
    component_name_friendly: str,
) -> Tuple[Optional[Dict[str, Any]], Optional[str]]:
    """Select the best matching JWK for a JWT.

    Args:
        access_token: JWT access token string.
        jwks: Parsed JWKS document containing keys.
        logger: Logger instance used for diagnostics.
        component_name_friendly: Human-readable component label for log lines.

    Returns:
        Tuple of (selected_jwk, alg). Returns (None, None) when no suitable key
        can be selected.
    """
    try:
        header = jwt.get_unverified_header(access_token)
    except (ValueError, TypeError, KeyError) as exc:
        logger.error("--> %s failed to parse JWT header for key selection: %s", component_name_friendly, exc)
        logger.debug("Traceback details:", exc_info=True)
        return None, None

    kid = str(header.get("kid", "")).strip()
    alg = header.get("alg")

    if not kid:
        logger.error("--> %s JWT header missing required 'kid'", component_name_friendly)
        return None, None

    keys = jwks.get("keys") or []
    for key in keys:
        if isinstance(key, dict) and str(key.get("kid", "")).strip() == kid:
            return key, alg

    logger.error("--> %s no matching JWK found for kid '%s'", component_name_friendly, kid)
    return None, None


def helper_validate_jwt_offline(
    access_token: str,
    issuer: str,
    jwks: Dict[str, Any],
    expected_aud: Optional[str],
    logger: logging.Logger,
    results: Any,
    component_name_friendly: str,
    test_case: str | None = None,
    function_name: str = "JWT Validation",
) -> bool:
    """Validate JWT signature and key claims offline using JWKS.

    Args:
        access_token: JWT access token string.
        issuer: Expected issuer claim value.
        jwks: Parsed JWKS document containing keys.
        expected_aud: Optional expected audience value.
        logger: Logger instance used for diagnostics.
        results: Result collector supporting add_passed/add_failed.
        component_name_friendly: Human-readable component label for log lines.
        test_case: Optional test case identifier used in result entries.
        function_name: Logical operation name used in log context.

    Returns:
        True when signature and configured claims validate; otherwise False.
    """
    if test_case:
        logger.info("===> [%s] [%s] Validating access token offline <===", test_case, function_name)
    else:
        logger.info("===> [%s] Validating access token offline <===", function_name)

    try:
        unverified_header = jwt.get_unverified_header(access_token)
    except (ValueError, TypeError, KeyError) as exc:
        if test_case:
            results.add_failed(function_name, f"InvalidTokenError: failed to parse JWT header ({exc})", test_case=test_case)
        else:
            results.add_failed(function_name, f"InvalidTokenError: failed to parse JWT header ({exc})")
        return False

    token_type = str(unverified_header.get("typ", "")).strip()
    if token_type.lower() != "jwt":
        message = f"Unsupported token type in JWT header: typ={token_type or 'n/a'}; expected=JWT"
        logger.error("--> %s %s", component_name_friendly, message)
        if test_case:
            results.add_failed(function_name, message, test_case=test_case)
        else:
            results.add_failed(function_name, message)
        return False

    jwk, alg = helper_select_jwk_for_token(access_token, jwks, logger, component_name_friendly)
    if jwk is None:
        if test_case:
            results.add_failed(function_name, "Unable to select JWK for token", test_case=test_case)
        else:
            results.add_failed(function_name, "Unable to select JWK for token")
        return False

    if not alg:
        alg = jwk.get("alg", "")

    alg = str(alg).strip().upper()
    allowed_algorithms = {"RS256"}

    if not alg:
        msg = "JWT header/JWK missing signature algorithm (alg)"
        logger.error("--> %s %s", component_name_friendly, msg)
        if test_case:
            results.add_failed(function_name, msg, test_case=test_case)
        else:
            results.add_failed(function_name, msg)
        return False

    if alg.lower() == "none":
        msg = '"none" is not a supported signature algorithm'
        logger.error("--> %s %s", component_name_friendly, msg)
        if test_case:
            results.add_failed(function_name, msg, test_case=test_case)
        else:
            results.add_failed(function_name, msg)
        return False

    if alg not in allowed_algorithms:
        msg = f"Unsupported signature algorithm: alg={alg}; allowed={sorted(allowed_algorithms)}"
        logger.error("--> %s %s", component_name_friendly, msg)
        if test_case:
            results.add_failed(function_name, msg, test_case=test_case)
        else:
            results.add_failed(function_name, msg)
        return False

    try:
        pyjwk = PyJWK.from_dict(jwk, algorithm=alg)
    except (TypeError, ValueError, KeyError) as exc:
        logger.error("--> %s failed to construct public key from JWK: %s", component_name_friendly, exc)
        logger.debug("Traceback details:", exc_info=True)
        if test_case:
            results.add_failed(function_name, f"JWK error: {exc}", test_case=test_case)
        else:
            results.add_failed(function_name, f"JWK error: {exc}")
        return False

    verify_aud: bool = bool(expected_aud and expected_aud.strip())

    options = {
        "verify_signature": True,
        "verify_exp": True,
        "verify_iss": True,
        "verify_aud": verify_aud,
        "verify_nbf": True,
    }

    try:
        payload = jwt.decode(
            access_token,
            key=pyjwk,
            algorithms=[alg],
            issuer=issuer,
            audience=expected_aud if verify_aud else None,
            options=options,
            leeway=30,
        )

        iat = payload.get("iat")
        nbf = payload.get("nbf")
        exp = payload.get("exp")
        iat_iso = helper_epoch_claim_to_iso8601(iat)
        nbf_iso = helper_epoch_claim_to_iso8601(nbf)
        exp_iso = helper_epoch_claim_to_iso8601(exp)

        def _epoch_or_none(value: Any) -> int | None:
            if isinstance(value, (int, float)):
                return int(value)
            return None

        leeway_seconds = 30
        now_epoch = int(datetime.now(timezone.utc).timestamp())

        iat_epoch = _epoch_or_none(iat)
        nbf_epoch = _epoch_or_none(nbf)
        exp_epoch = _epoch_or_none(exp)

        if iat_epoch is not None and iat_epoch > now_epoch + leeway_seconds:
            raise ValueError(f"iat is in the future: iat={iat_epoch}, now={now_epoch}")

        if nbf_epoch is not None and nbf_epoch > now_epoch + leeway_seconds:
            raise ValueError(f"nbf is in the future: nbf={nbf_epoch}, now={now_epoch}")

        if iat_epoch is not None and exp_epoch is not None and exp_epoch <= iat_epoch:
            raise ValueError(f"invalid token lifetime window: exp={exp_epoch} <= iat={iat_epoch}")

        logger.debug(
            "JWT decoded successfully: sub=%s, azp=%s, aud=%s, iss=%s, iat=%s (%s), nbf=%s (%s), exp=%s (%s), scope=%s",
            payload.get("sub"),
            payload.get("azp"),
            payload.get("aud"),
            payload.get("iss"),
            iat,
            iat_iso,
            nbf,
            nbf_iso,
            exp,
            exp_iso,
            payload.get("scope"),
        )
    except InvalidTokenError as exc:
        logger.error("--> %s JWT validation failed: %s", component_name_friendly, exc)
        logger.debug("Traceback details:", exc_info=True)
        if test_case:
            results.add_failed(function_name, f"InvalidTokenError: {exc}", test_case=test_case)
        else:
            results.add_failed(function_name, f"InvalidTokenError: {exc}")
        return False
    except (TypeError, ValueError, KeyError) as exc:
        logger.error("--> %s unexpected error during JWT validation: %s", component_name_friendly, exc)
        logger.debug("Traceback details:", exc_info=True)
        if test_case:
            results.add_failed(function_name, f"{type(exc).__name__}: {exc}", test_case=test_case)
        else:
            results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        return False

    logger.info(
        "%s JWT validation succeeded (claims verified: iss, exp, iat/nbf-sanity%s)",
        component_name_friendly,
        ", aud" if verify_aud else "",
    )
    audience_message = ""
    if verify_aud:
        audience_message = f", aud verified (expected={expected_aud}, token_aud={payload.get('aud')})"

    pass_message = (
        f"typ=JWT, kid matched in JWKS, alg={alg}, "
        f"signature valid, iss/exp verified, iat/nbf sanity checked"
        f"{audience_message}"
    )
    if test_case:
        results.add_passed(function_name, pass_message, test_case=test_case)
    else:
        results.add_passed(function_name, pass_message)
    return True


def helper_introspect_token(
    introspection_endpoint: str,
    access_token: str,
    enable_introspection: bool,
    client_id: Optional[str],
    client_secret: Optional[str],
    timeout_seconds: int,
    logger: logging.Logger,
    results: Any,
    component_name_friendly: str,
    function_name: str = "Introspection",
) -> None:
    """Introspect an access token if enabled.

    Args:
        introspection_endpoint: Token introspection endpoint URL.
        access_token: Access token string to introspect.
        enable_introspection: Whether introspection is enabled for this run.
        client_id: OAuth2 client ID used for introspection authentication.
        client_secret: OAuth2 client secret used for introspection authentication.
        timeout_seconds: Request timeout in seconds.
        logger: Logger instance used for diagnostics.
        results: Result collector supporting add_passed/add_failed/add_skipped.
        component_name_friendly: Human-readable component label for log lines.
        function_name: Logical operation name used in log context.

    Returns:
        None. Outcome is recorded in the provided results collector.
    """
    if not enable_introspection:
        logger.info("===> [%s] Introspection disabled via KEYCLOAK_ENABLE_INTROSPECTION <===", function_name)
        results.add_skipped(function_name, "introspection disabled via KEYCLOAK_ENABLE_INTROSPECTION")
        return

    if not introspection_endpoint:
        msg = "Introspection endpoint not provided in discovery document"
        logger.error("--> %s %s", component_name_friendly, msg)
        results.add_failed(function_name, msg)
        return

    logger.info("===> [%s] Introspecting access token at %s <===", function_name, introspection_endpoint)

    try:
        payload = helper_post_form_json(
            introspection_endpoint,
            {
                "token": access_token,
                "token_type_hint": "access_token",
                "client_id": client_id or "",
                "client_secret": client_secret or "",
            },
            timeout_seconds,
            logger,
            component_name_friendly,
            function_name,
        )

        active = payload.get("active", False)
        if not active:
            logger.error("--> %s introspection reports token as inactive", component_name_friendly)
            results.add_failed(function_name, "introspection active=false")
            return

        logger.debug("%s introspection indicates token is active", component_name_friendly)
        results.add_passed(function_name)

    except (HTTPError, URLError, OSError, ValueError, json.JSONDecodeError, RuntimeError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
