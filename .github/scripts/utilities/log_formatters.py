"""Shared logging formatters used across sanity and Lambda scripts."""

from __future__ import annotations

import json
import logging


class JsonLogFormatter(logging.Formatter):
    """Simple JSON formatter for CloudWatch to expose level/message as fields."""

    def __init__(
        self,
        fmt: str | None = None,
        datefmt: str | None = None,
        run_id: str | None = None,
    ) -> None:
        super().__init__(fmt=fmt, datefmt=datefmt)

        self._default_run_id = run_id

    def set_default_run_id(self, run_id: str | None) -> None:
        """Update the default run ID to include in formatted JSON logs."""
        self._default_run_id = run_id

    def format(self, record: logging.LogRecord) -> str:
        run_id = getattr(record, "run_id", None) or getattr(record, "correlation_id", None) or self._default_run_id

        if self.datefmt is not None:
            payload = {
                "timestamp": self.formatTime(record, self.datefmt),
                "logger": record.name,
                "level": record.levelname,
                "message": record.getMessage(),
            }
            if run_id:
                payload["run_id"] = str(run_id)
            return json.dumps(payload, ensure_ascii=True)

        payload = {
            "logger": record.name,
            "level": record.levelname,
            "message": record.getMessage(),
        }
        if run_id:
            payload["run_id"] = str(run_id)
        return json.dumps(payload, ensure_ascii=True)
