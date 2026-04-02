"""ALB target health and CloudWatch metrics checks.

Detects:
  - Unhealthy targets in ALB / NLB target groups
  - Elevated 5xx error rates from CloudWatch
  - High target response time (p99 latency)
  - Missing or unreachable load balancers
"""

from __future__ import annotations

import json
import logging
import re
from datetime import datetime, timedelta, timezone
from typing import TYPE_CHECKING

from diagnostics.models import Finding, Severity, Status

if TYPE_CHECKING:
    from diagnostics.runner import ReadOnlyKubectl

COMPONENT = "alb-health"

# CloudWatch thresholds
P99_LATENCY_WARN_SECONDS = 2.0
P99_LATENCY_CRITICAL_SECONDS = 5.0
ERROR_5XX_WARN_THRESHOLD = 10
ERROR_5XX_CRITICAL_THRESHOLD = 50


def run_checks(
    kctl: "ReadOnlyKubectl",
    logger: logging.Logger,
    namespaces: list[str],
    region: str = "eu-west-1",
) -> list[Finding]:
    """Discover load balancers from K8s Services/Ingresses and check their health."""
    findings: list[Finding] = []

    lb_hostnames = _discover_lb_hostnames(kctl, logger, namespaces)
    if not lb_hostnames:
        findings.append(Finding(
            id="ALB-001",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary="No LoadBalancer-type Services or Ingress resources with LB hostname found",
            commands_run=kctl.drain_commands_log(),
        ))
        return findings

    logger.info("Discovered %d load-balancer hostname(s): %s", len(lb_hostnames), ", ".join(lb_hostnames))

    # Resolve hostnames to ARNs via AWS CLI
    lb_arns = _resolve_lb_arns(kctl, logger, lb_hostnames, region)
    if not lb_arns:
        findings.append(Finding(
            id="ALB-001",
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.UNKNOWN,
            summary="Could not resolve any load-balancer ARNs via AWS CLI",
            evidence=f"hostnames={lb_hostnames}",
            recommendation="Verify AWS credentials and elbv2 permissions",
            commands_run=kctl.drain_commands_log(),
        ))
        return findings

    # Check target health for each LB
    for lb_arn, hostname in lb_arns:
        _check_target_health(kctl, logger, lb_arn, hostname, region, findings)
        _check_cloudwatch_metrics(kctl, logger, lb_arn, hostname, region, findings)

    return findings


# ---------- LB discovery from Kubernetes resources ----------------------------


def _discover_lb_hostnames(
    kctl: "ReadOnlyKubectl",
    logger: logging.Logger,
    namespaces: list[str],
) -> list[str]:
    """Find LoadBalancer hostnames from Services and Ingresses."""
    hostnames: list[str] = []

    for ns in namespaces:
        # Services of type LoadBalancer
        svc_data = kctl.get_json("services", "-n", ns)
        if svc_data:
            for svc in svc_data.get("items", []):
                svc_type = svc.get("spec", {}).get("type", "")
                if svc_type == "LoadBalancer":
                    ingress_list = svc.get("status", {}).get("loadBalancer", {}).get("ingress", [])
                    for ing in ingress_list:
                        hostname = ing.get("hostname", "")
                        if hostname and hostname not in hostnames:
                            hostnames.append(hostname)

        # Ingress resources
        ing_data = kctl.get_json("ingress", "-n", ns)
        if ing_data:
            for ing in ing_data.get("items", []):
                ingress_list = ing.get("status", {}).get("loadBalancer", {}).get("ingress", [])
                for entry in ingress_list:
                    hostname = entry.get("hostname", "")
                    if hostname and hostname not in hostnames:
                        hostnames.append(hostname)

    return hostnames


def _resolve_lb_arns(
    kctl: "ReadOnlyKubectl",
    logger: logging.Logger,
    hostnames: list[str],
    region: str,
) -> list[tuple[str, str]]:
    """Resolve LB hostnames to ARNs using AWS CLI."""
    result = kctl.aws_cli(
        "elbv2", "describe-load-balancers",
        "--region", region,
        "--output", "json",
    )
    if result.returncode != 0:
        logger.warning("AWS CLI describe-load-balancers failed: %s", (result.stderr or "").strip()[:300])
        return []

    try:
        data = json.loads(result.stdout or "{}")
    except json.JSONDecodeError:
        logger.warning("Could not parse describe-load-balancers JSON output")
        return []

    lb_list = data.get("LoadBalancers", [])
    resolved: list[tuple[str, str]] = []

    for lb in lb_list:
        dns_name = lb.get("DNSName", "")
        arn = lb.get("LoadBalancerArn", "")
        if dns_name and arn:
            for hostname in hostnames:
                if dns_name.lower() == hostname.lower() or hostname.lower() in dns_name.lower():
                    resolved.append((arn, hostname))
                    break

    return resolved


# ---------- Target health check -----------------------------------------------


def _check_target_health(
    kctl: "ReadOnlyKubectl",
    logger: logging.Logger,
    lb_arn: str,
    hostname: str,
    region: str,
    findings: list[Finding],
) -> None:
    """Check target health for all target groups of a load balancer."""
    # Get target groups
    tg_result = kctl.aws_cli(
        "elbv2", "describe-target-groups",
        "--load-balancer-arn", lb_arn,
        "--region", region,
        "--output", "json",
    )
    if tg_result.returncode != 0:
        findings.append(Finding(
            id="ALB-002",
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.UNKNOWN,
            summary=f"Could not retrieve target groups for LB '{hostname}'",
            evidence=(tg_result.stderr or "").strip()[:300],
            commands_run=kctl.drain_commands_log(),
        ))
        return

    try:
        tg_data = json.loads(tg_result.stdout or "{}")
    except json.JSONDecodeError:
        return

    target_groups = tg_data.get("TargetGroups", [])
    if not target_groups:
        findings.append(Finding(
            id="ALB-002",
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.UNKNOWN,
            summary=f"No target groups found for LB '{hostname}'",
            commands_run=kctl.drain_commands_log(),
        ))
        return

    total_healthy = 0
    total_unhealthy = 0
    unhealthy_details: list[str] = []

    for tg in target_groups:
        tg_arn = tg.get("TargetGroupArn", "")
        tg_name = tg.get("TargetGroupName", tg_arn[-30:])

        th_result = kctl.aws_cli(
            "elbv2", "describe-target-health",
            "--target-group-arn", tg_arn,
            "--region", region,
            "--output", "json",
        )
        if th_result.returncode != 0:
            continue

        try:
            th_data = json.loads(th_result.stdout or "{}")
        except json.JSONDecodeError:
            continue

        for desc in th_data.get("TargetHealthDescriptions", []):
            state = desc.get("TargetHealth", {}).get("State", "unknown")
            target_id = desc.get("Target", {}).get("Id", "?")
            if state == "healthy":
                total_healthy += 1
            else:
                total_unhealthy += 1
                reason = desc.get("TargetHealth", {}).get("Reason", "")
                unhealthy_details.append(f"{tg_name}/{target_id}: {state} ({reason})")

    if total_unhealthy > 0:
        severity = Severity.CRITICAL if total_unhealthy > total_healthy else Severity.WARN
        findings.append(Finding(
            id="ALB-002",
            component=COMPONENT,
            severity=severity,
            status=Status.DEGRADED if severity == Severity.WARN else Status.FAILING,
            summary=f"LB '{hostname}': {total_unhealthy} unhealthy target(s), {total_healthy} healthy",
            evidence="; ".join(unhealthy_details[:10]),
            recommendation="Investigate pods behind unhealthy targets — check readiness probes and pod health",
            commands_run=kctl.drain_commands_log(),
        ))
    else:
        findings.append(Finding(
            id="ALB-002",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary=f"LB '{hostname}': all {total_healthy} target(s) healthy across {len(target_groups)} target group(s)",
            commands_run=kctl.drain_commands_log(),
        ))


# ---------- CloudWatch metrics check ------------------------------------------


def _check_cloudwatch_metrics(
    kctl: "ReadOnlyKubectl",
    logger: logging.Logger,
    lb_arn: str,
    hostname: str,
    region: str,
    findings: list[Finding],
) -> None:
    """Check ALB/NLB CloudWatch metrics for errors and latency."""
    # Extract the LB identifier for CloudWatch dimension
    # ALB ARN format: arn:aws:elasticloadbalancing:region:account:loadbalancer/app/name/id
    lb_id_match = re.search(r"loadbalancer/(.+)$", lb_arn)
    if not lb_id_match:
        return
    lb_dimension = lb_id_match.group(1)

    now = datetime.now(timezone.utc)
    start_time = (now - timedelta(hours=1)).strftime("%Y-%m-%dT%H:%M:%S")
    end_time = now.strftime("%Y-%m-%dT%H:%M:%S")

    # 5xx error count
    _check_metric(
        kctl, logger, region, lb_dimension, hostname,
        metric_name="HTTPCode_Target_5XX_Count",
        stat="Sum",
        finding_id="ALB-003",
        start_time=start_time,
        end_time=end_time,
        warn_threshold=ERROR_5XX_WARN_THRESHOLD,
        critical_threshold=ERROR_5XX_CRITICAL_THRESHOLD,
        summary_template="LB '{hostname}': {value:.0f} target 5xx errors in the last hour",
        ok_summary=f"LB '{hostname}': no significant target 5xx errors in the last hour",
        findings=findings,
    )

    # p99 latency
    _check_metric(
        kctl, logger, region, lb_dimension, hostname,
        metric_name="TargetResponseTime",
        stat="p99",
        finding_id="ALB-004",
        start_time=start_time,
        end_time=end_time,
        warn_threshold=P99_LATENCY_WARN_SECONDS,
        critical_threshold=P99_LATENCY_CRITICAL_SECONDS,
        summary_template="LB '{hostname}': p99 target response time = {value:.2f}s in the last hour",
        ok_summary=f"LB '{hostname}': p99 target response time within acceptable range",
        findings=findings,
    )


def _check_metric(
    kctl: "ReadOnlyKubectl",
    logger: logging.Logger,
    region: str,
    lb_dimension: str,
    hostname: str,
    *,
    metric_name: str,
    stat: str,
    finding_id: str,
    start_time: str,
    end_time: str,
    warn_threshold: float,
    critical_threshold: float,
    summary_template: str,
    ok_summary: str,
    findings: list[Finding],
) -> None:
    """Query a single CloudWatch metric for ALB/NLB and evaluate against thresholds."""
    result = kctl.aws_cli(
        "cloudwatch", "get-metric-statistics",
        "--namespace", "AWS/ApplicationELB",
        "--metric-name", metric_name,
        "--dimensions", f"Name=LoadBalancer,Value={lb_dimension}",
        "--start-time", start_time,
        "--end-time", end_time,
        "--period", "3600",
        "--statistics", stat if stat != "p99" else "Average",
        "--region", region,
        "--output", "json",
        *( ["--extended-statistics", "p99"] if stat == "p99" else []),
    )

    if result.returncode != 0:
        logger.warning("CloudWatch query for %s/%s failed: %s", metric_name, hostname,
                        (result.stderr or "").strip()[:200])
        return

    try:
        data = json.loads(result.stdout or "{}")
    except json.JSONDecodeError:
        return

    datapoints = data.get("Datapoints", [])
    if not datapoints:
        findings.append(Finding(
            id=finding_id,
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary=ok_summary,
            evidence="No CloudWatch datapoints in the last hour",
            commands_run=kctl.drain_commands_log(),
        ))
        return

    # Take the latest datapoint
    latest = max(datapoints, key=lambda d: d.get("Timestamp", ""))
    if stat == "p99":
        value = latest.get("ExtendedStatistics", {}).get("p99", latest.get("Average", 0))
    else:
        value = latest.get(stat, 0)

    if value >= critical_threshold:
        severity = Severity.CRITICAL
        status = Status.FAILING
    elif value >= warn_threshold:
        severity = Severity.WARN
        status = Status.DEGRADED
    else:
        findings.append(Finding(
            id=finding_id,
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary=ok_summary,
            evidence=f"{metric_name}({stat})={value}",
            commands_run=kctl.drain_commands_log(),
        ))
        return

    findings.append(Finding(
        id=finding_id,
        component=COMPONENT,
        severity=severity,
        status=status,
        summary=summary_template.format(hostname=hostname, value=value),
        evidence=f"{metric_name}({stat})={value}, warn≥{warn_threshold}, critical≥{critical_threshold}",
        recommendation="Investigate backend pod health, ingress controller logs, and resource utilisation",
        commands_run=kctl.drain_commands_log(),
    ))
