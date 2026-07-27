"""Workflow semantics tests for ECR warning handling.

These tests validate the GitHub Actions YAML wiring that maps ECR sanity
exit code 2 to a non-blocking warning signal while preserving warning
visibility in summaries.

Run with:
  python -m pytest .github/scripts/diagnostics/tests/test_workflow_warning_semantics.py -v
"""

from __future__ import annotations

from pathlib import Path


WORKFLOW_PATH = Path(__file__).resolve().parents[3] / "workflows" / "all_aws_check_availability.yml"


def _workflow_text() -> str:
    return WORKFLOW_PATH.read_text(encoding="utf-8")


def _slice_between(text: str, start_marker: str, end_marker: str) -> str:
    start = text.find(start_marker)
    assert start != -1, f"Missing marker: {start_marker}"
    end = text.find(end_marker, start)
    assert end != -1, f"Missing marker after {start_marker}: {end_marker}"
    return text[start:end]


def test_ecr_step_maps_exit_code_2_to_warning_and_success():
    text = _workflow_text()
    run_block = _slice_between(
        text,
        "- name: Run ECR Image Tag Existence Sanity Script",
        "- name: ECR Image Tag Existence Sanity Step Summary",
    )

    assert "EXIT_CODE=$?" in run_block
    assert "if [ \"$EXIT_CODE\" -eq 2 ]; then" in run_block
    assert "echo \"warning=true\" >> $GITHUB_OUTPUT" in run_block
    assert "exit 0" in run_block
    assert "exit $EXIT_CODE" in run_block


def test_ecr_summary_uses_warning_aware_derive_status():
    text = _workflow_text()
    summary_block = _slice_between(
        text,
        "- name: ECR Image Tag Existence Sanity Step Summary",
        "- name: EKS Diagnostics Combined Summary",
    )

    assert "source .github/scripts/utilities/workflow_summary_helpers.sh" in summary_block
    assert "ECR_IMAGE_TAG_STATUS=\"$(derive_status \"${{ steps.ecr-image-tag-existence-sanity.outcome }}\" \"${{ steps.ecr-image-tag-existence-sanity.outputs.warning }}\")\"" in summary_block
    assert "⚠️ PASS WITH WARNINGS" in summary_block


def test_combined_summary_uses_derived_ecr_status_in_aggregation():
    text = _workflow_text()
    combined_block = _slice_between(
        text,
        "- name: EKS Diagnostics Combined Summary",
        "- name: Upload EKS Diagnostics Report",
    )

    assert "ECR_IMAGE_TAG_STATUS=\"$(derive_status \"${{ steps.ecr-image-tag-existence-sanity.outcome }}\" \"${{ steps.ecr-image-tag-existence-sanity.outputs.warning }}\")\"" in combined_block
    assert "for STATUS in \"$EKS_RUNTIME_STATUS\" \"$ECR_IMAGE_TAG_STATUS\"; do" in combined_block
    assert "failure > cancelled > warning > success > skipped" in combined_block
