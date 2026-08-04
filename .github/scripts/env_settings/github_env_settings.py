#!/usr/bin/env python3
"""GitHub Environment settings overview collector.

This script validates selected GitHub Environment names and retrieves selected
environment protection settings via GitHub REST API for markdown and JSON
reporting.
"""

from __future__ import annotations

import json
import os
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Any
from urllib import error, parse, request

# sys.path setup — must happen before importing local packages (utilities.*)
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from utilities.sanity_base import SanityBase  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from utilities.test_result import TestResult  # noqa: E402  # pylint: disable=wrong-import-position,import-error

COMPONENT_NAME = "github_env_settings"

_base: SanityBase = SanityBase(COMPONENT_NAME, "GitHub Environment Settings Overview")
logger = _base.logger
results: TestResult = _base.results


@dataclass(frozen=True)
class EnvironmentAssessment:
    """Captured GitHub environment settings for a single environment.

    Field semantics:
        required_reviewers_enabled/admin_bypass_enabled/feat_branches_allowed:
            True/False when known, None when unavailable (for example due to
            permission restrictions).
        retrieved:
            False when the environment-level retrieval failed and fallback
            values were emitted for reporting.
    """

    env: str
    required_reviewers_enabled: bool | None
    admin_bypass_enabled: bool | None
    branch_limit_display: str
    feat_branches_allowed: bool | None
    retrieved: bool
    notes: str


class GitHubApiClient:
    """Minimal GitHub REST API client using urllib."""

    def __init__(self, token: str, repository: str) -> None:
        """Initialize the API client and validate repository format.

        Args:
            token: GitHub token used for REST calls.
            repository: Repository in '<owner>/<repo>' format.

        Raises:
            ValueError: If repository is missing or not in '<owner>/<repo>' format.
        """
        self._token = token
        owner_repo = (repository or "").strip().split("/", maxsplit=1)
        if len(owner_repo) != 2 or not owner_repo[0] or not owner_repo[1]:
            raise ValueError("GITHUB_REPOSITORY must be in '<owner>/<repo>' format")
        self.owner = owner_repo[0]
        self.repo = owner_repo[1]

    def _request_json(self, path: str, query: dict[str, str] | None = None) -> dict[str, Any]:
        """Execute a GitHub GET request and return parsed JSON payload.

        Args:
            path: API path portion (for example '/repos/<owner>/<repo>/environments').
            query: Optional query parameters appended to the request URL.

        Returns:
            Parsed JSON response as a dictionary.

        Raises:
            RuntimeError: If HTTP/network errors occur or GitHub returns a non-success status.
        """
        qs = ""
        if query:
            qs = f"?{parse.urlencode(query)}"

        url = f"https://api.github.com{path}{qs}"
        req = request.Request(
            url,
            headers={
                "Accept": "application/vnd.github+json",
                "Authorization": f"Bearer {self._token}",
                "X-GitHub-Api-Version": "2022-11-28",
            },
            method="GET",
        )

        try:
            with request.urlopen(req, timeout=30) as response:  # noqa: S310 - controlled GitHub API URL
                payload = response.read().decode("utf-8")
            return json.loads(payload)
        except error.HTTPError as exc:
            details = ""
            try:
                details = exc.read().decode("utf-8")
            except Exception:  # pylint: disable=broad-except
                details = ""
            raise RuntimeError(
                f"GitHub API GET failed ({exc.code}) for path '{path}': {details or exc.reason}"
            ) from exc
        except error.URLError as exc:
            raise RuntimeError(f"GitHub API request failed for path '{path}': {exc.reason}") from exc

    def get_environment(self, env_name: str) -> dict[str, Any]:
        """Fetch a GitHub Environment definition.

        Args:
            env_name: Environment name in GitHub.

        Returns:
            Environment payload from GitHub REST API.
        """
        escaped = parse.quote(env_name, safe="")
        path = f"/repos/{self.owner}/{self.repo}/environments/{escaped}"
        return self._request_json(path)

    def get_deployment_branch_policies(self, env_name: str) -> list[str]:
        """Fetch deployment branch policy names for an environment (paginated).

        Args:
            env_name: Environment name in GitHub.

        Returns:
            Branch pattern names (for example 'main' or 'feat/*').
        """
        escaped = parse.quote(env_name, safe="")
        path = f"/repos/{self.owner}/{self.repo}/environments/{escaped}/deployment-branch-policies"

        names: list[str] = []
        page = 1
        while True:
            payload = self._request_json(path, query={"per_page": "100", "page": str(page)})
            policies = payload.get("branch_policies", [])
            if not isinstance(policies, list):
                break

            for policy in policies:
                if not isinstance(policy, dict):
                    continue
                policy_name = str(policy.get("name", "")).strip()
                if policy_name:
                    names.append(policy_name)

            if len(policies) < 100:
                break
            page += 1

        return names


def _normalized_bool(value: Any) -> bool:
    """Normalize loose bool-like values into strict booleans.

    Args:
        value: Input value to normalize.

    Returns:
        Normalized boolean value.
    """
    if isinstance(value, bool):
        return value
    if isinstance(value, str):
        return value.strip().lower() in {"1", "true", "yes", "on", "y"}
    return bool(value)


def _extract_required_reviewers_enabled(environment_payload: dict[str, Any]) -> bool:
    """Return True when required reviewers are configured.

    Args:
        environment_payload: Environment object returned by the GitHub API.

    Returns:
        True if a required_reviewers rule exists and has at least one reviewer.
    """
    protection_rules = environment_payload.get("protection_rules", [])
    if not isinstance(protection_rules, list):
        return False

    for rule in protection_rules:
        if not isinstance(rule, dict):
            continue
        if str(rule.get("type", "")).strip() != "required_reviewers":
            continue

        reviewers = rule.get("reviewers", [])
        if isinstance(reviewers, list) and len(reviewers) > 0:
            return True

    return False


def _extract_branch_policy(environment_payload: dict[str, Any], branch_names: list[str]) -> tuple[str, bool]:
    """Build branch policy display text and whether feat/* is effectively allowed.

    Args:
        environment_payload: Environment object returned by the GitHub API.
        branch_names: Custom branch policy names from the dedicated policy API.

    Returns:
        Tuple of (display_text, feat_allowed).
    """
    deployment_policy = environment_payload.get("deployment_branch_policy")
    if not isinstance(deployment_policy, dict):
        return ("all branches/tags", True)

    protected_branches = _normalized_bool(deployment_policy.get("protected_branches", False))
    custom_branch_policies = _normalized_bool(deployment_policy.get("custom_branch_policies", False))

    if protected_branches and not custom_branch_policies:
        return ("protected branches only", False)

    cleaned_names = sorted({name.strip() for name in branch_names if name and name.strip()})

    if custom_branch_policies:
        if cleaned_names:
            feat_allowed = any(name.lower().startswith("feat/") for name in cleaned_names)
            return (", ".join(cleaned_names), feat_allowed)
        return ("custom policies (empty, treated as unrestricted)", True)

    return ("all branches/tags", True)


def _format_bool_as_yes_no(value: bool | None) -> str:
    """Render tri-state bool as yes/no/none for JSON rows.

    Args:
        value: Tri-state boolean value.

    Returns:
        "yes", "no", or "none".
    """
    if value is None:
        return "none"
    return "yes" if value else "no"


def _format_bool_as_symbol(value: bool | None) -> str:
    """Render tri-state bool as symbols for markdown summary tables.

    Args:
        value: Tri-state boolean value.

    Returns:
        "✓" for True, "X" for False, or "?" for None.
    """
    if value is None:
        return "?"
    return "✓" if value else "X"


def _build_markdown_summary(rows: list[EnvironmentAssessment]) -> str:
    """Build markdown summary table sorted alphabetically by environment name.

    Args:
        rows: Evaluated rows, one per environment.

    Returns:
        Markdown text for both logs and GitHub step summary.
    """
    lines: list[str] = []
    lines.append("## GitHub Environment Settings Overview")
    lines.append("")

    if not rows:
        lines.append("No environments were provided for evaluation.")
        return "\n".join(lines)

    sorted_rows = sorted(rows, key=lambda row: row.env.lower())
    lines.append("| env | review req. | admin bypass | feat/* allowed | branch limit | notes |")
    lines.append("|---|:---:|:---:|:---:|---|---|")
    for row in sorted_rows:
        lines.append(
            "| "
            + " | ".join(
                [
                    row.env,
                    _format_bool_as_symbol(row.required_reviewers_enabled),
                    _format_bool_as_symbol(row.admin_bypass_enabled),
                    _format_bool_as_symbol(row.feat_branches_allowed),
                    row.branch_limit_display,
                    row.notes,
                ]
            )
            + " |"
        )

    return "\n".join(lines)


def _rows_as_json_data(rows: list[EnvironmentAssessment]) -> list[dict[str, str | bool]]:
    """Serialize row objects into JSON-friendly dictionaries.

    Args:
        rows: Environment settings rows.

    Returns:
        Alphabetically sorted rows containing display fields and the explicit
        retrieval flag.
    """
    serialized: list[dict[str, str | bool]] = []
    for row in sorted(rows, key=lambda item: item.env.lower()):
        serialized.append(
            {
                "env": row.env,
                "review_req": _format_bool_as_yes_no(row.required_reviewers_enabled),
                "bypass": _format_bool_as_yes_no(row.admin_bypass_enabled),
                "branch_limit": row.branch_limit_display,
                "feat_branches_allowed": _format_bool_as_yes_no(row.feat_branches_allowed),
                "retrieved": row.retrieved,
                "notes": row.notes,
            }
        )
    return serialized


def _write_json_output(rows: list[EnvironmentAssessment]) -> None:
    """Write JSON output file when ENV_SETTINGS_JSON_OUTPUT is configured.

    This output is consumed by workflow aggregation and artifact export.
    """
    output_path_raw = os.getenv("ENV_SETTINGS_JSON_OUTPUT", "").strip()
    if not output_path_raw:
        return

    output_path = Path(output_path_raw)
    output_path.parent.mkdir(parents=True, exist_ok=True)

    with output_path.open("w", encoding="utf-8") as output_file:
        json.dump(_rows_as_json_data(rows), output_file, indent=2)
        output_file.write("\n")

    logger.info("Wrote environment settings JSON output: %s", output_path)


def _should_write_step_summary() -> bool:
    """Return whether this run should append to GITHUB_STEP_SUMMARY.

    ENV_SETTINGS_WRITE_STEP_SUMMARY can be set to false/0/no/off to suppress
    per-job summary output (useful for large matrix runs).
    """
    value = os.getenv("ENV_SETTINGS_WRITE_STEP_SUMMARY", "true").strip().lower()
    return value not in {"0", "false", "no", "off"}


def _is_permission_error(exc: RuntimeError) -> bool:
    """Return True when a RuntimeError message indicates permission denial.

    Args:
        exc: RuntimeError raised by API helper calls.

    Returns:
        True for known 403/permission-denied patterns.
    """
    message = str(exc).lower()
    return "(403)" in message or "resource not accessible by integration" in message


def _is_simulated_failure_for_env(env_name: str) -> bool:
    """Return True when retrieval simulation is enabled for devops18.

    Args:
        env_name: Environment name currently being evaluated.

    Returns:
        True if SIMULATE_ENVIRONMENT_FAILURE_DEVOPS18 is enabled and the
        current environment is devops18.
    """
    simulate_enabled = _normalized_bool(os.getenv("SIMULATE_ENVIRONMENT_FAILURE_DEVOPS18", "false"))
    return simulate_enabled and (env_name or "").strip().lower() == "devops18"


def _evaluate_environment(client: GitHubApiClient, env_name: str) -> EnvironmentAssessment:
    """Retrieve one environment and return a normalized settings snapshot.

    Args:
        client: GitHub API client wrapper.
        env_name: Environment name to evaluate.

    Returns:
        EnvironmentAssessment row with tri-state fields and retrieval flag.

    Raises:
        RuntimeError: For non-permission API failures.
    """
    if _is_simulated_failure_for_env(env_name):
        return EnvironmentAssessment(
            env=env_name,
            required_reviewers_enabled=None,
            admin_bypass_enabled=None,
            branch_limit_display="unavailable",
            feat_branches_allowed=None,
            retrieved=False,
            notes="Simulated retrieval failure for testing",
        )

    try:
        payload = client.get_environment(env_name)
    except RuntimeError as exc:
        if _is_permission_error(exc):
            return EnvironmentAssessment(
                env=env_name,
                required_reviewers_enabled=None,
                admin_bypass_enabled=None,
                branch_limit_display="unavailable",
                feat_branches_allowed=None,
                retrieved=False,
                notes="Permission denied retrieving environment settings",
            )
        raise

    notes_parts: list[str] = []

    required_reviewers_enabled = _extract_required_reviewers_enabled(payload)
    admin_bypass_enabled = _normalized_bool(payload.get("can_admins_bypass", False))

    branch_policy = payload.get("deployment_branch_policy")
    branch_names: list[str] = []
    branch_limit_display, feat_branches_allowed = ("all branches/tags", True)
    if isinstance(branch_policy, dict) and _normalized_bool(branch_policy.get("custom_branch_policies", False)):
        try:
            branch_names = client.get_deployment_branch_policies(env_name)
            branch_limit_display, feat_branches_allowed = _extract_branch_policy(payload, branch_names)
        except RuntimeError as exc:
            if _is_permission_error(exc):
                branch_limit_display = "custom policies (unavailable: permission denied)"
                feat_branches_allowed = None
                notes_parts.append("Permission denied retrieving deployment branch policies")
            else:
                raise
    else:
        branch_limit_display, feat_branches_allowed = _extract_branch_policy(payload, branch_names)

    notes = "; ".join(notes_parts)

    return EnvironmentAssessment(
        env=env_name,
        required_reviewers_enabled=required_reviewers_enabled,
        admin_bypass_enabled=admin_bypass_enabled,
        branch_limit_display=branch_limit_display,
        feat_branches_allowed=feat_branches_allowed,
        retrieved=True,
        notes=notes,
    )


def _record_result(row: EnvironmentAssessment) -> None:
    """Record row result for shared TestResult aggregation.

    Args:
        row: Evaluated environment row.

    Notes:
        Unretrieved rows are recorded as warnings so return codes can reflect
        partial data-collection outcomes.
    """
    check_name = f"Environment settings retrieval ({row.env})"
    if not row.retrieved:
        details = row.notes or "Environment settings could not be retrieved"
        results.add_warned(check_name, details, test_case="settings")
        return
    results.add_passed(check_name, row.notes, test_case="settings")


def main() -> int:
    """Entrypoint for GitHub environment settings overview collection.

    Critical code path:
    1) Validate required runtime inputs (token, repo, selected environments).
    2) Retrieve settings for each environment via _evaluate_environment().
    3) Record per-environment outcome for return-code semantics.
    4) Build markdown summary and write optional JSON output.
    5) Append summary to GITHUB_STEP_SUMMARY and return aggregated exit code.

    Returns:
        Process exit code from TestResult aggregation:
        0 for pass, 2 for warning-only, 1 for failure.
    """
    logger.info("=" * 80)
    logger.info("Component: %s | Test: GitHub Environment Settings Overview", _base.component_name_friendly)
    logger.info("=" * 80)

    token = os.getenv("GITHUB_TOKEN", "").strip()
    repository = os.getenv("GITHUB_REPOSITORY", "").strip()
    selected_raw = os.getenv("SELECTED_ENVIRONMENTS", "").strip()
    if not token:
        logger.error("Missing GITHUB_TOKEN")
        return 1

    if not repository:
        logger.error("Missing GITHUB_REPOSITORY")
        return 1

    selected_environments = [name.strip() for name in selected_raw.split(",") if name.strip()]
    if not selected_environments:
        logger.error("No selected environments provided in SELECTED_ENVIRONMENTS")
        return 1

    logger.info("Checking %d environment(s): %s", len(selected_environments), ", ".join(selected_environments))

    client = GitHubApiClient(token=token, repository=repository)

    rows: list[EnvironmentAssessment] = []
    for env_name in selected_environments:
        try:
            row = _evaluate_environment(client, env_name)
            rows.append(row)
            _record_result(row)
        except Exception as exc:  # pylint: disable=broad-except
            details = f"Failed to evaluate settings: {type(exc).__name__}: {exc}"
            results.add_failed(f"Environment settings retrieval ({env_name})", details, test_case="Unknown")
            logger.exception("Failed evaluating environment '%s'", env_name)

    summary_markdown = _build_markdown_summary(rows)
    logger.info("\n%s", summary_markdown)
    _write_json_output(rows)

    step_summary_path = os.getenv("GITHUB_STEP_SUMMARY", "").strip()
    if step_summary_path and _should_write_step_summary():
        with open(step_summary_path, "a", encoding="utf-8") as summary_file:
            summary_file.write(summary_markdown)
            summary_file.write("\n")

    results.print_results()
    return results.get_return_code()


if __name__ == "__main__":
    sys.exit(main())
