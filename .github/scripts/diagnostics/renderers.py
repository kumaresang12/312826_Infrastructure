"""Output renderers for diagnostics findings.

Provides:
  - ConsoleRenderer  — coloured human-readable summary for CI logs
  - JsonRenderer     — machine-readable JSON output (file or stdout)
"""

from __future__ import annotations

import json
import logging
import sys
from pathlib import Path
from typing import TextIO

from diagnostics.models import DiagnosticsReport, Finding, Severity, Status


# --- ANSI helpers (degrade gracefully when piped) -----------------------------

_RESET = "\033[0m"
_BOLD = "\033[1m"
_RED = "\033[91m"
_YELLOW = "\033[93m"
_GREEN = "\033[92m"
_CYAN = "\033[96m"
_DIM = "\033[2m"


def _supports_colour() -> bool:
    return hasattr(sys.stdout, "isatty") and sys.stdout.isatty()


def _c(code: str, text: str) -> str:
    if _supports_colour():
        return f"{code}{text}{_RESET}"
    return text


def _severity_tag(sev: Severity) -> str:
    tags = {
        Severity.CRITICAL: _c(_RED + _BOLD, "[CRITICAL]"),
        Severity.WARN: _c(_YELLOW, "[WARN]    "),
        Severity.INFO: _c(_GREEN, "[INFO]    "),
    }
    return tags.get(sev, sev.value)


def _status_tag(status: Status) -> str:
    tags = {
        Status.OK: _c(_GREEN, "OK"),
        Status.DEGRADED: _c(_YELLOW, "DEGRADED"),
        Status.FAILING: _c(_RED, "FAILING"),
        Status.UNKNOWN: _c(_DIM, "UNKNOWN"),
    }
    return tags.get(status, status.value)


# --- Console renderer --------------------------------------------------------


class ConsoleRenderer:
    """Print a human-readable diagnostics summary to the console."""

    def __init__(self, logger: logging.Logger | None = None) -> None:
        self._logger = logger or logging.getLogger("diagnostics.console")

    def render(self, report: DiagnosticsReport, stream: TextIO | None = None) -> None:
        out = stream or sys.stdout
        self._header(report, out)
        self._findings(report, out)
        self._footer(report, out)

    def _header(self, report: DiagnosticsReport, out: TextIO) -> None:
        out.write("\n")
        out.write(_c(_BOLD, "=" * 72) + "\n")
        out.write(_c(_BOLD + _CYAN, "  EKS Runtime Diagnostics Report") + "\n")
        out.write(_c(_DIM, f"  Environment: {report.environment}  |  Region: {report.region}") + "\n")
        out.write(_c(_DIM, f"  Namespaces:  {', '.join(report.namespaces)}") + "\n")
        out.write(_c(_DIM, f"  Timestamp:   {report.timestamp}") + "\n")
        out.write(_c(_BOLD, "=" * 72) + "\n\n")

    def _findings(self, report: DiagnosticsReport, out: TextIO) -> None:
        if not report.findings:
            out.write(_c(_GREEN, "  No findings — all checks passed.") + "\n")
            return

        # Sort: critical first, then warn, then info
        priority = {Severity.CRITICAL: 0, Severity.WARN: 1, Severity.INFO: 2}
        sorted_findings = sorted(report.findings, key=lambda f: priority.get(f.severity, 9))

        current_component: str | None = None
        for f in sorted_findings:
            if f.component != current_component:
                current_component = f.component
                out.write(_c(_BOLD, f"  --- {current_component.upper()} ---") + "\n")

            tag = _severity_tag(f.severity)
            status = _status_tag(f.status)
            out.write(f"  {tag}  [{f.id}] {status}  {f.summary}\n")

            if f.evidence:
                out.write(_c(_DIM, f"             Evidence: {f.evidence}") + "\n")
            if f.recommendation:
                out.write(_c(_DIM, f"             Recommendation: {f.recommendation}") + "\n")
            if f.runbook_ref:
                out.write(_c(_DIM, f"             Runbook: {f.runbook_ref}") + "\n")

        out.write("\n")

    def _footer(self, report: DiagnosticsReport, out: TextIO) -> None:
        total = len(report.findings)
        crit = report.critical_count()
        warn = report.warn_count()
        info = report.info_count()
        ec = report.exit_code()

        line = f"  Total: {total}  |  Critical: {crit}  |  Warn: {warn}  |  Info: {info}  |  Exit code: {ec}"
        colour = _RED + _BOLD if crit else (_YELLOW if warn else _GREEN)
        out.write(_c(_BOLD, "-" * 72) + "\n")
        out.write(_c(colour, line) + "\n")
        out.write(_c(_BOLD, "-" * 72) + "\n\n")


# --- JSON renderer ------------------------------------------------------------


class JsonRenderer:
    """Serialise the report to JSON (file or stdout)."""

    def render(self, report: DiagnosticsReport, path: str | Path | None = None) -> str:
        payload = json.dumps(report.to_dict(), indent=2, ensure_ascii=False)
        if path:
            Path(path).parent.mkdir(parents=True, exist_ok=True)
            Path(path).write_text(payload, encoding="utf-8")
        return payload
