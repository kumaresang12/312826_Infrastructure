# Response Quality Evaluator

## Introduction

The **Response Quality Evaluator** (`response_quality_evaluator.py`) is a deterministic scoring tool that rates LLM responses from benchmark runs. It reads raw response data captured in JSONL format (one JSON object per line) and produces:

1. **Per-response scores** — a CSV file with individual quality ratings and component breakdowns.
2. **Overall comparison** — a JSON file with rankings, per-model aggregates, per-prompt aggregates, and adjacent-rank score deltas.

The evaluator is designed for the LLM-proxy benchmark suite but can be adapted to other domains by adjusting the topic keyword groups and technical term sets.

### Inputs and Outputs

| Artifact | Format | Description |
|----------|--------|-------------|
| Input JSONL | `.jsonl` | One JSON object per line. Each object must contain at minimum `input_text` (the prompt) and `response_text` (the model output). Optional fields: `run_counter`, `model_name`, `prompt_name`, `latency_ms`, `throughput_out_tps`, `completion_tokens`. |
| Individual CSV | `.csv` | One row per evaluated response with all component scores and the overall quality score. |
| Overall JSON | `.json` | Global summary: entry count, mean/stdev, best/worst responses, full ranking, by-model aggregates, by-prompt aggregates, and pairwise adjacent-rank deltas. |

### Usage

```bash
python response_quality_evaluator.py \
  --input-jsonl __logs__/litellm_raw_responses.jsonl \
  --output-individual-csv __logs__/response_quality_individual.csv \
  --output-overall-json __logs__/response_quality_overall.json
```

---

## High-Level Scoring Overview

Each response is evaluated on **six independent quality dimensions**. Every dimension produces a score between **0** (worst) and **100** (best). The six component scores are then combined using fixed weights into a single **overall quality score** (also 0–100).

The scoring is fully **deterministic** — the same input always produces the same output, with no randomness or external API calls. All heuristics are rule-based using regex pattern matching, keyword lookups, and statistical text properties.

### Scoring Pipeline

```
JSONL entry
  │
  ├─► Topic Coverage Score        (keyword group matching)
  ├─► Instruction Following Score  (length target + table rule)
  ├─► Technical Depth Score        (domain terms + numeric detail)
  ├─► Coherence Score              (structure + repetition analysis)
  ├─► Prompt Relevance Score       (prompt keyword overlap)
  └─► Structural Formatting Score  (markdown element detection)
  │
  ▼
Weighted combination ──► Overall Quality Score (0–100)
```

---

## Scoring Model — Weighted Overall Formula

The overall quality score is a weighted sum of six component scores, each clamped to [0, 100]:

```
overall = 0.25 * topic_coverage
        + 0.20 * instruction_following
        + 0.20 * technical_depth
        + 0.15 * coherence
        + 0.10 * prompt_relevance
        + 0.10 * structural_formatting
```

| Component | Weight | Rationale |
|-----------|--------|-----------|
| Topic Coverage | 25% | Does the response address the expected subject areas? |
| Instruction Following | 20% | Does the response obey explicit constraints (length, formatting)? |
| Technical Depth | 20% | Does the response demonstrate concrete technical knowledge? |
| Coherence | 15% | Is the response well-structured and free of repetition? |
| Prompt Relevance | 10% | Does the response stay on-topic for the specific question? |
| Structural Formatting | 10% | Does the response use organized markdown formatting? |

**Weight design rationale:** Content substance (topic coverage + technical depth) accounts for 45% combined, reflecting that *what* the model says matters most. Instruction adherence and coherence together add 35%, capturing *how well* it communicates. Prompt relevance and formatting contribute 20% as supporting signals.

---

## Topic Coverage Score (25%)

### What It Measures

Whether the response addresses the expected subject areas for the benchmark domain. Coverage is measured by checking for the presence of keywords from predefined topic groups.

### How It Works

Seven topic groups are defined, each with a list of trigger keywords:

| Topic Group | Keywords |
|-------------|----------|
| `litellm_proxy` | "litellm", "proxy" |
| `provider_latency` | "provider", "model provider", "inference latency" |
| `output_token_length` | "output token", "token length", "autoregressive" |
| `throughput` | "throughput", "tokens per second", "requests per second" |
| `retries` | "retry", "backoff" |
| `rate_limits` | "rate limit", "429", "quota" |
| `regional_deployment` | "region", "regional", "geolocation", "deployment" |

Each group is scored **binary**: if *any* keyword from the group appears in the response (case-insensitive), the group counts as covered. The score is:

```
topic_coverage = (covered_groups / total_groups) * 100
```

### Design Choices

- **Breadth over depth**: mentioning "retry" once scores the same as mentioning it twenty times. The goal is to reward responses that touch all relevant areas.
- **Domain-specific**: these groups are tailored to LLM-proxy benchmark prompts. For other domains, the `topic_groups` dictionary in `evaluate_entry()` must be adapted.

### Examples

| Scenario | Covered Groups | Score |
|----------|---------------|-------|
| Response mentions all 7 topic areas | 7/7 | **100.00** |
| Response covers proxy, latency, throughput, rate limits | 4/7 | **57.14** |
| Response only discusses deployment regions | 1/7 | **14.29** |
| Response is completely off-topic | 0/7 | **0.00** |

---

## Instruction Following Score (20%)

### What It Measures

Whether the response obeys explicit constraints stated in the prompt, specifically:

1. **Length target**: if the prompt says "around N characters", how close is the response?
2. **Table formatting rule**: if the prompt says "do not use markdown tables", did the model comply?

### How It Works

#### Length Sub-Score (75% of instruction score)

The evaluator scans the prompt for patterns like `"around 1200 characters"` using regex.

- **If a target is found**: the score is based on the relative deviation from the target, with a linear penalty:

```
length_score = clamp(100 - abs(actual_chars - target_chars) / target_chars * 100)
```

- **If no target is found**: the length score defaults to **50** (conservative neutral — "we don't know if the model followed instructions we can't detect").

#### Table Sub-Score (25% of instruction score)

- If the prompt contains "do not use markdown tables" and the response contains a markdown table (detected by pipe-separator + header-separator pattern): **0**.
- Otherwise: **100**.

#### Combined

```
instruction_following = 0.75 * length_score + 0.25 * table_score
```

### Limitations

Only length and table constraints are currently checked. Other prompt instructions (e.g., "respond in JSON", "use bullet points") are not yet evaluated.

### Examples

| Scenario | Length Score | Table Score | Final |
|----------|------------|-------------|-------|
| Target 1200 chars, response is 1200 chars, no table rule | 100.0 | 100.0 | **100.00** |
| Target 1200 chars, response is 1800 chars (50% over) | 50.0 | 100.0 | **62.50** |
| Target 1200 chars, response is 2400 chars (100% over) | 0.0 | 100.0 | **25.00** |
| No target in prompt, no table rule | 50.0 | 100.0 | **62.50** |
| No target in prompt, table forbidden but table used | 50.0 | 0.0 | **37.50** |

---

## Technical Depth Score (20%)

### What It Measures

Whether the response demonstrates concrete technical knowledge through domain-specific vocabulary, numeric specificity, and technical phrasing.

### How It Works

The score starts at **0** (depth must be earned) and accumulates points from three signals:

#### 1. Domain Term Matches (+4.0 points each)

The response is checked for the presence of 20 domain-specific terms:

> latency, throughput, token, inference, autoregressive, batch, gpu, retry, backoff, rate limit, 429, region, deployment, queue, cache, kv, observability, p95, p99, sla

Each distinct match adds 4.0 points. Maximum contribution from terms alone: ~80 points.

#### 2. Numeric Mentions (+0.6 per mention, capped at +15)

Counts occurrences of numbers (integers or decimals) in the text. Concrete numbers like "100ms latency" or "20% improvement" signal specificity over vague generalizations.

#### 3. Long Words (+0.15 per word ≥10 chars, capped at +5)

A weak supplementary signal: technical text tends to contain longer words (e.g., "infrastructure", "autoregressive", "observability").

```
technical_depth = clamp(terms * 4.0 + min(15, numbers * 0.6) + min(5, long_words * 0.15))
```

### Examples

| Scenario | Terms | Numbers | Long Words | Score |
|----------|-------|---------|------------|-------|
| Mentions 15 domain terms, 20 numbers, 30 long words | 60.0 | 12.0 | 4.5 | **76.50** |
| Mentions 5 domain terms, 10 numbers, 10 long words | 20.0 | 6.0 | 1.5 | **27.50** |
| Generic text, 0 domain terms, 3 numbers | 0.0 | 1.8 | 0.0 | **1.80** |
| Completely off-topic, no terms or numbers | 0.0 | 0.0 | 0.0 | **0.00** |

---

## Coherence Score (15%)

### What It Measures

Whether the response is well-organized, avoids repetition, and has adequate structural complexity (paragraphs, sentences).

### How It Works

#### Short-Text Floor

Responses with fewer than **50 words** receive a fixed score of **20**. Coherence signals are too weak with very little text to measure reliably.

#### For Longer Responses

The score starts at a **base of 70** and is adjusted by four factors:

| Factor | Effect | Cap / Detail |
|--------|--------|-------------|
| Paragraph count | +1.2 per paragraph | Capped at +15.0 |
| Sentence count | +1 per 8 sentences | Capped at +10.0 |
| Low lexical diversity (<0.18) | Penalty | −(0.18 − diversity) × 300 |
| Duplicate paragraphs | −6.0 per duplicate | No cap |

**Lexical diversity** is the type-token ratio (unique words / total words). Below 0.18, the response is heavily repetitive (e.g., copy-pasted boilerplate), triggering a steep penalty.

**Sentence detection** uses `[.!?]` followed by whitespace or end-of-line, avoiding false positives from URLs, ellipses, or code.

### Examples

| Scenario | Base | Para Bonus | Sent Bonus | Diversity Penalty | Dup Penalty | Score |
|----------|------|-----------|-----------|-------------------|-------------|-------|
| 10 paragraphs, 40 sentences, diversity 0.35, 0 duplicates | 70.0 | +12.0 | +5.0 | 0 | 0 | **87.00** |
| 3 paragraphs, 10 sentences, diversity 0.30, 0 duplicates | 70.0 | +3.6 | +1.25 | 0 | 0 | **74.85** |
| 5 paragraphs, 20 sentences, diversity 0.10, 0 duplicates | 70.0 | +6.0 | +2.5 | −24.0 | 0 | **54.50** |
| 8 paragraphs, 30 sentences, diversity 0.30, 3 duplicates | 70.0 | +9.6 | +3.75 | 0 | −18.0 | **65.35** |
| 20 words total | — | — | — | — | — | **20.00** |

---

## Prompt Relevance Score (10%)

### What It Measures

Whether the response addresses the *specific* question asked, as opposed to producing generic text that happens to match domain keywords.

This is distinct from topic coverage: topic coverage checks fixed domain groups, while prompt relevance extracts keywords from the *actual prompt* and checks how many reappear in the response.

### How It Works

1. Extract all words with ≥4 characters from the prompt.
2. Remove common English stop words (e.g., "about", "should", "their", "which").
3. Count how many of the remaining prompt words appear anywhere in the response (case-insensitive substring match).
4. Score = proportion of matched words × 100.

```
prompt_relevance = (matched_prompt_words / total_prompt_words) * 100
```

If the prompt has fewer than 3 significant words, a neutral score of **50** is returned.

### Examples

| Scenario | Prompt Words | Matched | Score |
|----------|-------------|---------|-------|
| Prompt asks about "latency factors proxy deployment scaling"; response covers all | 5 significant words | 5/5 | **100.00** |
| Prompt has 10 significant words; response addresses 7 | 10 | 7/10 | **70.00** |
| Prompt has 8 significant words; response is generic, matches 2 | 8 | 2/8 | **25.00** |
| Very short prompt with 2 significant words | 2 | — | **50.00** (neutral) |

---

## Structural Formatting Score (10%)

### What It Measures

Whether the response uses organized markdown formatting that aids readability: section headings, bullet/numbered lists, fenced code blocks, and multi-paragraph structure.

### How It Works

The score is additive from a **base of 30** (plain text gets partial credit for being readable):

| Element | Detection Method | Points |
|---------|-----------------|--------|
| Headings | `# ` through `#### ` at start of line | +20 |
| Lists | `- `, `* `, `• `, or `1. `, `2)` at start of line | +20 |
| Code blocks | Presence of `` ``` `` | +15 |
| Multiple paragraphs | ≥ 3 non-empty blocks separated by blank lines | +15 |

Maximum possible: **100** (30 + 20 + 20 + 15 + 15).

### Examples

| Scenario | Base | Headings | Lists | Code | Paragraphs | Score |
|----------|------|---------|-------|------|-----------|-------|
| Uses headings, lists, code blocks, 5 paragraphs | 30 | +20 | +20 | +15 | +15 | **100.00** |
| Uses headings and lists, no code, 4 paragraphs | 30 | +20 | +20 | 0 | +15 | **85.00** |
| Plain text, 5 paragraphs, no markdown | 30 | 0 | 0 | 0 | +15 | **45.00** |
| Single short paragraph, no formatting | 30 | 0 | 0 | 0 | 0 | **30.00** |

---

## Aggregation and Comparison

### Per-Model Aggregates

After scoring all entries, results are grouped by `model_name`. For each model, the evaluator computes:

- **count**: number of responses evaluated
- **mean_overall_quality_score**: average quality across runs
- **stdev_overall_quality_score**: population standard deviation (consistency signal)
- **min / max**: range of scores

Models are ranked by descending mean score.

### Per-Prompt Aggregates

The same aggregation is performed grouped by `prompt_name`, showing which prompts produce consistently high or low scores across models.

### Adjacent-Rank Deltas

After sorting all entries by overall score (descending), the evaluator computes the score difference between each adjacent pair in the ranking. This highlights:

- **Large gaps**: significant quality differences between neighboring ranks.
- **Tight clusters**: groups of responses with similar quality.

Note: this is adjacent-rank only (not all-pairs), keeping the output compact and focused on the most meaningful transitions.

---

## Clamping

All component scores and the overall score are clamped to the **[0, 100]** range using:

```
clamp(x) = max(0, min(100, x))
```

This ensures scores remain interpretable as percentages regardless of edge cases in the heuristic calculations.

---

## Interpretation Guide

| Overall Score | Interpretation |
|--------------|----------------|
| 90–100 | Excellent: comprehensive coverage, well-structured, technically specific |
| 75–89 | Good: covers most topics, follows instructions, some gaps |
| 60–74 | Adequate: partially covers topics, moderate depth or structure issues |
| 40–59 | Weak: significant gaps in coverage, depth, or coherence |
| 0–39 | Poor: off-topic, repetitive, or minimal content |

### Reading Component Scores

- **High topic coverage + low technical depth**: response mentions the right topics but stays superficial.
- **High technical depth + low topic coverage**: deep on one area but misses other expected subjects.
- **Low coherence**: look for duplicate paragraphs, very short output, or repetitive phrasing.
- **Low instruction following**: check the instruction diagnostics for length deviation or table rule violations.
- **Low prompt relevance**: response may be generic boilerplate not tailored to the specific question.
- **Low structural formatting**: response is plain text without markdown organization.
