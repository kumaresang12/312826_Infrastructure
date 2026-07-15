#!/usr/bin/env python3
"""GitHub Environment settings checks for required protection controls.

This script validates selected GitHub Environments and evaluates policy compliance
based on environment type:
- Production: hard fail on policy mismatches
- Sandbox: always pass
- Other types: warnings on policy mismatches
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

_base: SanityBase = SanityBase(COMPONENT_NAME, "GitHub Environment Protection Rules")
logger = _base.logger
results: TestResult = _base.results


@dataclass(frozen=True)
class EnvironmentAssessment:
    """Captured settings and computed compliance for a single environment."""

    env: str
    env_type_raw: str
    env_type_group: str
    required_reviewers_enabled: bool
    admin_bypass_enabled: bool
    branch_limit_display: str
    feat_branches_allowed: bool
    status: str
    notes: str


class GitHubApiClient:
    """Minimal GitHub REST API client using urllib."""

    def __init__(self, token: str, repository: str) -> None:
        self._token = token
        owner_repo = (repository or "").strip().split("/", maxsplit=1)
        if len(owner_repo) != 2 or not owner_repo[0] or not owner_repo[1]:
            raise ValueError("GITHUB_REPOSITORY must be in '<owner>/<repo>' format")
        self.owner = owner_repo[0]
        self.repo = owner_repo[1]

    def _request_json(self, path: str, query: dict[str, str] | None = None) -> dict[str, Any]:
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
        escaped = parse.quote(env_name, safe="")
        path = f"/repos/{self.owner}/{self.repo}/environments/{escaped}"
        return self._request_json(path)

    def get_environment_variables(self, env_name: str) -> list[dict[str, Any]]:
        escaped = parse.quote(env_name, safe="")
        path = f"/repos/{self.owner}/{self.repo}/environments/{escaped}/variables"

        variables: list[dict[str, Any]] = []
        page = 1
        while True:
            payload = self._request_json(path, query={"per_page": "100", "page": str(page)})
            current = payload.get("variables", [])
            if not isinstance(current, list):
                break

            variables.extend(item for item in current if isinstance(item, dict))
            if len(current) < 100:
                break
            page += 1

        return variables

    def get_deployment_branch_policies(self, env_name: str) -> list[str]:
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
    if isinstance(value, bool):
        return value
    if isinstance(value, str):
        return value.strip().lower() in {"1", "true", "yes", "on", "y"}
    return bool(value)


def _classify_environment_type(raw_type: str) -> tuple[str, str]:
    normalized = (raw_type or "").strip()
    lowered = normalized.lower()

    if lowered == "production":
        return ("Production", "production")
    if lowered == "sandbox":
        return ("Sandbox", "sandbox")
    if normalized:
        return (normalized[:1].upper() + normalized[1:], "other")

    return ("Unknown", "other")


def _extract_required_reviewers_enabled(environment_payload: dict[str, Any]) -> bool:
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
        return ("custom policies (empty)", True)

    return ("all branches/tags", True)


def _env_type_sort_key(env_type_group: str) -> int:
    if env_type_group == "production":
        return 0
    if env_type_group == "sandbox":
        return 1
    return 2


def _format_bool_as_yes_no(value: bool) -> str:
    return "yes" if value else "no"


def _format_test_status(value: str) -> str:
    normalized = (value or "").strip().upper()
    if normalized == "PASSED":
        return "PASS"
    if normalized == "WARNED":
        return "WARN"
    if normalized == "FAILED":
        return "FAIL"
    return normalized or "UNKNOWN"


def _is_env_variables_access_forbidden(exc: RuntimeError) -> bool:
    message = str(exc)
    return (
        "environments/" in message
        and "/variables" in message
        and "(403)" in message
        and "Resource not accessible by integration" in message
    )


def _build_markdown_summary(rows: list[EnvironmentAssessment]) -> str:
    lines: list[str] = []
    lines.append("## GitHub Environment Settings")
    lines.append("")

    if not rows:
        lines.append("No environments were provided for evaluation.")
        return "\n".join(lines)

    grouped_order = sorted(rows, key=lambda row: (_env_type_sort_key(row.env_type_group), row.env_type_raw.lower(), row.env.lower()))

    current_group = ""
    for row in grouped_order:
        group_title = row.env_type_raw if row.env_type_raw else "Unknown"
        if group_title != current_group:
            if current_group:
                lines.append("")
            lines.append(f"### Type: {group_title}")
            lines.append("")
            lines.append("| env | type | review req. | bypass | branch limit | test |")
            lines.append("|---|---|---|---|---|---|")
            current_group = group_title

        lines.append(
            "| "
            + " | ".join(
                [
                    row.env,
                    row.env_type_raw,
                    _format_bool_as_yes_no(row.required_reviewers_enabled),
                    _format_bool_as_yes_no(row.admin_bypass_enabled),
                    row.branch_limit_display,
                    _format_test_status(row.status),
                ]
            )
            + " |"
        )

    failures = [row for row in rows if row.status == "FAILED"]
    warnings = [row for row in rows if row.status == "WARNED"]

    lines.append("")
    lines.append("### Evaluation")
    lines.append("")
    lines.append(f"- Failures: {len(failures)}")
    lines.append(f"- Warnings: {len(warnings)}")

    return "\n".join(lines)


def _rows_as_json_data(rows: list[EnvironmentAssessment]) -> list[dict[str, str | bool]]:
    serialized: list[dict[str, str | bool]] = []
    for row in rows:
        serialized.append(
            {
                "env": row.env,
                "type": row.env_type_raw,
                "review_req": _format_bool_as_yes_no(row.required_reviewers_enabled),
                "bypass": _format_bool_as_yes_no(row.admin_bypass_enabled),
                "branch_limit": row.branch_limit_display,
                "test": _format_test_status(row.status),
                "status": row.status,
                "notes": row.notes,
            }
        )
    return serialized


def _write_json_output(rows: list[EnvironmentAssessment]) -> None:
    output_path_raw = os.getenv("ENV_SETTINGS_JSON_OUTPUT", "").strip()
    if not output_path_raw:
        return

    output_path = Path(output_path_raw)
    output_path.parent.mkdir(parents=True, exist_ok=True)

    with output_path.open("w", encoding="utf-8") as output_file:
        json.dump(_rows_as_json_data(rows), output_file, indent=2)
        output_file.write("\n")

    logger.info("Wrote environment settings JSON output: %s", output_path)


def _evaluate_environment(client: GitHubApiClient, env_name: str, env_type_override: str = "") -> EnvironmentAssessment:
    payload = client.get_environment(env_name)
    env_type_access_note = ""

    raw_type = (env_type_override or "").strip()
    if raw_type:
        logger.info("Using ENVIRONMENT_TYPE from workflow environment context for '%s': %s", env_name, raw_type)
    else:
        try:
            variables = client.get_environment_variables(env_name)
        except RuntimeError as exc:
            if _is_env_variables_access_forbidden(exc):
                logger.warning(
                    "No access to environment variables for '%s'; ENVIRONMENT_TYPE will be marked as Unknown",
                    env_name,
                )
                variables = []
                env_type_access_note = "ENVIRONMENT_TYPE unavailable (token lacks environment-variable read permission)"
            else:
                raise

        variables_by_name = {
            str(item.get("name", "")).strip().upper(): str(item.get("value", "")).strip()
            for item in variables
            if isinstance(item, dict)
        }

        raw_type = variables_by_name.get("ENVIRONMENT_TYPE", "")
    type_label, type_group = _classify_environment_type(raw_type)

    required_reviewers_enabled = _extract_required_reviewers_enabled(payload)
    admin_bypass_enabled = _normalized_bool(payload.get("can_admins_bypass", False))

    branch_policy = payload.get("deployment_branch_policy")
    branch_names: list[str] = []
    if isinstance(branch_policy, dict) and _normalized_bool(branch_policy.get("custom_branch_policies", False)):
        branch_names = client.get_deployment_branch_policies(env_name)

    branch_limit_display, feat_branches_allowed = _extract_branch_policy(payload, branch_names)

    violations: list[str] = []
    if not required_reviewers_enabled:
        violations.append("required reviewers disabled")
    if not admin_bypass_enabled:
        violations.append("admin bypass disabled")
    if feat_branches_allowed:
        violations.append("feat/* deployment allowed")

    if type_group == "sandbox":
        status = "PASSED"
        notes = "Sandbox type: restrictions intentionally not enforced"
    elif type_group == "production":
        status = "FAILED" if violations else "PASSED"
        notes = "; ".join(violations) if violations else "All required settings are compliant"
    else:
        status = "WARNED" if violations else "PASSED"
        notes = "; ".join(violations) if violations else "All required settings are compliant"

    if env_type_access_note:
        notes = f"{notes}; {env_type_access_note}" if notes else env_type_access_note
        if status == "PASSED":
            status = "WARNED"

    return EnvironmentAssessment(
        env=env_name,
        env_type_raw=type_label,
        env_type_group=type_group,
        required_reviewers_enabled=required_reviewers_enabled,
        admin_bypass_enabled=admin_bypass_enabled,
        branch_limit_display=branch_limit_display,
        feat_branches_allowed=feat_branches_allowed,
        status=status,
        notes=notes,
    )


def _record_result(row: EnvironmentAssessment) -> None:
    check_name = f"Environment policy check ({row.env})"

    if row.status == "FAILED":
        results.add_failed(check_name, row.notes, test_case=row.env_type_raw)
    elif row.status == "WARNED":
        results.add_warned(check_name, row.notes, test_case=row.env_type_raw)
    else:
        results.add_passed(check_name, row.notes, test_case=row.env_type_raw)


def main() -> int:
    logger.info("=" * 80)
    logger.info("Component: %s | Test: GitHub Environment Protection Rules", _base.component_name_friendly)
    logger.info("=" * 80)

    token = os.getenv("GITHUB_TOKEN", "").strip()
    repository = os.getenv("GITHUB_REPOSITORY", "").strip()
    selected_raw = os.getenv("SELECTED_ENVIRONMENTS", "").strip()
    env_type_override = os.getenv("ENVIRONMENT_TYPE", "").strip()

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
            row = _evaluate_environment(client, env_name, env_type_override=env_type_override)
            rows.append(row)
            _record_result(row)
        except Exception as exc:  # pylint: disable=broad-except
            details = f"Failed to evaluate settings: {type(exc).__name__}: {exc}"
            results.add_failed(f"Environment policy check ({env_name})", details, test_case="Unknown")
            logger.exception("Failed evaluating environment '%s'", env_name)

    summary_markdown = _build_markdown_summary(rows)
    logger.info("\n%s", summary_markdown)
    _write_json_output(rows)

    step_summary_path = os.getenv("GITHUB_STEP_SUMMARY", "").strip()
    if step_summary_path:
        with open(step_summary_path, "a", encoding="utf-8") as summary_file:
            summary_file.write(summary_markdown)
            summary_file.write("\n")

    results.print_results()
    return results.get_return_code()


if __name__ == "__main__":
    sys.exit(main())
