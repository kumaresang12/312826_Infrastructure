"""Evaluate response quality from raw LLM benchmark JSONL outputs.

This script scores each response entry on deterministic quality dimensions and
produces both per-response results and comparative overall summaries.

Scoring model (all components are 0-100 and then combined with weights):
1. topic_coverage_score (25%): keyword-group coverage of expected concepts.
   NOTE: topic groups are domain-specific to the LLM-proxy benchmark prompts.
   For other domains, the topic_groups dict in evaluate_entry() must be adapted.
2. instruction_following_score (20%): target length adherence + table rule.
3. technical_depth_score (20%): technical vocabulary + numeric specificity.
4. coherence_score (15%): structure, sentence flow, and repetition checks.
5. prompt_relevance_score (10%): overlap between prompt-extracted keywords and response.
6. structural_formatting_score (10%): use of markdown structure (headings, lists, code blocks).

Overall formula:
    overall_quality_score =
      0.25 * topic_coverage_score
    + 0.20 * instruction_following_score
    + 0.20 * technical_depth_score
    + 0.15 * coherence_score
    + 0.10 * prompt_relevance_score
    + 0.10 * structural_formatting_score

Default input:
    __logs__/litellm_raw_responses.jsonl

Default outputs:
    __logs__/litellm_response_quality_individual.csv
    __logs__/litellm_response_quality_overall.json
"""

from __future__ import annotations

import ast
import argparse
import csv
import json
import logging
import os
import re
from collections import defaultdict
from pathlib import Path
from statistics import mean, pstdev
from time import perf_counter
from typing import Any

# ---------------------------------------------------------------------------
# LLM-as-Judge via AWS Bedrock (Claude Haiku 4.5)
# ---------------------------------------------------------------------------

_LLM_JUDGE_MODEL_ID: str = os.getenv(
    "LLM_JUDGE_MODEL_ID", "us.anthropic.claude-haiku-4-5-20251001-v1:0"
)
_LLM_JUDGE_REGION: str = os.getenv("LLM_JUDGE_REGION", os.getenv("AWS_REGION", "us-east-1"))
_LLM_JUDGE_MAX_TOKENS: int = int(os.getenv("LLM_JUDGE_MAX_TOKENS", "600"))
_LLM_JUDGE_MAX_RESPONSE_CHARS: int = int(os.getenv("LLM_JUDGE_MAX_RESPONSE_CHARS", "30000"))

# Module-level toggle — set to True via --llm-judge CLI flag
_LLM_JUDGE_ENABLED: bool = True

# Module-level toggle — set to True via --static-analysis CLI flag
_STATIC_ANALYSIS_ENABLED: bool = False

_judge_logger = logging.getLogger("response_quality_evaluator.llm_judge")

_JUDGE_SYSTEM_PROMPT: str = """You are a technical writing evaluator. You will receive a PROMPT and a RESPONSE.
Score the RESPONSE on these dimensions (each 0-100). Return ONLY valid JSON, no other text.

{
  "topic_coverage": <0-100>,
  "instruction_following": <0-100>,
  "technical_depth": <0-100>,
  "coherence": <0-100>,
  "prompt_relevance": <0-100>,
  "structural_formatting": <0-100>,
  "overall_quality": <0-100>,
  "reasoning": "<2-3 sentence justification>"
}

Rubric:
- topic_coverage: Does the response address ALL required topics from the prompt?
- instruction_following: Does it respect length, format, and explicit constraint instructions?
- technical_depth: Does it show expert-level understanding with specifics, numbers, and concrete detail?
- coherence: Is it well-structured, logical, non-repetitive, and flows naturally?
- prompt_relevance: Is everything relevant to what was asked? No off-topic filler?
- structural_formatting: Appropriate use of headings, sections, and readability structure?
- overall_quality: Holistic quality considering all dimensions.
- reasoning: Brief justification of the overall score highlighting key strengths/weaknesses.

CRITICAL — Validation Rule:
If a VALIDATION RESULT is provided and it indicates failure (starts with "fail"),
you MUST apply the following hard constraints:
- instruction_following: MUST be capped at 30 maximum (the response violated explicit structural/format rules).
- overall_quality: MUST be capped at 40 maximum (producing invalid output is a critical failure).
- reasoning: MUST explicitly mention the validation failure and which constraints were violated.
The more validation errors reported, the lower the scores should be within these caps.
A response that fails validation can NEVER receive a passing overall_quality score (>50).
"""

_bedrock_judge_client: Any = None


def _extract_balanced_braces_object(text: str) -> str | None:
    """ Helper function: Process judge output text to extract the first balanced JSON-like object enclosed in {...}."""
    # Start from the first object opener and scan until braces are balanced.
    start = text.find("{")
    if start == -1:
        return None

    depth = 0
    in_string = False
    string_char = ""
    escaped = False

    for i in range(start, len(text)):
        ch = text[i]

        # While inside quotes, ignore braces so they do not corrupt depth tracking.
        if in_string:
            if escaped:
                escaped = False
                continue
            if ch == "\\":
                escaped = True
                continue
            if ch == string_char:
                in_string = False
            continue

        if ch in ('"', "'"):
            in_string = True
            string_char = ch
            continue

        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return text[start:i + 1]

    return None


def _parse_judge_scores(raw_text: str) -> dict[str, Any] | None:
    """Parse judge output JSON with tolerant fallbacks for common model deviations."""
    text = raw_text.strip()
    if not text:
        return None

    # Claude sometimes wraps JSON in fenced markdown blocks.
    fenced_match = re.search(r"```(?:json)?\s*(.*?)\s*```", text, re.IGNORECASE | re.DOTALL)
    if fenced_match:
        text = fenced_match.group(1).strip()

    candidate = text
    # Some responses include explanatory text around the object; isolate the first balanced object.
    if not candidate.startswith("{"):
        extracted = _extract_balanced_braces_object(candidate)
        if extracted is None:
            return None
        candidate = extracted

    # First try strict JSON parsing.
    try:
        parsed = json.loads(candidate)
        if isinstance(parsed, dict):
            return parsed
    except json.JSONDecodeError:
        pass

    # Fallback: some models emit Python-like dicts with single quotes.
    try:
        parsed = ast.literal_eval(candidate)
        if isinstance(parsed, dict):
            return parsed
    except (SyntaxError, ValueError):
        pass

    # Final retry: remove trailing commas and retry strict JSON.
    sanitized = re.sub(r",\s*([}\]])", r"\1", candidate)
    try:
        parsed = json.loads(sanitized)
        if isinstance(parsed, dict):
            return parsed
    except json.JSONDecodeError:
        return None

    return None


def _get_bedrock_judge_client() -> Any:
    """Return a cached boto3 bedrock-runtime client for the judge model."""
    global _bedrock_judge_client  # noqa: PLW0603
    if _bedrock_judge_client is None:
        import boto3  # pylint: disable=import-outside-toplevel
        from botocore.config import Config  # pylint: disable=import-outside-toplevel
        _bedrock_judge_client = boto3.client(
            "bedrock-runtime",
            region_name=_LLM_JUDGE_REGION,
            config=Config(
                connect_timeout=30,
                read_timeout=60,
                retries={"max_attempts": 2},
            ),
        )
    return _bedrock_judge_client


def _call_llm_judge(prompt_text: str, response_text: str, *, run_counter: str = "", validation: str = "-") -> dict[str, Any] | None:
    """Call AWS Bedrock Claude Haiku 4.5 to evaluate a response.

    Returns parsed JSON scores dict on success, None on failure.
    """
    # Truncate very long responses to keep judge cost reasonable
    truncated_response = response_text[:_LLM_JUDGE_MAX_RESPONSE_CHARS]
    if len(response_text) > _LLM_JUDGE_MAX_RESPONSE_CHARS:
        truncated_response += "\n[...TRUNCATED FOR EVALUATION...]"

    # Include schema validation result when available
    validation_context = ""
    if validation and validation != "-":
        validation_context = f"\n\nSCHEMA VALIDATION RESULT: {validation}\n(If validation failed, factor this into instruction_following and overall_quality scores.)"

    user_message = (
        f"PROMPT:\n{prompt_text}\n\n"
        f"RESPONSE (actual length: {len(response_text)} characters):\n{truncated_response}"
        f"{validation_context}"
    )

    try:
        client = _get_bedrock_judge_client()
        started_at = perf_counter()
        response = client.converse(
            modelId=_LLM_JUDGE_MODEL_ID,
            system=[{"text": _JUDGE_SYSTEM_PROMPT}],
            messages=[
                {"role": "user", "content": [{"text": user_message}]},
            ],
            inferenceConfig={"maxTokens": _LLM_JUDGE_MAX_TOKENS},
        )
        elapsed_ms = int((perf_counter() - started_at) * 1000)

        output_message = response.get("output", {}).get("message", {})
        content_blocks: list = output_message.get("content", [])
        if not content_blocks:
            _judge_logger.warning("LLM judge returned empty content blocks")
            return None

        # Bedrock can return multiple text blocks; merge all blocks before parsing.
        raw_text = "\n".join(str(block.get("text", "")) for block in content_blocks).strip()

        scores = _parse_judge_scores(raw_text)
        if scores is None:
            _judge_logger.warning(
                "LLM judge response could not be parsed as JSON object: %s",
                raw_text[:300],
            )
            return None

        scores["_judge_latency_ms"] = elapsed_ms
        scores["_judge_model"] = _LLM_JUDGE_MODEL_ID
        _judge_logger.info(
            "LLM judge scored run_counter=%s: overall_quality=%s in %d ms",
            run_counter or "?", scores.get("overall_quality", "?"), elapsed_ms,
        )
        return scores

    except Exception as exc:
        _judge_logger.warning("LLM judge call failed: %s: %s", type(exc).__name__, exc)
        return None


def _to_float(value: Any, fallback: float = 0.0) -> float:
    try:
        return float(value)
    except (TypeError, ValueError):
        return fallback


def _to_int(value: Any, fallback: int = 0) -> int:
    try:
        return int(value)
    except (TypeError, ValueError):
        return fallback


def _clamp(value: float, low: float = 0.0, high: float = 100.0) -> float:
    """Clamp a score to the 0-100 range."""
    return max(low, min(high, value))


def _extract_target_chars(prompt: str) -> int | None:
    # Extracts explicit soft length targets like "around 1200 characters".
    # If no target is present, instruction-following falls back to neutral length scoring.
    lower = prompt.lower()
    match = re.search(r"around\s+([0-9]{3,6})\s+characters", lower)
    if match:
        return _to_int(match.group(1), fallback=0) or None
    return None


def _has_markdown_table(text: str) -> bool:
    # Minimal table detector used for the instruction "do not use markdown tables".
    # We detect a header row followed by a markdown separator row.
    if "|" not in text:
        return False
    return bool(re.search(r"\n\s*\|.+\|\s*\n\s*\|\s*[-:| ]+\|", text))


def _keyword_hits(text: str, keyword_groups: dict[str, list[str]]) -> dict[str, bool]:
    # For each topic group, score is binary: group is covered if any keyword appears.
    # This intentionally favors breadth of topic coverage over repeated mentions.
    lower = text.lower()
    return {group: any(keyword in lower for keyword in keywords) for group, keywords in keyword_groups.items()}


def _lexical_diversity(words: list[str]) -> float:
    # Type-token ratio used as a lightweight repetition signal.
    if not words:
        return 0.0
    return len(set(words)) / len(words)


def _coherence_score(text: str) -> float:
    """Estimate readability/coherence from structure and repetition patterns.

    Heuristic components:
    - Base score starts at 70.
    - Reward for paragraph count (up to +15) to encourage organized structure.
    - Reward for sentence count (up to +10) to avoid ultra-short fragments.
    - Penalty for very low lexical diversity (<0.18 type-token ratio).
      Threshold rationale: below 0.18 indicates heavy repetition of a small
      vocabulary set; multiplier 300 means a ratio of 0.10 loses 24 points.
    - Penalty for duplicate paragraphs (exact-match copy-paste detection).

    Short outputs (<50 words) are assigned 20 as a low-confidence floor because
    coherence signals become weak with very little text.
    """
    words = re.findall(r"[a-zA-Z0-9]+", text.lower())
    if len(words) < 50:
        return 20.0

    diversity = _lexical_diversity(words)
    paragraphs = [p.strip() for p in text.split("\n\n") if p.strip()]
    paragraph_count = len(paragraphs)
    # Count sentence-ending punctuation only when followed by space or end-of-line
    # to avoid false positives from URLs, ellipses, or code snippets.
    sentence_count = len(re.findall(r"[.!?](?:\s|$)", text))
    duplicate_paragraphs = paragraph_count - len(set(paragraphs))

    score = 70.0

    # Reward for more paragraphs and sentences, but with diminishing returns to avoid over-crediting verbosity.
    score += min(15.0, paragraph_count * 1.2)

    # Reward for sentence count up to a reasonable threshold (e.g., 80 sentences = +10 points).
    score += min(10.0, sentence_count / 8.0)

    # Low diversity = repetitive/boilerplate output (e.g. repeated phrases).
    if diversity < 0.18:
        score -= (0.18 - diversity) * 300.0

    score -= duplicate_paragraphs * 6.0
    return _clamp(score)


def _technical_depth_score(text: str) -> float:
    """Estimate technical depth via domain terms and concrete detail markers.

    Components:
    - Base score: 0 (no free points; depth must be earned).
    - Domain term coverage (each matched term adds 4.0 points, max ~80 from terms).
      Terms are chosen for LLM-infrastructure relevance; adapt for other domains.
    - Numeric mentions (e.g., latency values, percentages), capped at +15.
      Concrete numbers indicate specificity over vague generalizations.
    - Long-word count (>=10 chars) as a weak proxy for technical phrasing, capped at +5.

    The score is clamped to 0-100.
    """
    lower = text.lower()
    tech_terms = {
        "latency",
        "throughput",
        "token",
        "inference",
        "autoregressive",
        "batch",
        "gpu",
        "retry",
        "backoff",
        "rate limit",
        "429",
        "region",
        "deployment",
        "queue",
        "cache",
        "kv",
        "observability",
        "p95",
        "p99",
        "sla",
    }

    # Count how many distinct technical terms are mentioned in the response.
    matched_terms = sum(1 for term in tech_terms if term in lower)

    # Count numeric mentions as a signal of concrete detail. This is a simple heuristic that captures the presence of specific values (e.g., "100ms latency", "20% throughput improvement") which often indicate deeper technical discussion. Capped to avoid over-crediting responses that just list many numbers without substantive content.
    number_mentions = len(re.findall(r"\b\d+(?:\.\d+)?\b", text))

    # Count long words as a weak signal of technical phrasing. This is a very rough heuristic and should be interpreted with caution, but it can provide some signal when combined with the other metrics. Capped to avoid over-crediting verbosity.
    long_words = len(re.findall(r"\b[a-zA-Z]{10,}\b", text))

    # Base 0: technical depth must be demonstrated, not assumed.
    score = 0.0
    score += matched_terms * 4.0
    score += min(15.0, number_mentions * 0.6)
    score += min(5.0, long_words * 0.15)
    return _clamp(score)


def _prompt_relevance_score(prompt: str, response: str) -> float:
    """Score how well the response addresses the specific prompt content.

    Unlike topic_coverage (which checks fixed domain groups), this extracts
    significant words from the prompt itself and measures how many reappear
    in the response. This rewards responses that stay on-topic for the
    specific question asked rather than producing generic text.

    Method:
    - Extract words >= 4 chars from the prompt (filters out stop-word noise).
    - Remove common English stop words to focus on content-bearing terms.
    - Score = (matched_prompt_words / total_prompt_words) * 100, clamped 0-100.
    - If prompt has fewer than 3 significant words, return neutral 50.
    """
    stop_words = {
        "about", "after", "also", "been", "before", "between", "both", "could",
        "does", "each", "from", "have", "here", "into", "just", "like", "make",
        "many", "more", "most", "much", "must", "only", "other", "over", "same",
        "should", "some", "such", "than", "that", "their", "them", "then",
        "there", "these", "they", "this", "very", "what", "when", "where",
        "which", "while", "will", "with", "would", "your",
    }

    prompt_words = {
        w for w in re.findall(r"[a-zA-Z]{4,}", prompt.lower())
        if w not in stop_words
    }

    if len(prompt_words) < 3:
        return 50.0

    response_lower = response.lower()
    matched = sum(1 for w in prompt_words if w in response_lower)
    return _clamp((matched / len(prompt_words)) * 100.0)


def _structural_formatting_score(text: str) -> float:
    """Score structural quality of the response formatting.

    Rewards well-organized responses that use markdown formatting elements
    appropriately: headings for sections, bullet/numbered lists for enumeration,
    and code blocks for technical content.

    Components (additive from base 30):
    - Headings present: +20 (indicates sectioned structure).
    - Bullet or numbered lists: +20 (indicates organized enumeration).
    - Code blocks (``` fenced): +15 (indicates concrete examples).
    - Multiple paragraphs (>= 3): +15 (indicates developed argument).

    Base 30 ensures plain-text responses still get partial credit for being
    readable even without markdown formatting.
    """
    score = 30.0

    # Headings (## or ### style)
    if re.search(r"^#{1,4}\s+\S", text, re.MULTILINE):
        score += 20.0

    # Bullet or numbered lists
    if re.search(r"^\s*[-*•]\s+\S", text, re.MULTILINE) or re.search(r"^\s*\d+[.)]\s+\S", text, re.MULTILINE):
        score += 20.0

    # Fenced code blocks
    if "```" in text:
        score += 15.0

    # Multiple paragraphs (>= 3 non-empty blocks separated by blank lines)
    paragraphs = [p.strip() for p in text.split("\n\n") if p.strip()]
    if len(paragraphs) >= 3:
        score += 15.0

    return _clamp(score)


def _instruction_following_score(prompt: str, response: str) -> tuple[float, dict[str, Any]]:
    """Score instruction adherence from explicit constraints in the prompt.

    Current supported checks:
    - Length target: detects "around N characters" and scores by relative deviation.
      Penalty curve: 100 - (deviation_ratio * 100). A 50% deviation scores 50,
      a 100% deviation scores 0. Linear and symmetric around the target.
    - Formatting rule: penalizes markdown-table usage when prompt forbids it.

    Weight inside this sub-score:
    - length_score: 75%
    - table_score: 25%

    LIMITATION: only checks length and table constraints. Other prompt instructions
    (e.g., "use bullet points", "respond in JSON") are not yet evaluated.
    When no detectable constraint exists, returns a conservative neutral score (52.5)
    to avoid inflating the metric.
    """
    response_chars = len(response)
    target_chars = _extract_target_chars(prompt)
    no_table_instruction = "do not use markdown tables" in prompt.lower()
    has_table = _has_markdown_table(response)

    table_score = 100.0
    if no_table_instruction and has_table:
        table_score = 0.0

    # When no explicit length target is detected, use a conservative neutral score
    # instead of assuming compliance. 50 = "unknown adherence".
    length_score = 50.0
    if target_chars:
        # Linear penalty: each 1% deviation from target loses 1 point.
        deviation = abs(response_chars - target_chars) / target_chars
        length_score = _clamp(100.0 - deviation * 100.0)

    final_score = _clamp((length_score * 0.75) + (table_score * 0.25))
    diagnostics = {
        "target_chars": target_chars,
        "response_chars": response_chars,
        "has_markdown_table": has_table,
        "length_score": round(length_score, 2),
        "table_score": round(table_score, 2),
    }
    return final_score, diagnostics


def _static_reasoning(
    topic_coverage_score: float,
    instruction_score: float,
    technical_depth: float,
    coherence: float,
    prompt_relevance: float,
    structural_formatting: float,
) -> tuple[str, str, str]:
    """Create deterministic explanation fields from existing component scores.

    Returns:
        (primary_strength_static, primary_weakness_static, reasoning_summary_static)
    """
    component_labels = {
        "topic_coverage_score": "Topic Coverage",
        "instruction_following_score": "Instruction Following",
        "technical_depth_score": "Technical Depth",
        "coherence_score": "Coherence",
        "prompt_relevance_score": "Prompt Relevance",
        "structural_formatting_score": "Structural Formatting",
    }
    component_scores = {
        "topic_coverage_score": topic_coverage_score,
        "instruction_following_score": instruction_score,
        "technical_depth_score": technical_depth,
        "coherence_score": coherence,
        "prompt_relevance_score": prompt_relevance,
        "structural_formatting_score": structural_formatting,
    }

    ranked = sorted(component_scores.items(), key=lambda item: item[1], reverse=True)
    strongest_key, strongest_score = ranked[0]
    weakest_key, weakest_score = ranked[-1]

    strongest_label = component_labels[strongest_key]
    weakest_label = component_labels[weakest_key]

    summary_parts = [
        f"Strongest area: {strongest_label} ({strongest_score:.2f}).",
        f"Weakest area: {weakest_label} ({weakest_score:.2f}).",
    ]

    if weakest_score < 50.0:
        summary_parts.append("Significant quality gap detected in the weakest area.")
    elif weakest_score < 70.0:
        summary_parts.append("Moderate improvement opportunity remains in the weakest area.")
    else:
        summary_parts.append("Overall profile is balanced with no major weak spots.")

    return strongest_label, weakest_label, " ".join(summary_parts)


def evaluate_entry(entry: dict[str, Any]) -> dict[str, Any]:
    """Evaluate one JSONL entry and return detailed quality metrics.

    Output includes:
    - individual component scores
    - weighted overall score
    - diagnostics for topic coverage and instruction checks
    """
    prompt = str(entry.get("input_text", ""))
    response = str(entry.get("response_text", ""))

    result = {
        "run_counter": str(entry.get("run_counter", "")),
        "captured_at_utc": str(entry.get("captured_at_utc", "")),
        "model_name": str(entry.get("model_name", "")),
        "prompt_name": str(entry.get("prompt_name", "")),
        "latency_ms": _to_int(entry.get("latency_ms")),
        "throughput_out_tps": _to_float(entry.get("throughput_out_tps")),
        "completion_tokens": _to_int(entry.get("completion_tokens")),
        "response_chars": len(response),
        "validation": str(entry.get("validation", "-")),
    }

    # Static response analysis (disabled by default, enabled with --static-analysis)
    if _STATIC_ANALYSIS_ENABLED:
        # DOMAIN-SPECIFIC: These topic groups are tailored to the LLM-proxy benchmark
        # prompts which ask about latency factors, provider behavior, and scaling.
        # For different evaluation domains, replace or extend these groups.
        topic_groups = {
            "litellm_proxy": ["litellm", "proxy"],
            "provider_latency": ["provider", "model provider", "inference latency"],
            "output_token_length": ["output token", "token length", "autoregressive"],
            "throughput": ["throughput", "tokens per second", "requests per second"],
            "retries": ["retry", "backoff"],
            "rate_limits": ["rate limit", "429", "quota"],
            "regional_deployment": ["region", "regional", "geolocation", "deployment"],
        }

        # Topic coverage is based on presence of at least one keyword per group.
        # Example: mentioning either "retry" or "backoff" marks retries as covered.
        coverage = _keyword_hits(response, topic_groups)
        covered = sum(1 for covered_value in coverage.values() if covered_value)
        topic_coverage_score = _clamp((covered / len(topic_groups)) * 100.0)

        instruction_score, instruction_diag = _instruction_following_score(prompt, response)
        coherence = _coherence_score(response)
        technical_depth = _technical_depth_score(response)
        prompt_relevance = _prompt_relevance_score(prompt, response)
        structural_formatting = _structural_formatting_score(response)
        primary_strength_static, primary_weakness_static, reasoning_summary_static = _static_reasoning(
            topic_coverage_score=topic_coverage_score,
            instruction_score=instruction_score,
            technical_depth=technical_depth,
            coherence=coherence,
            prompt_relevance=prompt_relevance,
            structural_formatting=structural_formatting,
        )

        # Final weighted quality score used for ranking and aggregates.
        # Weights sum to 1.0: topic 0.25, instruction 0.20, depth 0.20,
        # coherence 0.15, relevance 0.10, formatting 0.10.
        overall = _clamp(
            (topic_coverage_score * 0.25)
            + (instruction_score * 0.20)
            + (technical_depth * 0.20)
            + (coherence * 0.15)
            + (prompt_relevance * 0.10)
            + (structural_formatting * 0.10)
        )

        result.update(
            {
                "st_topic_coverage": round(topic_coverage_score, 2),
                "st_instruction_following": round(instruction_score, 2),
                "st_technical_depth": round(technical_depth, 2),
                "st_coherence": round(coherence, 2),
                "st_prompt_relevance": round(prompt_relevance, 2),
                "st_structural_formatting": round(structural_formatting, 2),
                "st_overall_quality": round(overall, 2),
                "st_reasoning": reasoning_summary_static,
                "st_covered_topics": covered,
                "st_total_topics": len(topic_groups),
                "st_primary_strength": primary_strength_static,
                "st_primary_weakness": primary_weakness_static,
                "topic_coverage_flags": coverage,
                "instruction_diagnostics": instruction_diag,
            }
        )

        # Keep a unified ranking metric available for summary aggregation.
        result["overall_quality"] = result["st_overall_quality"]

    # If LLM judge is enabled (set via module-level flag), call the judge
    if _LLM_JUDGE_ENABLED:
        validation = str(entry.get("validation", "-"))
        judge_scores = _call_llm_judge(prompt, response, run_counter=str(entry.get("run_counter", "")), validation=validation)
        if judge_scores:
            result["llm_topic_coverage"] = judge_scores.get("topic_coverage")
            result["llm_instruction_following"] = judge_scores.get("instruction_following")
            result["llm_technical_depth"] = judge_scores.get("technical_depth")
            result["llm_coherence"] = judge_scores.get("coherence")
            result["llm_prompt_relevance"] = judge_scores.get("prompt_relevance")
            result["llm_structural_formatting"] = judge_scores.get("structural_formatting")
            result["llm_overall_quality"] = judge_scores.get("overall_quality")
            result["llm_reasoning"] = judge_scores.get("reasoning")
            result["llm_judge_model"] = judge_scores.get("_judge_model")
            result["llm_judge_latency_ms"] = judge_scores.get("_judge_latency_ms")

    # Keep a unified ranking metric available for summary aggregation.
    if "overall_quality" not in result:
        result["overall_quality"] = round(_to_float(result.get("llm_overall_quality"), fallback=0.0), 2)

    return result


def _aggregate_scores(rows: list[dict[str, Any]], key: str) -> list[dict[str, Any]]:
    # Aggregates per key (e.g., model_name, prompt_name) to support "overall between responses"
    # comparisons through mean/stdev/min/max summary statistics.
    grouped: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for row in rows:
        grouped[str(row.get(key, ""))].append(row)

    aggregates: list[dict[str, Any]] = []
    for group_key, group_rows in grouped.items():
        scores = [float(r["overall_quality"]) for r in group_rows]
        aggregates.append(
            {
                key: group_key,
                "count": len(group_rows),
                "mean_overall_quality": round(mean(scores), 2),
                "stdev_overall_quality": round(pstdev(scores), 2) if len(scores) > 1 else 0.0,
                "min_overall_quality": round(min(scores), 2),
                "max_overall_quality": round(max(scores), 2),
            }
        )

    aggregates.sort(key=lambda item: item["mean_overall_quality"], reverse=True)
    return aggregates


def _pairwise_comparison(rows: list[dict[str, Any]]) -> list[dict[str, Any]]:
    # Computes adjacent-rank deltas (not all-pairs) after sorting by score descending.
    # This gives quick visibility into score gaps between neighboring ranks
    # and highlights where the biggest quality jumps occur in the ranking.
    ordered = sorted(rows, key=lambda r: float(r["overall_quality"]), reverse=True)
    comparisons: list[dict[str, Any]] = []
    for idx in range(1, len(ordered)):
        current = ordered[idx]
        previous = ordered[idx - 1]
        delta = round(float(previous["overall_quality"]) - float(current["overall_quality"]), 2)
        comparisons.append(
            {
                "better_run_counter": previous["run_counter"],
                "worse_run_counter": current["run_counter"],
                "quality_score_delta": delta,
            }
        )
    return comparisons


def evaluate_jsonl(input_path: Path) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    """Parse JSONL, evaluate each entry, and build global comparison summary.

    Returns:
    - ordered per-response rows (best to worst by overall score)
    - overall summary with ranking, aggregates, and pairwise deltas
    """
    rows: list[dict[str, Any]] = []
    entries: list[dict[str, Any]] = []
    with input_path.open("r", encoding="utf-8") as handle:
        for line_number, raw_line in enumerate(handle, start=1):
            line = raw_line.strip()
            if not line:
                continue
            try:
                entries.append(json.loads(line))
            except json.JSONDecodeError as exc:
                raise ValueError(f"Invalid JSON at line {line_number}: {exc}") from exc

    total = len(entries)
    for idx, payload in enumerate(entries, start=1):
        _judge_logger.info("Processing entry %d/%d", idx, total)
        rows.append(evaluate_entry(payload))

    if not rows:
        raise ValueError("No valid entries found in input JSONL.")

    # Primary ranking axis for all global comparisons.
    ordered = sorted(rows, key=lambda r: float(r["overall_quality"]), reverse=True)
    scores = [float(r["overall_quality"]) for r in ordered]

    overall = {
        "entry_count": len(ordered),
        "mean_overall_quality": round(mean(scores), 2),
        "stdev_overall_quality": round(pstdev(scores), 2) if len(scores) > 1 else 0.0,
        "best_response": {
            "run_counter": ordered[0]["run_counter"],
            "captured_at_utc": ordered[0].get("captured_at_utc", ""),
            "model_name": ordered[0]["model_name"],
            "overall_quality": ordered[0]["overall_quality"],
        },
        "worst_response": {
            "run_counter": ordered[-1]["run_counter"],
            "captured_at_utc": ordered[-1].get("captured_at_utc", ""),
            "model_name": ordered[-1]["model_name"],
            "overall_quality": ordered[-1]["overall_quality"],
        },
        "ranking": [
            {
                "rank": rank,
                "run_counter": row["run_counter"],
                "captured_at_utc": row.get("captured_at_utc", ""),
                "model_name": row["model_name"],
                "overall_quality": row["overall_quality"],
            }
            for rank, row in enumerate(ordered, start=1)
        ],
        "by_model": _aggregate_scores(ordered, "model_name"),
        "by_prompt_name": _aggregate_scores(ordered, "prompt_name"),
        "pairwise_adjacent_deltas": _pairwise_comparison(ordered),
    }
    return ordered, overall


def export_individual_csv(rows: list[dict[str, Any]], output_csv: Path) -> None:
    output_csv.parent.mkdir(parents=True, exist_ok=True)
    fields = [
        "run_counter",
        "captured_at_utc",
        "model_name",
        "prompt_name",
        "latency_ms",
        "throughput_out_tps",
        "completion_tokens",
        "response_chars",
    ]

    if _STATIC_ANALYSIS_ENABLED:
        fields.extend(
            [
                "st_topic_coverage",
                "st_instruction_following",
                "st_technical_depth",
                "st_coherence",
                "st_prompt_relevance",
                "st_structural_formatting",
                "st_overall_quality",
                "st_reasoning",
                "st_covered_topics",
                "st_total_topics",
                "st_primary_strength",
                "st_primary_weakness",
            ]
        )

    if _LLM_JUDGE_ENABLED:
        fields.extend(
            [
                "llm_topic_coverage",
                "llm_instruction_following",
                "llm_technical_depth",
                "llm_coherence",
                "llm_prompt_relevance",
                "llm_structural_formatting",
                "llm_overall_quality",
                "llm_reasoning",
                "llm_judge_model",
                "llm_judge_latency_ms",
            ]
        )

    with output_csv.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields)
        writer.writeheader()
        for row in rows:
            writer.writerow({field: row.get(field) for field in fields})


def export_overall_json(summary: dict[str, Any], output_json: Path) -> None:
    output_json.parent.mkdir(parents=True, exist_ok=True)
    with output_json.open("w", encoding="utf-8") as handle:
        json.dump(summary, handle, ensure_ascii=False, indent=2)


def _project_root() -> Path:
    """Return workspace/project root from this script location.

    Expected script path: <root>/.github/scripts/llm_perf/response_quality_evaluator.py
    """
    return Path(__file__).resolve().parents[3]


def _resolve_input_jsonl(input_value: str) -> tuple[Path | None, list[Path]]:
    """Resolve input JSONL path against common roots and fallback patterns.

    Returns:
        (resolved_path_or_none, searched_locations)
    """
    raw_path = Path(input_value)
    searched: list[Path] = []

    # 1) Explicit absolute path
    if raw_path.is_absolute():
        searched.append(raw_path)
        return (raw_path if raw_path.exists() else None, searched)

    # 2) Resolve relative path against likely roots
    roots = [
        Path.cwd(),
        _project_root(),
        Path(__file__).resolve().parent,
    ]
    for root in roots:
        candidate = (root / raw_path).resolve()
        searched.append(candidate)
        if candidate.exists():
            return candidate, searched

    # 3) Fallback auto-discovery for common locations
    fallback_patterns = [
        ".github/scripts/__perf_results__/**/litellm_raw_responses*.jsonl",
        ".github/scripts/__perf_results__/**/anthropic_raw_responses*.jsonl",
        ".github/scripts/__perf_results__/**/azure_anthropic_raw_responses*.jsonl",
        ".github/scripts/__perf_results__/**/google_vertex_raw_responses*.jsonl",
        "__logs__/**/litellm_raw_responses*.jsonl",
    ]

    root = _project_root()
    discovered: list[Path] = []
    for pattern in fallback_patterns:
        discovered.extend(root.glob(pattern))

    discovered = sorted(
        [p.resolve() for p in discovered if p.is_file()],
        key=lambda p: p.stat().st_mtime,
        reverse=True,
    )

    if discovered:
        searched.extend(discovered[:3])
        return discovered[0], searched

    return None, searched


def build_argument_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Evaluate response quality from raw LLM JSONL outputs.")

    # AWS Bedrock judge defaults (can be overridden by environment variables)
    # results_base = ".github/scripts/__perf_results__/perf_logs_(AWS)"
    # perf_results_file = "bedrock_anthropic_perf_merged_raw_responses.jsonl"
    
    # For local testing with litellm outputs, you can set defaults to:
    # results_base = ".github/scripts/__perf_results__"
    # perf_results_file = "litellm_raw_responses.jsonl"

    # Older Run3 litellm results location:
    results_base = ".github/scripts/__perf_results__"
    perf_results_file = "json_expert_merged.jsonl"


    output_individual_csv = f"{perf_results_file.split('.', maxsplit=1)[0]}_quality_individual.csv"
    output_overall_json = f"{perf_results_file.split('.', maxsplit=1)[0]}_quality_overall.json"

    parser.add_argument(
        "--input-jsonl",
        default=f"{results_base}/{perf_results_file}",
        help="Path to raw responses JSONL file.",
    )
    parser.add_argument(
        "--output-individual-csv",
        default=f"{results_base}/{output_individual_csv}",
        help="Path for per-response quality CSV output.",
    )
    parser.add_argument(
        "--output-overall-json",
        default=f"{results_base}/{output_overall_json}",
        help="Path for overall comparison JSON output.",
    )
    parser.add_argument(
        "--llm-judge",
        action=argparse.BooleanOptionalAction,
        default=None,
        help=(
            "Enable/disable LLM-as-judge evaluation via AWS Bedrock Claude Haiku 4.5. "
            "If omitted, module-level _LLM_JUDGE_ENABLED default is used."
        ),
    )
    parser.add_argument(
        "--static-analysis",
        action=argparse.BooleanOptionalAction,
        default=None,
        help=(
            "Enable/disable deterministic static response analysis. "
            "If omitted, module-level _STATIC_ANALYSIS_ENABLED default is used."
        ),
    )
    return parser


def main() -> int:
    global _LLM_JUDGE_ENABLED, _STATIC_ANALYSIS_ENABLED  # noqa: PLW0603
    args = build_argument_parser().parse_args()

    if args.llm_judge is not None:
        _LLM_JUDGE_ENABLED = args.llm_judge
    if args.static_analysis is not None:
        _STATIC_ANALYSIS_ENABLED = args.static_analysis

    if not _LLM_JUDGE_ENABLED and not _STATIC_ANALYSIS_ENABLED:
        print("Both analyses are disabled. Enable at least one: --llm-judge or --static-analysis")
        return 1

    if _LLM_JUDGE_ENABLED:
        logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s: %(message)s")
        print(f"LLM-as-judge ENABLED (model={_LLM_JUDGE_MODEL_ID}, region={_LLM_JUDGE_REGION})")
    else:
        print("LLM-as-judge DISABLED")

    if _STATIC_ANALYSIS_ENABLED:
        print("Static response analysis ENABLED")
    else:
        print("Static response analysis DISABLED")

    input_jsonl, searched_paths = _resolve_input_jsonl(args.input_jsonl)
    if input_jsonl is None:
        print("Input JSONL file not found.")
        print(f"Requested: {args.input_jsonl}")
        if searched_paths:
            print("Searched locations:")
            for path in searched_paths[:10]:
                print(f"  - {path}")
        print("Hint: run a perf script first, or pass --input-jsonl with a concrete JSONL path.")
        return 1

    rows, summary = evaluate_jsonl(input_jsonl)

    individual_csv = Path(args.output_individual_csv)
    overall_json = Path(args.output_overall_json)

    export_individual_csv(rows, individual_csv)
    export_overall_json(summary, overall_json)

    print(f"Evaluated {len(rows)} response(s).")
    print(f"Per-response scores written to: {individual_csv}")
    print(f"Overall comparison written to: {overall_json}")
    print(
        "Best run: "
        f"#{summary['best_response']['run_counter']} "
        f"(score={summary['best_response']['overall_quality']})"
    )
    print(
        "Mean overall quality: "
        f"{summary['mean_overall_quality']} "
        f"(stdev={summary['stdev_overall_quality']})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
