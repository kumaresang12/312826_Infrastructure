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
from datetime import datetime, timezone
from typing import Any

import boto3
import pandas as pd
import streamlit as st
from botocore.exceptions import BotoCoreError, ClientError

BUCKET = "312826-riai-deployment-artifacts"
DEFAULT_REGION = "us-east-1"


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


# ---------- UI helpers --------------------------------------------------------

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

    with st.sidebar:
        st.markdown("### Navigation")
        view = st.radio(
            "View",
            ["Overview", "Per application", "Per environment", "Activity"],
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
