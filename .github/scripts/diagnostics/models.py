"""Data models for EKS runtime diagnostics findings.

Each check produces one or more Finding objects. A DiagnosticsReport
aggregates all findings and derives the overall exit code.
"""

from __future__ import annotations

import datetime
from dataclasses import dataclass, field, asdict
from enum import Enum
from typing import Any


class Severity(Enum):
    """Finding severity levels — drives exit-code policy."""

    INFO = "info"
    WARN = "warn"
    CRITICAL = "critical"


class Status(Enum):
    """Outcome of a single diagnostic check."""

    OK = "ok"
    DEGRADED = "degraded"
    FAILING = "failing"
    UNKNOWN = "unknown"


@dataclass
class Finding:
    """Single diagnostic finding produced by a check function."""

    id: str
    component: str
    severity: Severity
    status: Status
    summary: str
    evidence: str = ""
    recommendation: str = ""
    runbook_ref: str = ""
    commands_run: list[str] = field(default_factory=list)

    def to_dict(self) -> dict[str, Any]:
        """Serialise for JSON output."""
        data = asdict(self)
        data["severity"] = self.severity.value
        data["status"] = self.status.value
        return data


@dataclass
class DiagnosticsReport:
    """Aggregated report for one diagnostics run."""

    environment: str
    region: str
    namespaces: list[str]
    timestamp: str = field(default_factory=lambda: datetime.datetime.now(datetime.timezone.utc).isoformat())
    findings: list[Finding] = field(default_factory=list)

    # ---- exit-code policy ----------------------------------------------------

    def exit_code(self) -> int:
        """0 = info/warn only, 1 = at least one critical, 2 reserved for script errors."""
        if any(f.severity == Severity.CRITICAL for f in self.findings):
            return 1
        return 0

    # ---- convenience ---------------------------------------------------------

    def add(self, finding: Finding) -> None:
        self.findings.append(finding)

    def critical_count(self) -> int:
        return sum(1 for f in self.findings if f.severity == Severity.CRITICAL)

    def warn_count(self) -> int:
        return sum(1 for f in self.findings if f.severity == Severity.WARN)

    def info_count(self) -> int:
        return sum(1 for f in self.findings if f.severity == Severity.INFO)

    def to_dict(self) -> dict[str, Any]:
        return {
            "metadata": {
                "environment": self.environment,
                "region": self.region,
                "namespaces": self.namespaces,
                "timestamp": self.timestamp,
            },
            "summary": {
                "total": len(self.findings),
                "critical": self.critical_count(),
                "warn": self.warn_count(),
                "info": self.info_count(),
                "exit_code": self.exit_code(),
            },
            "findings": [f.to_dict() for f in self.findings],
        }
