"""
RIAI Deployment Dashboard

Reads deployment metadata from the S3 bucket populated by the CI/CD pipeline
and renders per-application and per-environment views.

S3 layout (bucket: 312826-riai-deployment-artifacts)
    applications/<app>/LATEST                              -> text, latest released version
    applications/<app>/<version>/artifact-manifest.json    -> build metadata
    applications/<app>/<version>/deploy-values.yaml        -> deploy values (optional)
    deployments/<YYYY-MM-DD>/<app>-<env>-<ts>.json         -> chronological deploy log
    state/<env>/<app>/current.json                         -> currently-deployed version per env
    state/<env>/<app>/<version>.json                       -> deployment history per env
    promotions/<YYYY-MM-DD>/<app>-<version>-<env>.json     -> promotion records
"""

from __future__ import annotations

import json
import os
import re
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from typing import Any

import boto3
import pandas as pd
import requests
import streamlit as st
from botocore.exceptions import BotoCoreError, ClientError

from auth import (
    AuthenticatedUser,
    get_current_user,
    get_user_role_display,
    is_oidc_enabled,
    is_privileged_user,
)

BUCKET = "312826-riai-deployment-artifacts"
DEFAULT_REGION = "us-east-1"

INFRA_REPO = os.environ.get("INFRA_REPO", "Accenture-NEU/312826_Infrastructure")
GITHUB_API = "https://api.github.com"
TAG_PATTERN = re.compile(r"^(.+)-((?:devops|dev|prod|demo|staging|uat)\d{2})$")
SEMVER_PATTERN = re.compile(r"\d+\.\d+\.\d+")


# ---------- S3 helpers --------------------------------------------------------

@st.cache_resource
def s3_client():
    return boto3.client("s3", region_name=DEFAULT_REGION)


def _list_prefixes(prefix: str) -> list[str]:
    """Return immediate sub-prefix names under ``prefix`` (delimiter='/')."""
    paginator = s3_client().get_paginator("list_objects_v2")
    out: list[str] = []
    for page in paginator.paginate(Bucket=BUCKET, Prefix=prefix, Delimiter="/"):
        for cp in page.get("CommonPrefixes") or []:
            sub = cp["Prefix"][len(prefix):].rstrip("/")
            if sub:
                out.append(sub)
    return out


def _list_objects(prefix: str) -> list[dict[str, Any]]:
    paginator = s3_client().get_paginator("list_objects_v2")
    out: list[dict[str, Any]] = []
    for page in paginator.paginate(Bucket=BUCKET, Prefix=prefix):
        out.extend(page.get("Contents") or [])
    return out


def _get_text(key: str) -> str | None:
    try:
        obj = s3_client().get_object(Bucket=BUCKET, Key=key)
    except ClientError as e:
        if e.response.get("Error", {}).get("Code") in {"NoSuchKey", "404"}:
            return None
        raise
    return obj["Body"].read().decode("utf-8")


def _get_json(key: str) -> dict[str, Any] | None:
    raw = _get_text(key)
    if raw is None:
        return None
    try:
        return json.loads(raw)
    except json.JSONDecodeError:
        return None


# ---------- Data loaders (cached) --------------------------------------------

@st.cache_data(ttl=60, show_spinner=False)
def load_applications() -> list[str]:
    return sorted(_list_prefixes("applications/"))


@st.cache_data(ttl=60, show_spinner=False)
def load_environments() -> list[str]:
    return sorted(_list_prefixes("state/"))


@st.cache_data(ttl=60, show_spinner=False)
def load_current_state() -> pd.DataFrame:
    """All `state/<env>/<app>/current.json` entries as a flat dataframe."""
    rows: list[dict[str, Any]] = []
    for obj in _list_objects("state/"):
        key = obj["Key"]
        if not key.endswith("/current.json"):
            continue
        data = _get_json(key) or {}
        dep = data.get("deployment", {})
        meta = data.get("metadata", {})
        rows.append(
            {
                "application": dep.get("application"),
                "environment": dep.get("environment"),
                "environmentType": dep.get("environmentType"),
                "version": dep.get("version"),
                "namespace": dep.get("namespace"),
                "deploymentType": dep.get("deploymentType"),
                "deployedBy": meta.get("deployedBy"),
                "deployedAt": meta.get("deployedAt"),
                "workflowRunId": meta.get("workflowRunId"),
                "workflowRunUrl": meta.get("workflowRunUrl"),
            }
        )
    df = pd.DataFrame(rows)
    if not df.empty:
        df["deployedAt"] = pd.to_datetime(df["deployedAt"], errors="coerce", utc=True)
    return df


@st.cache_data(ttl=60, show_spinner=False)
def load_state_history(env: str, app: str) -> pd.DataFrame:
    """All historical state objects for an env/app combination."""
    rows: list[dict[str, Any]] = []
    for obj in _list_objects(f"state/{env}/{app}/"):
        key = obj["Key"]
        if key.endswith("/current.json"):
            continue
        data = _get_json(key) or {}
        dep = data.get("deployment", {})
        meta = data.get("metadata", {})
        rows.append(
            {
                "version": dep.get("version"),
                "deployedAt": meta.get("deployedAt"),
                "deployedBy": meta.get("deployedBy"),
                "workflowRunId": meta.get("workflowRunId"),
                "workflowRunUrl": meta.get("workflowRunUrl"),
                "key": key,
            }
        )
    df = pd.DataFrame(rows)
    if not df.empty:
        df["deployedAt"] = pd.to_datetime(df["deployedAt"], errors="coerce", utc=True)
        df = df.sort_values("deployedAt", ascending=False, na_position="last")
    return df


@st.cache_data(ttl=60, show_spinner=False)
def load_deployment_log(app: str | None = None) -> pd.DataFrame:
    """Chronological deployment log (optionally filtered by application)."""
    rows: list[dict[str, Any]] = []
    for obj in _list_objects("deployments/"):
        key = obj["Key"]
        if not key.endswith(".json"):
            continue
        if app and f"/{app}-" not in key:
            continue
        data = _get_json(key) or {}
        dep = data.get("deployment", {})
        meta = data.get("metadata", {})
        rows.append(
            {
                "application": dep.get("application"),
                "environment": dep.get("environment"),
                "environmentType": dep.get("environmentType"),
                "version": dep.get("version"),
                "namespace": dep.get("namespace"),
                "deploymentType": dep.get("deploymentType"),
                "deployedAt": meta.get("deployedAt"),
                "deployedBy": meta.get("deployedBy"),
                "workflowRunId": meta.get("workflowRunId"),
                "workflowRunUrl": meta.get("workflowRunUrl"),
            }
        )
    df = pd.DataFrame(rows)
    if not df.empty:
        df["deployedAt"] = pd.to_datetime(df["deployedAt"], errors="coerce", utc=True)
        df = df.sort_values("deployedAt", ascending=False, na_position="last")
    return df


@st.cache_data(ttl=60, show_spinner=False)
def load_app_versions(app: str) -> pd.DataFrame:
    """Versions published to S3 for an application (from artifact-manifest.json)."""
    rows: list[dict[str, Any]] = []
    for sub in _list_prefixes(f"applications/{app}/"):
        manifest = _get_json(f"applications/{app}/{sub}/artifact-manifest.json")
        if not manifest:
            continue
        build = manifest.get("build", {})
        artifact = manifest.get("artifact", {})
        images = manifest.get("images") or []
        first_image = images[0] if images else {}
        rows.append(
            {
                "version": artifact.get("version") or sub,
                "buildTimestamp": build.get("buildTimestamp"),
                "branch": build.get("branch"),
                "commitSha": build.get("commitSha"),
                "buildNumber": build.get("buildNumber"),
                "repository": build.get("repository"),
                "workflowRunUrl": build.get("workflowRunUrl"),
                "image": (
                    f"{first_image.get('registry')}/"
                    f"{first_image.get('repository')}:{first_image.get('tag')}"
                    if first_image
                    else None
                ),
                "imageDigest": first_image.get("digest") if first_image else None,
            }
        )
    df = pd.DataFrame(rows)
    if not df.empty:
        df["buildTimestamp"] = pd.to_datetime(df["buildTimestamp"], errors="coerce", utc=True)
        df = df.sort_values("buildTimestamp", ascending=False, na_position="last")
    return df


@st.cache_data(ttl=60, show_spinner=False)
def load_latest_marker(app: str) -> str | None:
    return (_get_text(f"applications/{app}/LATEST") or "").strip() or None


@st.cache_data(ttl=60, show_spinner=False)
def load_promotions(app: str | None = None) -> pd.DataFrame:
    rows: list[dict[str, Any]] = []
    for obj in _list_objects("promotions/"):
        key = obj["Key"]
        if not key.endswith(".json"):
            continue
        if app and f"/{app}-" not in key:
            continue
        data = _get_json(key) or {}
        promo = data.get("promotion", {})
        meta = data.get("metadata", {})
        rows.append(
            {
                "application": promo.get("application"),
                "version": promo.get("version"),
                "targetEnvironment": promo.get("targetEnvironment"),
                "sourceAccountId": promo.get("sourceAccountId"),
                "targetAccountId": promo.get("targetAccountId"),
                "targetRegion": promo.get("targetRegion"),
                "imageDigest": promo.get("imageDigest"),
                "promotedAt": meta.get("promotedAt"),
                "promotedBy": meta.get("promotedBy"),
                "workflowRunUrl": meta.get("workflowRunUrl"),
            }
        )
    df = pd.DataFrame(rows)
    if not df.empty:
        df["promotedAt"] = pd.to_datetime(df["promotedAt"], errors="coerce", utc=True)
        df = df.sort_values("promotedAt", ascending=False, na_position="last")
    return df


# ---------- GitHub helpers (technical components view) -----------------------
#
# The Infrastructure repo tags each successful component apply as
# `<component>-<environment>` (e.g., `aurora-devops18`). Annotated tags carry
# `Run:`, `Actor:`, `Ref:` lines in the body. We mirror the extraction logic
# from scripts/deployment-dashboard.ps1 but read it via the GitHub REST API so
# the dashboard doesn't need a local checkout.

@st.cache_resource
def _resolve_github_token() -> tuple[str | None, str]:
    """Find a GitHub token. Returns (token, source) where source is one of
    'env', 'gh-cli', 'none' — useful for surfacing in the UI."""
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token:
        return token, "env"
    # Local-dev convenience: pick up `gh auth login` credentials. In ECS the
    # gh CLI isn't installed and this just fails fast.
    try:
        import subprocess
        result = subprocess.run(
            ["gh", "auth", "token"],
            capture_output=True,
            text=True,
            timeout=5,
        )
        if result.returncode == 0 and result.stdout.strip():
            return result.stdout.strip(), "gh-cli"
    except (FileNotFoundError, OSError):
        pass
    return None, "none"


@st.cache_resource
def github_session() -> requests.Session:
    s = requests.Session()
    token, _ = _resolve_github_token()
    if token:
        s.headers["Authorization"] = f"Bearer {token}"
    s.headers["Accept"] = "application/vnd.github+json"
    s.headers["X-GitHub-Api-Version"] = "2022-11-28"
    s.headers["User-Agent"] = "riai-deployment-dashboard"
    return s


def _gh_get(path: str, params: dict | None = None) -> Any:
    r = github_session().get(f"{GITHUB_API}{path}", params=params, timeout=15)
    r.raise_for_status()
    return r.json()


def _list_tag_refs() -> list[dict[str, Any]]:
    """Return all tag refs (paginated) for the Infrastructure repo."""
    out: list[dict[str, Any]] = []
    seen_refs: set[str] = set()
    page = 1
    last_fingerprint: tuple[int, str, str] | None = None
    while True:
        batch = _gh_get(
            f"/repos/{INFRA_REPO}/git/refs/tags",
            params={"per_page": 100, "page": page},
        )
        if not isinstance(batch, list) or not batch:
            break

        # Some GitHub refs endpoints may ignore pagination and keep returning
        # the same full payload for every page. Guard against endless loops.
        first_ref = batch[0].get("ref", "")
        last_ref = batch[-1].get("ref", "")
        fingerprint = (len(batch), first_ref, last_ref)
        if last_fingerprint == fingerprint:
            break
        last_fingerprint = fingerprint

        added = 0
        for ref in batch:
            ref_name = ref.get("ref")
            if not ref_name or ref_name in seen_refs:
                continue
            seen_refs.add(ref_name)
            out.append(ref)
            added += 1

        # If no new refs were discovered, pagination is effectively stuck.
        if added == 0:
            break

        if len(batch) < 100:
            break
        page += 1
    return out


def _parse_annotation_body(body: str) -> dict[str, str]:
    """Pull `Run:`, `Actor:`, `Ref:` lines out of an annotated tag body."""
    fields = {"runUrl": "", "actor": "", "ref": ""}
    for line in (body or "").splitlines():
        m = re.match(r"^Run:\s*(\S+)", line)
        if m:
            fields["runUrl"] = m.group(1)
            continue
        m = re.match(r"^Actor:\s*(\S+)", line)
        if m:
            fields["actor"] = m.group(1)
            continue
        m = re.match(r"^Ref:\s*(\S+)", line)
        if m:
            fields["ref"] = m.group(1)
    return fields


def _resolve_tag(ref: dict[str, Any]) -> dict[str, Any] | None:
    """Resolve a single tag ref to a deployment row.

    Mirrors `git for-each-ref` + `git tag -l -n99` from the PowerShell script:
      - tag name -> component + environment via TAG_PATTERN
      - tagger date (annotated) or commit date (lightweight)
      - dereferenced commit SHA + commit subject
      - Run/Actor/Ref from annotated body (if present)
    """
    tag_name = ref["ref"].removeprefix("refs/tags/")
    if SEMVER_PATTERN.search(tag_name):
        return None
    m = TAG_PATTERN.match(tag_name)
    if not m:
        return None

    component, environment = m.group(1), m.group(2)
    obj_sha = ref["object"]["sha"]
    obj_type = ref["object"]["type"]

    deployed_at: str | None = None
    commit_sha = ""
    commit_subject = ""
    extras = {"runUrl": "", "actor": "", "ref": ""}

    if obj_type == "tag":
        tag_obj = _gh_get(f"/repos/{INFRA_REPO}/git/tags/{obj_sha}")
        deployed_at = tag_obj.get("tagger", {}).get("date")
        extras = _parse_annotation_body(tag_obj.get("message", ""))
        commit_sha = tag_obj.get("object", {}).get("sha", "")
    else:
        commit_sha = obj_sha

    if commit_sha:
        commit = _gh_get(f"/repos/{INFRA_REPO}/git/commits/{commit_sha}")
        commit_subject = (commit.get("message", "") or "").splitlines()[0] if commit.get("message") else ""
        if not deployed_at:
            deployed_at = commit.get("committer", {}).get("date") or commit.get("author", {}).get("date")

    return {
        "tag": tag_name,
        "component": component,
        "environment": environment,
        "deployedAt": deployed_at,
        "commitSha": commit_sha[:7] if commit_sha else "",
        "message": commit_subject,
        "actor": extras["actor"],
        "ref": extras["ref"],
        "runUrl": extras["runUrl"],
    }


@st.cache_data(ttl=300, show_spinner=False)
def load_technical_components() -> pd.DataFrame:
    refs = _list_tag_refs()
    candidates = [
        r for r in refs
        if TAG_PATTERN.match(r["ref"].removeprefix("refs/tags/"))
        and not SEMVER_PATTERN.search(r["ref"].removeprefix("refs/tags/"))
    ]
    rows: list[dict[str, Any]] = []
    if candidates:
        with ThreadPoolExecutor(max_workers=8) as pool:
            for row in pool.map(_resolve_tag, candidates):
                if row:
                    rows.append(row)
    df = pd.DataFrame(rows)
    if not df.empty:
        df["deployedAt"] = pd.to_datetime(df["deployedAt"], errors="coerce", utc=True)
        df = df.sort_values("deployedAt", ascending=False, na_position="last")
    return df


@st.cache_data(ttl=300, show_spinner=False)
def load_technical_components_diagnostics() -> dict[str, Any]:
    """Return high-level diagnostics for GitHub technical component loading."""
    refs = _list_tag_refs()
    ref_names = [r["ref"].removeprefix("refs/tags/") for r in refs if "ref" in r]
    matching = [
        t for t in ref_names
        if TAG_PATTERN.match(t) and not SEMVER_PATTERN.search(t)
    ]
    return {
        "totalTagRefs": len(ref_names),
        "matchingDeploymentTags": len(matching),
        "sampleTags": matching[:5],
    }


# ---------- UI helpers --------------------------------------------------------

def render_user_info(user: AuthenticatedUser | None) -> None:
    """Render user information in the sidebar."""
    if not is_oidc_enabled():
        st.caption("🔓 Authentication disabled")
        return

    if user is None:
        st.warning("⚠️ Not authenticated")
        return

    st.markdown(f"**👤 {user.display_name}**")
    if user.email:
        st.caption(f"📧 {user.email}")

    # Show role badge
    role_display = get_user_role_display(user)
    st.caption(f"Role: {role_display}")

    if user.roles:
        with st.expander("🎭 All Roles", expanded=False):
            for role in sorted(user.roles):
                st.caption(f"• {role}")

    if user.groups:
        with st.expander("👥 Groups", expanded=False):
            for group in sorted(user.groups):
                st.caption(f"• {group}")


ENV_TYPE_COLORS = {
    "development": "#3b82f6",
    "test": "#8b5cf6",
    "staging": "#f59e0b",
    "production": "#ef4444",
}


def env_type_badge(env_type: str | None) -> str:
    if not env_type:
        return ""
    color = ENV_TYPE_COLORS.get(env_type.lower(), "#6b7280")
    return (
        f"<span style='background:{color};color:#fff;padding:2px 8px;"
        f"border-radius:10px;font-size:0.75rem;'>{env_type}</span>"
    )


def humanize_age(ts: datetime | pd.Timestamp | None) -> str:
    if ts is None or pd.isna(ts):
        return "—"
    if isinstance(ts, pd.Timestamp):
        ts = ts.to_pydatetime()
    if ts.tzinfo is None:
        ts = ts.replace(tzinfo=timezone.utc)
    delta = datetime.now(timezone.utc) - ts
    secs = int(delta.total_seconds())
    if secs < 60:
        return f"{secs}s ago"
    if secs < 3600:
        return f"{secs // 60}m ago"
    if secs < 86400:
        return f"{secs // 3600}h ago"
    return f"{secs // 86400}d ago"


def link_or_dash(url: str | None, label: str = "open") -> str:
    if not url:
        return "—"
    return f"[{label}]({url})"


# ---------- Views -------------------------------------------------------------

def view_overview() -> None:
    st.subheader("Fleet overview")

    state_df = load_current_state()
    if state_df.empty:
        st.info("No deployment state recorded yet.")
        return

    apps = state_df["application"].nunique()
    envs = state_df["environment"].nunique()
    deploys = len(state_df)
    last = state_df["deployedAt"].max()

    c1, c2, c3, c4 = st.columns(4)
    c1.metric("Applications", apps)
    c2.metric("Environments", envs)
    c3.metric("Active deployments", deploys)
    c4.metric("Most recent", humanize_age(last))

    st.markdown("#### App / environment matrix")
    matrix = (
        state_df.pivot_table(
            index="application",
            columns="environment",
            values="version",
            aggfunc="first",
        )
        .fillna("—")
    )
    st.dataframe(matrix, width="stretch")


def view_per_application() -> None:
    apps = load_applications()
    if not apps:
        st.info("No applications found in the bucket.")
        return

    app = st.selectbox("Application", apps, key="per_app_select")
    if not app:
        return

    latest = load_latest_marker(app)
    versions_df = load_app_versions(app)
    state_df = load_current_state()
    app_state = (
        state_df[state_df["application"] == app] if not state_df.empty else pd.DataFrame()
    )

    c1, c2, c3 = st.columns(3)
    c1.metric("LATEST tag", latest or "—")
    c2.metric("Versions in bucket", len(versions_df))
    c3.metric("Active environments", 0 if app_state.empty else app_state["environment"].nunique())

    st.markdown("#### Currently deployed")
    if app_state.empty:
        st.caption("Not currently deployed to any environment.")
    else:
        for _, row in app_state.sort_values("environment").iterrows():
            with st.container(border=True):
                top = st.columns([2, 2, 2, 3])
                top[0].markdown(
                    f"**{row['environment']}** &nbsp; {env_type_badge(row['environmentType'])}",
                    unsafe_allow_html=True,
                )
                top[1].markdown(f"`{row['version']}`")
                top[2].markdown(humanize_age(row["deployedAt"]))
                top[3].markdown(
                    f"by `{row['deployedBy'] or '—'}` · "
                    f"{link_or_dash(row['workflowRunUrl'], 'workflow run')}"
                )

    st.markdown("#### Build history")
    if versions_df.empty:
        st.caption("No build manifests found.")
    else:
        display = versions_df.copy()
        display["latest"] = display["version"].apply(lambda v: "✓" if v == latest else "")
        st.dataframe(
            display[
                [
                    "version",
                    "latest",
                    "buildTimestamp",
                    "branch",
                    "commitSha",
                    "buildNumber",
                    "image",
                    "workflowRunUrl",
                ]
            ],
            width="stretch",
            hide_index=True,
            column_config={
                "workflowRunUrl": st.column_config.LinkColumn("workflow run"),
                "buildTimestamp": st.column_config.DatetimeColumn("built", format="YYYY-MM-DD HH:mm UTC"),
            },
        )

    st.markdown("#### Deployment timeline")
    log = load_deployment_log(app=app)
    if log.empty:
        st.caption("No deployment events recorded.")
    else:
        st.dataframe(
            log[
                [
                    "deployedAt",
                    "environment",
                    "environmentType",
                    "version",
                    "deployedBy",
                    "workflowRunUrl",
                ]
            ],
            width="stretch",
            hide_index=True,
            column_config={
                "workflowRunUrl": st.column_config.LinkColumn("workflow run"),
                "deployedAt": st.column_config.DatetimeColumn("deployed", format="YYYY-MM-DD HH:mm UTC"),
            },
        )

    st.markdown("#### Promotions")
    promos = load_promotions(app=app)
    if promos.empty:
        st.caption("No promotions recorded.")
    else:
        st.dataframe(
            promos[
                [
                    "promotedAt",
                    "version",
                    "targetEnvironment",
                    "targetAccountId",
                    "targetRegion",
                    "promotedBy",
                    "workflowRunUrl",
                ]
            ],
            width="stretch",
            hide_index=True,
            column_config={
                "workflowRunUrl": st.column_config.LinkColumn("workflow run"),
                "promotedAt": st.column_config.DatetimeColumn("promoted", format="YYYY-MM-DD HH:mm UTC"),
            },
        )


def view_per_environment() -> None:
    envs = load_environments()
    if not envs:
        st.info("No environments found in the bucket.")
        return

    env = st.selectbox("Environment", envs, key="per_env_select")
    if not env:
        return

    state_df = load_current_state()
    env_state = state_df[state_df["environment"] == env] if not state_df.empty else pd.DataFrame()

    if env_state.empty:
        st.caption("No applications currently deployed to this environment.")
        return

    env_type = env_state["environmentType"].dropna().iloc[0] if not env_state["environmentType"].dropna().empty else None

    c1, c2, c3 = st.columns(3)
    c1.markdown(f"**Type** &nbsp; {env_type_badge(env_type)}", unsafe_allow_html=True)
    c2.metric("Apps deployed", len(env_state))
    c3.metric("Most recent deploy", humanize_age(env_state["deployedAt"].max()))

    st.markdown("#### Currently deployed applications")
    for _, row in env_state.sort_values("application").iterrows():
        with st.container(border=True):
            top = st.columns([3, 2, 2, 3])
            top[0].markdown(f"**{row['application']}**")
            top[1].markdown(f"`{row['version']}`")
            top[2].markdown(humanize_age(row["deployedAt"]))
            top[3].markdown(
                f"by `{row['deployedBy'] or '—'}` · "
                f"{link_or_dash(row['workflowRunUrl'], 'workflow run')}"
            )
            top2 = st.columns([3, 3, 3])
            top2[0].caption(f"namespace: `{row['namespace'] or '—'}`")
            top2[1].caption(f"type: {row['deploymentType'] or '—'}")
            top2[2].caption(
                f"deployed at: {row['deployedAt'].strftime('%Y-%m-%d %H:%M UTC') if pd.notna(row['deployedAt']) else '—'}"
            )

    st.markdown("#### Recent activity")
    log = load_deployment_log()
    env_log = log[log["environment"] == env] if not log.empty else pd.DataFrame()
    if env_log.empty:
        st.caption("No deployment events recorded for this environment.")
    else:
        st.dataframe(
            env_log[
                [
                    "deployedAt",
                    "application",
                    "version",
                    "deployedBy",
                    "workflowRunUrl",
                ]
            ].head(50),
            width="stretch",
            hide_index=True,
            column_config={
                "workflowRunUrl": st.column_config.LinkColumn("workflow run"),
                "deployedAt": st.column_config.DatetimeColumn("deployed", format="YYYY-MM-DD HH:mm UTC"),
            },
        )


def view_technical_components() -> None:
    st.subheader("Technical components")
    st.caption(
        f"Source: deployment tags in `{INFRA_REPO}` "
        "(format `<component>-<environment>`, refreshed every 5 min)"
    )

    token, source = _resolve_github_token()
    if not token:
        st.warning(
            "No GitHub token found. The Infrastructure repo is private, so the "
            "dashboard cannot list its tags. Set `GITHUB_TOKEN` (or run "
            "`gh auth login` locally — the dashboard picks that up automatically)."
        )
        return
    st.caption(f"Token source: `{source}`")

    try:
        diag = load_technical_components_diagnostics()
        df = load_technical_components()
    except requests.HTTPError as e:
        st.error(f"GitHub API error: {e.response.status_code} {e.response.reason}")
        st.caption(e.response.text[:500])
        return
    except requests.RequestException as e:
        st.error(f"GitHub request failed: {e}")
        return

    if df.empty:
        st.caption(
            "Diagnostics: "
            f"tag refs={diag['totalTagRefs']}, "
            f"matching deployment tags={diag['matchingDeploymentTags']}"
        )
        st.info(
            f"No deployment tags matching `<component>-<env>` found in `{INFRA_REPO}`."
        )
        return

    st.caption(
        "Diagnostics: "
        f"tag refs={diag['totalTagRefs']}, "
        f"matching deployment tags={diag['matchingDeploymentTags']}, "
        f"resolved rows={len(df)}"
    )

    components = sorted(df["component"].unique().tolist())
    environments = sorted(df["environment"].unique().tolist())
    last = df["deployedAt"].max()

    c1, c2, c3, c4 = st.columns(4)
    c1.metric("Components", len(components))
    c2.metric("Environments", len(environments))
    c3.metric("Tagged deployments", len(df))
    c4.metric("Most recent", humanize_age(last))

    st.markdown("#### Component / environment matrix")
    matrix = (
        df.pivot_table(
            index="component",
            columns="environment",
            values="commitSha",
            aggfunc="first",
        )
        .fillna("—")
    )
    st.dataframe(matrix, width="stretch")

    st.markdown("#### Filters")
    f1, f2 = st.columns(2)
    sel_component = f1.selectbox(
        "Component", ["(all)"] + components, key="tc_component"
    )
    sel_environment = f2.selectbox(
        "Environment", ["(all)"] + environments, key="tc_environment"
    )

    filtered = df
    if sel_component != "(all)":
        filtered = filtered[filtered["component"] == sel_component]
    if sel_environment != "(all)":
        filtered = filtered[filtered["environment"] == sel_environment]

    st.markdown("#### Deployments")
    if filtered.empty:
        st.caption("No tags match the filters.")
    else:
        st.dataframe(
            filtered[
                [
                    "deployedAt",
                    "component",
                    "environment",
                    "commitSha",
                    "actor",
                    "ref",
                    "message",
                    "runUrl",
                ]
            ],
            width="stretch",
            hide_index=True,
            column_config={
                "deployedAt": st.column_config.DatetimeColumn(
                    "deployed", format="YYYY-MM-DD HH:mm UTC"
                ),
                "runUrl": st.column_config.LinkColumn("workflow run"),
                "commitSha": st.column_config.TextColumn("commit"),
            },
        )


def view_activity() -> None:
    log = load_deployment_log()
    promos = load_promotions()

    st.subheader("Recent deployments")
    if log.empty:
        st.caption("No deployment events recorded.")
    else:
        st.dataframe(
            log.head(100),
            width="stretch",
            hide_index=True,
            column_config={
                "workflowRunUrl": st.column_config.LinkColumn("workflow run"),
                "deployedAt": st.column_config.DatetimeColumn("deployed", format="YYYY-MM-DD HH:mm UTC"),
            },
        )

    st.subheader("Recent promotions")
    if promos.empty:
        st.caption("No promotions recorded.")
    else:
        st.dataframe(
            promos.head(100),
            width="stretch",
            hide_index=True,
            column_config={
                "workflowRunUrl": st.column_config.LinkColumn("workflow run"),
                "promotedAt": st.column_config.DatetimeColumn("promoted", format="YYYY-MM-DD HH:mm UTC"),
            },
        )


# ---------- Main --------------------------------------------------------------

def main() -> None:
    st.set_page_config(
        page_title="RIAI Deployment Dashboard",
        page_icon="🚀",
        layout="wide",
    )

    st.title("RIAI Deployment Dashboard")
    st.caption(f"Source: `s3://{BUCKET}` — refreshed every 60s (cache)")

    # Get authenticated user (if OIDC is enabled)
    current_user = get_current_user()

    with st.sidebar:
        # User info section (at the top of sidebar)
        st.markdown("### User")
        render_user_info(current_user)
        st.markdown("---")

        st.markdown("### Navigation")

        # Build navigation options based on user role
        # Viewers can only see Overview, Per application, Per environment
        # Admins and Power Users can see all pages
        nav_options = [
            "Overview",
            "Per application",
            "Per environment",
        ]
        if is_privileged_user(current_user):
            nav_options.extend([
                "Technical components",
                "Activity",
            ])

        view = st.radio(
            "View",
            nav_options,
            label_visibility="collapsed",
        )
        st.markdown("---")
        if st.button("Refresh now", width="stretch"):
            st.cache_data.clear()
            st.rerun()
        st.caption(f"AWS region: `{DEFAULT_REGION}`")

    try:
        if view == "Overview":
            view_overview()
        elif view == "Per application":
            view_per_application()
        elif view == "Per environment":
            view_per_environment()
        elif view == "Technical components":
            view_technical_components()
        else:
            view_activity()
    except (BotoCoreError, ClientError) as e:
        st.error(f"AWS error: {e}")
        st.info(
            "Check that your AWS credentials are configured "
            "(`aws sts get-caller-identity`) and that you have read access to the bucket."
        )


if __name__ == "__main__":
    main()
