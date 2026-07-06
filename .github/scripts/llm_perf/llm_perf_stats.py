"""LLM performance statistics collector for LiteLLM performance runs."""

import csv
import json
import logging
from datetime import datetime, timezone
from pathlib import Path
from statistics import mean
from typing import Any


class LlmPerfStats:
    """Collect and report token/performance statistics for LLM test runs."""

    ENTRY_KEYS: tuple[str, ...] = (
        "run_counter",
        "captured_at_utc",
        "model_name",
        "prompt_name",
        "input_chars",
        "response_chars",
        "max_tokens",
        "latency_ms",
        "completion_tokens",
        "throughput_out_tps",
        "prompt_tokens",
        "total_tokens",
        "reasoning_tokens",
        "text_tokens",
        "cached_tokens",
        "cache_creation_tokens",
        "validation",
    )

    @staticmethod
    def _captured_at_utc_iso8601() -> str:
        """Return current UTC timestamp in ISO 8601 format with 'Z' suffix."""
        return datetime.now(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")

    def __init__(self, logger: logging.Logger | None = None, series_size: int = 3) -> None:
        self.entries: list[dict[str, int | float | str]] = []
        self.raw_entries: list[dict[str, Any]] = []
        self._logger = logger if logger is not None else logging.getLogger(__name__)
        self._series_size: int = max(1, series_size)
        self._current_hour: int = -1
        self._series: int = 1
        self._test_in_series: int = 0

    def add_entry(
        self,
        model_name: str,
        prompt_name: str,
        input_text: str,
        response_text: str,
        max_tokens: int,
        latency_ms: int,
        data: dict[str, Any],
        validation: str = "-",
    ) -> dict[str, int | float | str]:
        """Add one measurement entry using a LiteLLM/OpenAI-compatible response payload."""
        captured_at_utc: str = self._captured_at_utc_iso8601()
        current_hour: int = datetime.now(timezone.utc).hour

        # Reset series and test counters when the hour changes
        if current_hour != self._current_hour:
            self._current_hour = current_hour
            self._series = 1
            self._test_in_series = 0

        self._test_in_series += 1
        # Start a new series after series_size tests
        if self._test_in_series > self._series_size:
            self._series += 1
            self._test_in_series = 1

        run_counter: str = f"{self._current_hour:02d}-{self._series:02d}-{self._test_in_series:02d}"

        usage: dict[str, Any] = data.get("usage", {}) if isinstance(data, dict) else {}
        completion_tokens_details: dict[str, Any] = usage.get("completion_tokens_details", {}) if isinstance(usage, dict) else {}
        prompt_tokens_details: dict[str, Any] = usage.get("prompt_tokens_details", {}) if isinstance(usage, dict) else {}
        latency_ms_int: int = self._to_int(latency_ms)
        completion_tokens: int = self._to_int(usage.get("completion_tokens"))
        throughput_out_tps: float = self._throughput_tokens_per_second(completion_tokens, latency_ms_int)

        entry: dict[str, int | float | str] = {
            "run_counter": run_counter,
            "captured_at_utc": captured_at_utc,
            "model_name": model_name,
            "prompt_name": prompt_name,
            "input_chars": len(input_text),
            "response_chars": len(response_text),
            "max_tokens": self._to_int(max_tokens),
            "latency_ms": latency_ms_int,
            "completion_tokens": completion_tokens,
            "throughput_out_tps": throughput_out_tps,
            "prompt_tokens": self._to_int(usage.get("prompt_tokens")),
            "total_tokens": self._to_int(usage.get("total_tokens")),
            "reasoning_tokens": self._to_int(completion_tokens_details.get("reasoning_tokens")),
            "text_tokens": self._to_int(completion_tokens_details.get("text_tokens")),
            "cached_tokens": self._to_int(prompt_tokens_details.get("cached_tokens")),
            "cache_creation_tokens": self._to_int(prompt_tokens_details.get("cache_creation_tokens")),
            "validation": validation,
        }

        self.entries.append(entry)

        raw_entry: dict[str, Any] = {
            "run_counter": run_counter,
            "captured_at_utc": captured_at_utc,
            "model_name": model_name,
            "prompt_name": prompt_name,
            "input_text": input_text,
            "response_text": response_text,
            "max_tokens": self._to_int(max_tokens),
            "latency_ms": latency_ms_int,
            "completion_tokens": completion_tokens,
            "throughput_out_tps": throughput_out_tps,
            "prompt_tokens": self._to_int(usage.get("prompt_tokens")),
            "total_tokens": self._to_int(usage.get("total_tokens")),
            "reasoning_tokens": self._to_int(completion_tokens_details.get("reasoning_tokens")),
            "text_tokens": self._to_int(completion_tokens_details.get("text_tokens")),
            "cached_tokens": self._to_int(prompt_tokens_details.get("cached_tokens")),
            "cache_creation_tokens": self._to_int(prompt_tokens_details.get("cache_creation_tokens")),
            "validation": validation,
            "response_payload": data,
        }
        self.raw_entries.append(raw_entry)

        self._logger.debug("Recorded LLM perf stats entry: %s", entry)
        return entry

    def print_summary(self) -> None:
        """Print all entries and aggregated totals/averages to logger."""
        if not self.entries:
            self._logger.info("No LLM perf stats entries recorded.")
            return

        self._logger.info("==================== LLM PERF STATS SUMMARY ====================")
        for entry in self.entries:
            self._logger.info(
                "run=%s model=%s prompt_name=%s input_chars=%s response_chars=%s max_tokens=%s latency_ms=%s prompt=%s completion=%s out_tps=%.2f total=%s reasoning=%s text=%s cached=%s cache_create=%s",
                entry["run_counter"],
                entry["model_name"],
                entry["prompt_name"],
                entry["input_chars"],
                entry["response_chars"],
                entry["max_tokens"],
                entry["latency_ms"],
                entry["prompt_tokens"],
                entry["completion_tokens"],
                self._to_float(entry.get("throughput_out_tps")),
                entry["total_tokens"],
                entry["reasoning_tokens"],
                entry["text_tokens"],
                entry["cached_tokens"],
                entry["cache_creation_tokens"],
            )

        totals = self._calculate_totals()
        weighted_throughput_out_tps = self._throughput_tokens_per_second(
            totals["completion_tokens"],
            totals["latency_ms"],
        )
        self._logger.info(
            "totals: runs=%d input_chars=%d response_chars=%d latency_ms=%d prompt=%d completion=%d weighted_out_tps=%.2f total=%d reasoning=%d text=%d cached=%d cache_create=%d",
            len(self.entries),
            totals["input_chars"],
            totals["response_chars"],
            totals["latency_ms"],
            totals["prompt_tokens"],
            totals["completion_tokens"],
            weighted_throughput_out_tps,
            totals["total_tokens"],
            totals["reasoning_tokens"],
            totals["text_tokens"],
            totals["cached_tokens"],
            totals["cache_creation_tokens"],
        )

        self._logger.info(
            "averages_per_run: input_chars=%.2f response_chars=%.2f latency_ms=%.2f prompt=%.2f completion=%.2f out_tps=%.2f total=%.2f reasoning=%.2f text=%.2f cached=%.2f cache_create=%.2f",
            mean(self._int_column("input_chars")),
            mean(self._int_column("response_chars")),
            mean(self._int_column("latency_ms")),
            mean(self._int_column("prompt_tokens")),
            mean(self._int_column("completion_tokens")),
            mean(self._float_column("throughput_out_tps")),
            mean(self._int_column("total_tokens")),
            mean(self._int_column("reasoning_tokens")),
            mean(self._int_column("text_tokens")),
            mean(self._int_column("cached_tokens")),
            mean(self._int_column("cache_creation_tokens")),
        )

        self._logger.info("throughput_by_model (weighted_out_tps):")
        for model_name in sorted({str(entry.get("model_name", "")) for entry in self.entries}):
            if not model_name:
                continue
            model_completion_tokens = sum(
                self._to_int(entry.get("completion_tokens"))
                for entry in self.entries
                if str(entry.get("model_name", "")) == model_name
            )
            model_latency_ms = sum(
                self._to_int(entry.get("latency_ms"))
                for entry in self.entries
                if str(entry.get("model_name", "")) == model_name
            )
            model_weighted_out_tps = self._throughput_tokens_per_second(
                model_completion_tokens,
                model_latency_ms,
            )
            self._logger.info(
                "  model=%s latency_ms=%d completion_tokens=%d weighted_out_tps=%.2f",
                model_name,
                model_latency_ms,
                model_completion_tokens,
                model_weighted_out_tps,
            )
        self._logger.info("================================================================")

    def export_summary_csv(self, csv_path: str | Path) -> Path:
        """Export all recorded entries to a CSV file and return the output path."""
        output_path = Path(csv_path)
        output_path.parent.mkdir(parents=True, exist_ok=True)

        with output_path.open("w", newline="", encoding="utf-8") as csv_file:
            writer = csv.DictWriter(csv_file, fieldnames=list(self.ENTRY_KEYS))
            writer.writeheader()
            for entry in self.entries:
                writer.writerow(entry)

        self._logger.info("Exported %d LLM perf stats entries to CSV: %s", len(self.entries), output_path)
        return output_path

    def export_raw_responses_jsonl(self, jsonl_path: str | Path) -> Path:
        """Export raw prompt/response entries as JSONL and return output path.

        One JSON object is written per line to support streaming and downstream
        processing without loading the entire file into memory.
        """
        output_path = Path(jsonl_path)
        output_path.parent.mkdir(parents=True, exist_ok=True)

        with output_path.open("w", encoding="utf-8", newline="\n") as jsonl_file:
            for raw_entry in self.raw_entries:
                jsonl_file.write(json.dumps(raw_entry, ensure_ascii=False))
                jsonl_file.write("\n")

        self._logger.info("Exported %d raw LLM response entries to JSONL: %s", len(self.raw_entries), output_path)
        return output_path

    def _int_column(self, key: str) -> list[int]:
        return [self._to_int(entry.get(key)) for entry in self.entries]

    def _float_column(self, key: str) -> list[float]:
        return [self._to_float(entry.get(key)) for entry in self.entries]

    def _calculate_totals(self) -> dict[str, int]:
        return {
            "input_chars": sum(self._int_column("input_chars")),
            "response_chars": sum(self._int_column("response_chars")),
            "latency_ms": sum(self._int_column("latency_ms")),
            "prompt_tokens": sum(self._int_column("prompt_tokens")),
            "completion_tokens": sum(self._int_column("completion_tokens")),
            "total_tokens": sum(self._int_column("total_tokens")),
            "reasoning_tokens": sum(self._int_column("reasoning_tokens")),
            "text_tokens": sum(self._int_column("text_tokens")),
            "cached_tokens": sum(self._int_column("cached_tokens")),
            "cache_creation_tokens": sum(self._int_column("cache_creation_tokens")),
        }

    @staticmethod
    def _to_int(value: Any) -> int:
        try:
            return int(value)
        except (TypeError, ValueError):
            return 0

    @staticmethod
    def _to_float(value: Any) -> float:
        try:
            return float(value)
        except (TypeError, ValueError):
            return 0.0

    @staticmethod
    def _throughput_tokens_per_second(completion_tokens: int, latency_ms: int) -> float:
        if latency_ms <= 0:
            return 0.0
        return (completion_tokens * 1000.0) / latency_ms

