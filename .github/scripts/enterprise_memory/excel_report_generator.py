#!/usr/bin/env python3
"""Excel / CSV report generator for the Simulated Kafka + Milvus Smoke Test.

Generates:
  - Per-section CSV files (run_summary, performance, exact_search, noisy_search,
    grouped_search, per_query_results, steps)
  - A single multi-sheet XLSX workbook combining all sections, with:
        * Frozen header rows, bold headers, auto-column-width
        * Auto-filters on every data sheet
        * Optional historical-comparison sheet (if previous summary.json found)
        * Optional latency-distribution bar chart

Requires:
  openpyxl >= 3.1   (pip install openpyxl)

Usage (standalone — for testing):
    python excel_report_generator.py --summary-json path/to/summary.json --output-dir ./out

Typical integration:
    Called from ``_write_reports()`` in simulated_kafka_milvus_smoke_test.py.
"""

from __future__ import annotations

import csv
import io
import json
import glob
import os
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

# ---------------------------------------------------------------------------
# Lazy openpyxl import – allow module to load even when openpyxl is absent
# ---------------------------------------------------------------------------
_HAS_OPENPYXL = False
try:
    import openpyxl  # noqa: F401
    _HAS_OPENPYXL = True
except ImportError:
    pass


# ============================================================================
# Public API
# ============================================================================

def generate_csv_artifacts(report_dict: dict, output_dir: Path) -> list[str]:
    """Write per-section CSV files and return the list of filenames created."""
    created: list[str] = []
    sections = _build_all_sections(report_dict)
    for filename, (headers, rows) in sections.items():
        _write_csv(output_dir / filename, headers, rows)
        created.append(filename)
    return created


def generate_xlsx_workbook(report_dict: dict,
                           output_dir: Path,
                           filename: str = "smoke_test_report.xlsx",
                           history_dir: Path | None = None) -> str | None:
    """Create the multi-sheet XLSX workbook.  Returns filename or None on error."""
    if not _HAS_OPENPYXL:
        print("  [!!] openpyxl not installed — skipping XLSX generation")
        return None

    from openpyxl import Workbook
    from openpyxl.styles import Font, Alignment, PatternFill, Border, Side
    from openpyxl.utils import get_column_letter

    wb = Workbook()
    # Remove the default sheet created by openpyxl
    wb.remove(wb.active)

    header_font = Font(bold=True, size=11)
    header_fill = PatternFill(start_color="4472C4", end_color="4472C4", fill_type="solid")
    header_font_white = Font(bold=True, size=11, color="FFFFFF")
    thin_border = Border(
        left=Side(style="thin"),
        right=Side(style="thin"),
        top=Side(style="thin"),
        bottom=Side(style="thin"),
    )
    pass_fill = PatternFill(start_color="C6EFCE", end_color="C6EFCE", fill_type="solid")
    warn_fill = PatternFill(start_color="FFEB9C", end_color="FFEB9C", fill_type="solid")
    fail_fill = PatternFill(start_color="FFC7CE", end_color="FFC7CE", fill_type="solid")

    def _status_fill(val: Any) -> PatternFill | None:
        s = str(val).upper()
        if s in ("PASS", "OK", "CLEANUP_OK"):
            return pass_fill
        if s == "WARNING":
            return warn_fill
        if s in ("FAIL", "CRITICAL", "CLEANUP_FAIL"):
            return fail_fill
        return None

    sections = _build_all_sections(report_dict)
    sheet_order = [
        "run_summary.csv",
        "performance.csv",
        "exact_search.csv",
        "noisy_search.csv",
        "grouped_search.csv",
        "per_query_results.csv",
        "steps.csv",
    ]

    nice_names = {
        "run_summary.csv": "Run Summary",
        "performance.csv": "Performance",
        "exact_search.csv": "Exact Search Quality",
        "noisy_search.csv": "Noisy Search Quality",
        "grouped_search.csv": "Grouped Search Quality",
        "per_query_results.csv": "Per-Query Results",
        "steps.csv": "Steps",
    }

    for csv_name in sheet_order:
        if csv_name not in sections:
            continue
        headers, rows = sections[csv_name]
        sheet_name = nice_names.get(csv_name, csv_name.replace(".csv", ""))
        ws = wb.create_sheet(title=sheet_name)

        # Write header row
        for col_idx, hdr in enumerate(headers, 1):
            cell = ws.cell(row=1, column=col_idx, value=hdr)
            cell.font = header_font_white
            cell.fill = header_fill
            cell.alignment = Alignment(horizontal="center", vertical="center")
            cell.border = thin_border

        # Write data rows
        for row_idx, row_data in enumerate(rows, 2):
            for col_idx, val in enumerate(row_data, 1):
                cell = ws.cell(row=row_idx, column=col_idx, value=_auto_type(val))
                cell.border = thin_border
                # Colour status columns
                hdr_lower = headers[col_idx - 1].lower()
                if hdr_lower in ("status", "overall_status", "cleanup_status"):
                    sf = _status_fill(val)
                    if sf:
                        cell.fill = sf

        # Freeze header row
        ws.freeze_panes = "A2"

        # Auto-filter
        if rows:
            last_col = get_column_letter(len(headers))
            ws.auto_filter.ref = f"A1:{last_col}{len(rows) + 1}"

        # Auto-width
        for col_idx, hdr in enumerate(headers, 1):
            max_len = len(str(hdr))
            for row_data in rows[:200]:  # sample first 200 rows
                if col_idx <= len(row_data):
                    max_len = max(max_len, len(str(row_data[col_idx - 1])))
            ws.column_dimensions[get_column_letter(col_idx)].width = min(max_len + 4, 55)

    # -----------------------------------------------------------------------
    # Historical comparison sheet
    # -----------------------------------------------------------------------
    prev = _find_previous_summary(report_dict, history_dir, output_dir)
    if prev:
        _add_comparison_sheet(wb, report_dict, prev, header_font_white,
                              header_fill, thin_border, pass_fill, warn_fill, fail_fill)

    # -----------------------------------------------------------------------
    # Latency chart (on Performance sheet)
    # -----------------------------------------------------------------------
    _add_latency_chart(wb, report_dict)

    # -----------------------------------------------------------------------
    # Save
    # -----------------------------------------------------------------------
    out_path = output_dir / filename
    out_path.parent.mkdir(parents=True, exist_ok=True)
    wb.save(str(out_path))
    return filename


# ============================================================================
# Section builders (shared by CSV + XLSX)
# ============================================================================

def _build_all_sections(d: dict) -> dict[str, tuple[list[str], list[list[Any]]]]:
    """Return {filename: (headers, rows)} for every reportable section."""
    sections: dict[str, tuple[list[str], list[list[Any]]]] = {}

    # 1. Run Summary (key-value pairs → 2-column table)
    sections["run_summary.csv"] = _build_run_summary(d)

    # 2. Performance
    sections["performance.csv"] = _build_performance(d)

    # 3. Exact Search Quality
    sections["exact_search.csv"] = _build_exact_search(d)

    # 4. Noisy Search Quality (only if enabled)
    if d.get("enable_noisy_search"):
        sections["noisy_search.csv"] = _build_noisy_search(d)

    # 5. Grouped Search Quality (only if enabled)
    if d.get("enable_grouped_search"):
        sections["grouped_search.csv"] = _build_grouped_search(d)

    # 6. Per-Query Results
    sections["per_query_results.csv"] = _build_per_query_results(d)

    # 7. Steps
    sections["steps.csv"] = _build_steps(d)

    return sections


# ---------- 1. Run Summary ----------
def _build_run_summary(d: dict) -> tuple[list[str], list[list[Any]]]:
    headers = ["Parameter", "Value"]
    agg = d.get("aggregate_search_metrics", {})
    perf = d.get("performance_metrics", {})
    resolved = d.get("resolved_preset_configuration", {})
    rows = [
        ["tool", d.get("tool", "")],
        ["version", d.get("version", "")],
        ["environment", d.get("environment", "")],
        ["region", d.get("region", "")],
        ["timestamp", d.get("timestamp", "")],
        ["overall_status", d.get("overall_status", "")],
        ["overall_reason", d.get("overall_reason", "")],
        ["cleanup_status", d.get("cleanup_status", "")],
        ["section", "Resolved preset configuration"],
        ["resolved.test_size", resolved.get("test_size", d.get("test_size", ""))],
        ["resolved.vector_dim", resolved.get("vector_dim", d.get("vector_dim", ""))],
        ["resolved.vector_count", resolved.get("vector_count", d.get("vector_count", ""))],
        ["resolved.query_count", resolved.get("query_count", d.get("query_count", ""))],
        ["resolved.search_top_k", resolved.get("search_top_k", d.get("search_top_k", ""))],
        ["resolved.source", resolved.get("source", "test_size_preset")],
        ["vector_mode", d.get("vector_mode", "")],
        ["vector_seed", d.get("vector_seed", "")],
        ["metric_type", d.get("metric_type", "")],
        ["inserted_count", d.get("inserted_count", "")],
        ["actual_entity_count", d.get("actual_entity_count", "")],
        ["enable_noisy_search", d.get("enable_noisy_search", False)],
        ["noise_level", d.get("noise_level", "")],
        ["enable_grouped_search", d.get("enable_grouped_search", False)],
        ["group_count", d.get("group_count", "")],
        ["group_names", ",".join(d.get("group_names", []))],
        ["grouped_query_count", d.get("grouped_query_count", "")],
        ["group_spread", d.get("group_spread", "")],
        ["top1_match_rate", agg.get("top1_match_rate", "")],
        ["topK_hit_rate", agg.get("topK_hit_rate", "")],
        ["avg_search_latency_ms", agg.get("avg_search_latency_ms", "")],
        ["p95_search_latency_ms", agg.get("p95_search_latency_ms", "")],
        ["insert_vectors_per_second", perf.get("insert_vectors_per_second", "")],
        ["total_test_duration_ms", perf.get("total_test_duration_ms", "")],
    ]
    return headers, rows


# ---------- 2. Performance ----------
def _build_performance(d: dict) -> tuple[list[str], list[list[Any]]]:
    headers = ["Operation", "Duration_ms"]
    perf = d.get("performance_metrics", {})
    rows = [
        ["collection_create", perf.get("collection_create_time_ms", "")],
        ["vector_generation", perf.get("vector_generation_time_ms", "")],
        ["insert", perf.get("insert_time_ms", "")],
        ["insert_vectors_per_second", perf.get("insert_vectors_per_second", "")],
        ["flush", perf.get("flush_time_ms", "")],
        ["load", perf.get("load_time_ms", "")],
        ["visibility_wait", perf.get("visibility_wait_time_ms", "")],
        ["total_search", perf.get("total_search_time_ms", "")],
        ["estimated_search_qps", perf.get("estimated_search_qps", "")],
        ["total_milvus_test", perf.get("total_milvus_test_time_ms", "")],
        ["total_test_duration", perf.get("total_test_duration_ms", "")],
    ]
    return headers, rows


# ---------- 3. Exact Search Quality ----------
def _build_exact_search(d: dict) -> tuple[list[str], list[list[Any]]]:
    headers = ["Metric", "Value"]
    agg = d.get("aggregate_search_metrics", {})
    rows = [
        ["query_count", agg.get("query_count", "")],
        ["successful_query_count", agg.get("successful_query_count", "")],
        ["failed_query_count", agg.get("failed_query_count", "")],
        ["zero_result_query_count", agg.get("zero_result_query_count", "")],
        ["top1_match_count", agg.get("top1_match_count", "")],
        ["top1_match_rate", agg.get("top1_match_rate", "")],
        ["topK_hit_count", agg.get("topK_hit_count", "")],
        ["topK_hit_rate", agg.get("topK_hit_rate", "")],
        ["average_expected_rank", agg.get("average_expected_rank", "")],
        ["min_search_latency_ms", agg.get("min_search_latency_ms", "")],
        ["avg_search_latency_ms", agg.get("avg_search_latency_ms", "")],
        ["p50_search_latency_ms", agg.get("p50_search_latency_ms", "")],
        ["p95_search_latency_ms", agg.get("p95_search_latency_ms", "")],
        ["p99_search_latency_ms", agg.get("p99_search_latency_ms", "")],
        ["max_search_latency_ms", agg.get("max_search_latency_ms", "")],
    ]
    return headers, rows


# ---------- 4. Noisy Search Quality ----------
def _build_noisy_search(d: dict) -> tuple[list[str], list[list[Any]]]:
    headers = ["Metric", "Value"]
    n = d.get("noisy_aggregate_search_metrics", {})
    rows = [
        ["noise_level", d.get("noise_level", "")],
        ["noisy_query_count", n.get("noisy_query_count", "")],
        ["noisy_top1_match_rate", n.get("noisy_top1_match_rate", "")],
        ["noisy_topK_hit_rate", n.get("noisy_topK_hit_rate", "")],
        ["noisy_average_expected_rank", n.get("noisy_average_expected_rank", "")],
        ["noisy_avg_search_latency_ms", n.get("noisy_avg_search_latency_ms", "")],
        ["noisy_p95_search_latency_ms", n.get("noisy_p95_search_latency_ms", "")],
        ["noisy_zero_result_query_count", n.get("noisy_zero_result_query_count", "")],
    ]
    return headers, rows


# ---------- 5. Grouped Search Quality ----------
def _build_grouped_search(d: dict) -> tuple[list[str], list[list[Any]]]:
    headers = ["Metric", "Value"]
    g = d.get("grouped_aggregate_search_metrics", {})
    rows = [
        ["group_count", d.get("group_count", "")],
        ["group_names", ",".join(d.get("group_names", []))],
        ["grouped_query_count", g.get("grouped_query_count", "")],
        ["same_group_top1_rate", g.get("same_group_top1_rate", "")],
        ["avg_same_group_ratio_topK", g.get("avg_same_group_ratio_topK", "")],
        ["self_topK_hit_rate", g.get("self_topK_hit_rate", "")],
        ["grouped_avg_search_latency_ms", g.get("grouped_avg_search_latency_ms", "")],
        ["grouped_p95_search_latency_ms", g.get("grouped_p95_search_latency_ms", "")],
        ["grouped_zero_result_query_count", g.get("grouped_zero_result_query_count", "")],
    ]
    return headers, rows


# ---------- 6. Per-Query Results ----------
def _build_per_query_results(d: dict) -> tuple[list[str], list[list[Any]]]:
    headers = [
        "query_record_index", "expected_id", "top1_id", "top1_score",
        "top1_match", "expected_found_in_top_k", "expected_rank",
        "result_count", "search_latency_ms",
    ]
    steps_data = d.get("steps", [])
    # Pull from the dedicated search-quality results list in summary.json
    # (stored under a fake "search_quality_results" key if we add it,
    #  but it is NOT in to_dict(); we'll read from the separate artifact)
    # For XLSX we receive the full report_dict which may not include per-query.
    # The caller is expected to enrich report_dict with "per_query_results" before
    # calling this, or we return empty.
    per_query = d.get("_per_query_results", [])
    rows = []
    for r in per_query:
        rows.append([
            r.get("query_record_index", ""),
            r.get("expected_id", ""),
            r.get("top1_id", ""),
            r.get("top1_score", ""),
            r.get("top1_match", ""),
            r.get("expected_found_in_top_k", ""),
            r.get("expected_rank", ""),
            r.get("result_count", ""),
            r.get("search_latency_ms", ""),
        ])
    return headers, rows


# ---------- 7. Steps ----------
def _build_steps(d: dict) -> tuple[list[str], list[list[Any]]]:
    headers = ["#", "Step", "Status", "Message", "Details"]
    rows = []
    for i, s in enumerate(d.get("steps", []), 1):
        rows.append([
            i,
            s.get("name", ""),
            s.get("status", ""),
            s.get("message", ""),
            s.get("details", ""),
        ])
    return headers, rows


# ============================================================================
# Historical comparison
# ============================================================================

def _find_previous_summary(current: dict,
                           history_dir: Path | None,
                           output_dir: Path) -> dict | None:
    """Scan for the most-recent prior summary.json in the same env's report tree."""
    env = current.get("environment", "")
    current_ts = current.get("timestamp", "")

    # Look in an explicit history directory first, then one level above output_dir
    search_roots: list[Path] = []
    if history_dir and history_dir.is_dir():
        search_roots.append(history_dir)
    # Standard layout: reports/em_kafka_milvus_validation/<env>/<ts>/simulated-kafka-milvus/
    # Go up to the env-level directory
    parent = output_dir
    for _ in range(3):
        parent = parent.parent
        if parent.name == env or parent.name == "em_kafka_milvus_validation":
            search_roots.append(parent)
            break

    candidates: list[tuple[str, Path]] = []
    for root in search_roots:
        for p in root.rglob("summary.json"):
            try:
                data = json.loads(p.read_text(encoding="utf-8"))
                ts = data.get("timestamp", "")
                if ts and ts != current_ts:
                    candidates.append((ts, p))
            except Exception:
                continue

    if not candidates:
        return None

    # Pick the most recent (lexicographic sort on timestamp string works for YYYYMMDDHHMMSS)
    candidates.sort(key=lambda x: x[0], reverse=True)
    try:
        return json.loads(candidates[0][1].read_text(encoding="utf-8"))
    except Exception:
        return None


def _add_comparison_sheet(wb: "openpyxl.Workbook",
                          current: dict, previous: dict,
                          header_font: Any, header_fill: Any,
                          thin_border: Any,
                          pass_fill: Any, warn_fill: Any, fail_fill: Any) -> None:
    """Add a 'Comparison' sheet showing current vs previous run."""
    from openpyxl.styles import Font, Alignment
    from openpyxl.utils import get_column_letter

    ws = wb.create_sheet(title="Comparison")

    headers = ["Metric", "Previous", "Current", "Delta", "Trend"]
    for col, hdr in enumerate(headers, 1):
        cell = ws.cell(row=1, column=col, value=hdr)
        cell.font = header_font
        cell.fill = header_fill
        cell.alignment = Alignment(horizontal="center", vertical="center")
        cell.border = thin_border

    # Metrics to compare
    c_agg = current.get("aggregate_search_metrics", {})
    p_agg = previous.get("aggregate_search_metrics", {})
    c_perf = current.get("performance_metrics", {})
    p_perf = previous.get("performance_metrics", {})
    c_noisy = current.get("noisy_aggregate_search_metrics", {})
    p_noisy = previous.get("noisy_aggregate_search_metrics", {})
    c_grp = current.get("grouped_aggregate_search_metrics", {})
    p_grp = previous.get("grouped_aggregate_search_metrics", {})

    def _metric_rows(label_prefix: str, cur_d: dict, prev_d: dict,
                     keys: list[str], higher_is_better: dict[str, bool]) -> list[list[Any]]:
        rows = []
        for k in keys:
            c_val = cur_d.get(k)
            p_val = prev_d.get(k)
            if c_val is None and p_val is None:
                continue
            try:
                c_num = float(c_val) if c_val is not None else None
                p_num = float(p_val) if p_val is not None else None
            except (TypeError, ValueError):
                c_num = p_num = None

            delta = ""
            trend = ""
            if c_num is not None and p_num is not None:
                d = c_num - p_num
                delta = round(d, 4)
                hib = higher_is_better.get(k, True)
                if abs(d) < 1e-9:
                    trend = "="
                elif (d > 0 and hib) or (d < 0 and not hib):
                    trend = "BETTER"
                else:
                    trend = "WORSE"

            display = f"{label_prefix}{k}" if label_prefix else k
            rows.append([display, p_val, c_val, delta, trend])
        return rows

    # Higher-is-better maps
    quality_hib = {
        "top1_match_rate": True, "topK_hit_rate": True,
        "top1_match_count": True, "topK_hit_count": True,
        "successful_query_count": True,
        "failed_query_count": False, "zero_result_query_count": False,
        "average_expected_rank": False,
        "min_search_latency_ms": False, "avg_search_latency_ms": False,
        "p50_search_latency_ms": False, "p95_search_latency_ms": False,
        "p99_search_latency_ms": False, "max_search_latency_ms": False,
    }
    perf_hib = {
        "insert_vectors_per_second": True, "estimated_search_qps": True,
        "collection_create_time_ms": False, "insert_time_ms": False,
        "flush_time_ms": False, "load_time_ms": False,
        "visibility_wait_time_ms": False, "total_search_time_ms": False,
        "total_milvus_test_time_ms": False, "total_test_duration_ms": False,
    }
    noisy_hib = {
        "noisy_top1_match_rate": True, "noisy_topK_hit_rate": True,
        "noisy_avg_search_latency_ms": False, "noisy_p95_search_latency_ms": False,
        "noisy_zero_result_query_count": False,
    }
    grouped_hib = {
        "same_group_top1_rate": True, "avg_same_group_ratio_topK": True,
        "self_topK_hit_rate": True,
        "grouped_avg_search_latency_ms": False,
        "grouped_p95_search_latency_ms": False,
        "grouped_zero_result_query_count": False,
    }

    all_rows: list[list[Any]] = []
    all_rows.append(["--- Search Quality ---", "", "", "", ""])
    all_rows.extend(_metric_rows("", c_agg, p_agg, list(quality_hib.keys()), quality_hib))
    all_rows.append(["--- Performance ---", "", "", "", ""])
    all_rows.extend(_metric_rows("", c_perf, p_perf, list(perf_hib.keys()), perf_hib))
    if current.get("enable_noisy_search") or previous.get("enable_noisy_search"):
        all_rows.append(["--- Noisy Search ---", "", "", "", ""])
        all_rows.extend(_metric_rows("", c_noisy, p_noisy, list(noisy_hib.keys()), noisy_hib))
    if current.get("enable_grouped_search") or previous.get("enable_grouped_search"):
        all_rows.append(["--- Grouped Search ---", "", "", "", ""])
        all_rows.extend(_metric_rows("", c_grp, p_grp, list(grouped_hib.keys()), grouped_hib))

    # Previous run metadata row
    all_rows.append(["", "", "", "", ""])
    all_rows.append(["previous_timestamp", previous.get("timestamp", ""),
                     current.get("timestamp", ""), "", ""])
    all_rows.append(["previous_overall_status", previous.get("overall_status", ""),
                     current.get("overall_status", ""), "", ""])

    better_font = Font(color="006100")
    worse_font = Font(color="9C0006")

    for row_idx, row_data in enumerate(all_rows, 2):
        for col_idx, val in enumerate(row_data, 1):
            cell = ws.cell(row=row_idx, column=col_idx, value=_auto_type(val))
            cell.border = thin_border
            if col_idx == 5:  # Trend column
                sv = str(val)
                if sv == "BETTER":
                    cell.font = better_font; cell.fill = pass_fill
                elif sv == "WORSE":
                    cell.font = worse_font; cell.fill = fail_fill

    ws.freeze_panes = "A2"
    for col_idx in range(1, len(headers) + 1):
        max_len = len(headers[col_idx - 1])
        for r in all_rows[:200]:
            if col_idx <= len(r):
                max_len = max(max_len, len(str(r[col_idx - 1])))
        ws.column_dimensions[get_column_letter(col_idx)].width = min(max_len + 4, 55)


# ============================================================================
# Latency Chart
# ============================================================================

def _add_latency_chart(wb: "openpyxl.Workbook", d: dict) -> None:
    """Add a bar chart of latency percentiles to the Performance sheet."""
    if not _HAS_OPENPYXL:
        return
    from openpyxl.chart import BarChart, Reference

    agg = d.get("aggregate_search_metrics", {})
    vals = [
        ("min", agg.get("min_search_latency_ms", 0)),
        ("p50", agg.get("p50_search_latency_ms", 0)),
        ("p95", agg.get("p95_search_latency_ms", 0)),
        ("p99", agg.get("p99_search_latency_ms", 0)),
        ("max", agg.get("max_search_latency_ms", 0)),
    ]

    if not any(v for _, v in vals):
        return

    # Find or create a sheet for the chart data
    ws_name = "Performance"
    if ws_name not in wb.sheetnames:
        return
    ws = wb[ws_name]

    # Write chart data in columns off to the right (columns F-G)
    chart_start_col = 5
    ws.cell(row=1, column=chart_start_col, value="Percentile")
    ws.cell(row=1, column=chart_start_col + 1, value="Latency (ms)")
    for i, (label, val) in enumerate(vals, 2):
        ws.cell(row=i, column=chart_start_col, value=label)
        ws.cell(row=i, column=chart_start_col + 1, value=_auto_type(val))

    chart = BarChart()
    chart.type = "col"
    chart.title = "Search Latency Distribution"
    chart.y_axis.title = "Latency (ms)"
    chart.x_axis.title = "Percentile"
    chart.style = 10

    cats = Reference(ws, min_col=chart_start_col, min_row=2, max_row=1 + len(vals))
    data = Reference(ws, min_col=chart_start_col + 1, min_row=1, max_row=1 + len(vals))
    chart.add_data(data, titles_from_data=True)
    chart.set_categories(cats)
    chart.shape = 4
    chart.width = 18
    chart.height = 10

    ws.add_chart(chart, "H2")


# ============================================================================
# Helpers
# ============================================================================

def _auto_type(val: Any) -> Any:
    """Try to return int/float rather than string for numeric values."""
    if isinstance(val, (int, float, bool)):
        return val
    if isinstance(val, str):
        if val == "":
            return val
        # Don't convert booleans stored as strings
        if val.lower() in ("true", "false"):
            return val.lower() == "true"
        try:
            return int(val)
        except ValueError:
            pass
        try:
            return float(val)
        except ValueError:
            pass
    return val


def _write_csv(path: Path, headers: list[str], rows: list[list[Any]]) -> None:
    """Write a CSV file with the given headers and rows."""
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f)
        writer.writerow(headers)
        writer.writerows(rows)


# ============================================================================
# CLI entry-point (standalone testing)
# ============================================================================

def _cli_main() -> None:
    import argparse
    p = argparse.ArgumentParser(description="Generate Excel/CSV reports from summary.json")
    p.add_argument("--summary-json", required=True, help="Path to summary.json")
    p.add_argument("--output-dir", required=True, help="Directory for output files")
    p.add_argument("--history-dir", default=None, help="Directory to scan for prior runs")
    p.add_argument("--per-query-json", default=None,
                   help="Path to milvus_search_quality_results.json")
    args = p.parse_args()

    data = json.loads(Path(args.summary_json).read_text(encoding="utf-8"))
    out = Path(args.output_dir)

    if args.per_query_json:
        pq = json.loads(Path(args.per_query_json).read_text(encoding="utf-8"))
        data["_per_query_results"] = pq

    csvs = generate_csv_artifacts(data, out)
    print(f"CSV files: {csvs}")

    xlsx = generate_xlsx_workbook(
        data, out,
        history_dir=Path(args.history_dir) if args.history_dir else None,
    )
    print(f"XLSX: {xlsx}")


if __name__ == "__main__":
    _cli_main()
