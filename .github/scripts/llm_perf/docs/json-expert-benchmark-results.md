# Elite-Level JSON Generation Benchmark: Frontier LLM Comparison

**Last Updated:** 2026-06-03  
**Test Execution Date:** 2026-06-01  
**Evaluation Scope:** 50 independent runs per model, 11 frontier LLM variants  
**Prompt ID:** `json expert` (from `litellm_perf_prompts.py`)  
**Key Update:** AWS Mantle model variants are now included in the published benchmark results.

---

## 1. Task Definition

The benchmark requires each model to generate a strictly formatted JSON object representing a Space Exploration Mission Catalog. The task is designed to simultaneously test:

- Structural Compliance - Exactly 4 levels of nesting depth, with arrays at specific levels only.
- Multi-Rule Key Formatting - Three conflicting naming conventions applied context-dependently (`snake_case`, `kebab-case`, and custom character-clipped prefixes).
- State-Tracking Math - A root-level computed field (`total_fleet_mass_kg`) that must exactly equal the mathematical sum of all individual `mass_kg` values nested deep inside the spacecraft specification leaves.
- Conditional Polymorphism - Object shapes that transform based on sibling properties (`orbiter` requiring `orbital_parameters` while suppressing `landing_zone`, and vice versa for `lander`).
- Constraint Satisfaction - Boolean-driven inclusion/exclusion rules (for example, `is-manned: true` strictly mandates inclusion of the "Life Support Systems" instrument object).

### Exact Prompt Requirements

| Constraint Category | Rule |
| --- | --- |
| Default Key Case | All keys must be `snake_case` |
| Array Item Exception | Keys inside array item objects must be `kebab-case` |
| Cryptic Key Rule | Instrument object keys must be prefixed with a 3-letter uppercase string derived by literal character-by-character clipping of the instrument name (for example, `Camera` -> `CAM-name`, `Life Support Systems` -> `LIF-name`, `X-ray Spectrometer` -> `XRA-name`) |
| Fleet Mass Constraint | `total_fleet_mass_kg` at root must exactly equal the mathematical sum of all `mass_kg` values nested inside `missions[*].spacecraft.specifications.mass_kg` |
| Manned Logic | `is-manned: true` -> instruments MUST include "Life Support Systems"; `is-manned: false` -> inclusion is forbidden |
| Mission Type Polymorphism | `orbiter` -> must include `orbital_parameters`, must NOT include `landing_zone`; `lander` -> must include `landing_zone`, must NOT include `orbital_parameters` |
| Variety Requirement | Exactly 5 missions; at least one manned, one unmanned, one orbiter, one lander |

### Expected Output Structure (Simplified)

```text
Level 1 (Root):        catalog_id, total_fleet_mass_kg, metadata{}, missions[]
Level 2 (Mission):     mission-name, launch-year, is-manned, mission-type, spacecraft{}
Level 3 (Spacecraft):  model, manufacturer, specifications{}, instruments[], orbital_parameters{} OR landing_zone{}
Level 4 (Leaf):        mass_kg, power_source, design_life_years | apogee, perigee, inclination | latitude, longitude, terrain_type | <PREFIX>-name, <PREFIX>-identifier, <PREFIX>-active
```

---

## 2. Why This Task Is Hard for LLMs

### 2.1 Look-Ahead Math (The Autoregressive Trap)

The `total_fleet_mass_kg` field appears at the very top of the JSON document, but its correct value depends entirely on individual `mass_kg` values declared hundreds of tokens later in the output stream. Standard left-to-right autoregressive architectures are forced to guess or hallucinate the sum before writing the components. Only models with an internal reasoning or scratchpad framework can solve this reliably.

### 2.2 Algorithmic Drift and Character Extraction

The cryptic prefix rule explicitly demands literal character extraction (for example, clipping "Spectral Photometer" to `SPE`) rather than standard semantic abbreviations (like `SPH` or `PHO`). As generation length grows, a model's token attention window shifts, causing standard architectures to succumb to algorithmic drift and slip back into natural linguistic shortcuts.

### 2.3 Conditional Polymorphism and Boolean Gating

The model must maintain cross-level state:

- `orbiter` missions must include `orbital_parameters` and suppress `landing_zone`.
- `lander` missions must include `landing_zone` and suppress `orbital_parameters`.
- `is-manned: true` must include "Life Support Systems".
- `is-manned: false` must exclude "Life Support Systems".

This combination of shape switching and conditional inclusion frequently breaks in non-reasoning models.

---

## 3. Test Setup

### Infrastructure

| Parameter | Value |
| --- | --- |
| Test Harness | `litellm_perf.py` via LiteLLM proxy |
| Runs per Model | 50 independent iterations |
| Max Output Tokens | 7,000 |
| Temperature | Default (model-specific) |
| Validation | JSON Schema (Draft-07) plus Custom Runtime Validator |
| Judge Model | `us.anthropic.claude-haiku-4-5-20251001-v1:0` |
| Evaluation Dimensions | Topic Coverage, Instruction Following, Technical Depth, Coherence, Prompt Relevance, Structural Formatting, Overall Quality |

### Validation Pipeline

1. Markdown stripping to remove any fenced blocks.
2. JSON parse (strict syntax check).
3. JSON Schema validation with polymorphism and pattern constraints.
4. Custom runtime validation for:
- `total_fleet_mass_kg` exact sum consistency.
- Character-clipped cryptic key prefix correctness.
- Manned/Life Support inclusion and exclusion logic.
- Orbiter/Lander polymorphic field correctness.

---

## 4. Results Summary (Updated with AWS Mantle Models)

Based on the performance metrics extracted from the dataset, models are evaluated by their ability to generate complex JSON structures. Ranking priority is Correctness (overall quality and instruction-following), followed by Performance (average latency).

### Token Type Definitions

- Input (Prompt) Tokens: Tokens consumed by the prompt context and constraints before generation starts.
- Reasoning (Thinking) Tokens: Internal scratchpad tokens reported by providers that expose reasoning telemetry.
- Output (Completion) Tokens: Tokens generated as model output.
- Total Tokens (Billed): Sum of input and output tokens used for billing/cost analysis.

### Model Ranking: Correctness, Latency, and Token Cost

| Rank | Model Name | Correctness | Latency (s) | Input Tokens | Output Tokens | Reasoning Tokens | Total Tokens |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **1** | `gpt-5-mini` | **92.9%** | 55.27 | 811 | 5,246 | 4,078 | 6,057 |
| **2** | `bedrock-claude-opus-4-7-us(reasoning)` | **91.9%** | 24.61 | 1,394 | 2,547 | 0* | 3,941 |
| **3** | `gpt-5.1-chat` | **90.7%** | 8.67 | 811 | 1,234 | 323 | 2,045 |
| **4** | `bedrock-mantle-openai.gpt-oss-120b` | **89.4%** | 15.00 | 872 | 3,807 | 0 | 4,679 |
| **5** | `bedrock-claude-sonnet-4-6-us(no_reasoning)` | **82.5%** | 12.87 | 944 | 940 | 0 | 1,884 |
| **6** | `bedrock-claude-opus-4-7-us(no_reasoning)` | **78.4%** | 16.11 | 1,394 | 1,597 | 0 | 2,991 |
| **7** | `bedrock-claude-haiku-4-5` | **32.8%** | 8.64 | 944 | 1,423 | 0 | 2,367 |
| **8** | `gpt-4o` | **32.4%** | 20.13 | 812 | 1,168 | 0 | 1,980 |
| **9** | `qwen.qwen3-next-80b-a3b` | **27.1%** | 36.23 | 808 | 1,331 | 0 | 2,139 |
| **10** | `bedrock-mantle-qwen.qwen3-next-80b-a3b-instruct` | **26.3%** | 11.44 | 808 | 1,331 | 0 | 2,139 |
| **11** | `gpt-4o-mini` | **24.2%** | 12.20 | 812 | 1,111 | 0 | 1,923 |

*Note: In this dataset, Claude Opus (reasoning) logs reasoning overhead inside completion tokens, so explicit reasoning_tokens remain 0 while output tokens are substantially higher than its non-reasoning counterpart.*

---

## 5. Detailed Pros, Cons, and Deployment Reasoning

### 1. `gpt-5-mini`

- Pros: Achieves the highest baseline correctness (92.9%), handling strict JSON requirements with consistently strong compliance.
- Cons: Very high latency (55.27 s), unsuitable for real-time flows.
- Verdict: Use for asynchronous background tasks where correctness dominates and latency is not critical.

### 2. `bedrock-claude-opus-4-7-us(reasoning)`

- Pros: Very high structural adherence (91.8%) with strong multi-constraint logic handling.
- Cons: Slower than top real-time candidates (24.61 s).
- Verdict: Strong option for Bedrock-native deployments requiring high schema fidelity.

### 3. `gpt-5.1-chat`

- Pros: Excellent balance of correctness (90.7%) and speed (8.67 s).
- Cons: Slightly below `gpt-5-mini` in peak correctness.
- Verdict: Best overall choice for synchronous, user-facing APIs requiring both speed and accuracy.

### 4. `bedrock-mantle-openai.gpt-oss-120b`

- Pros: High correctness for an open-weight variant (89.3%) with reasonable latency (15.00 s).
- Cons: Occasional schema field interpretation slips under strict constraints.
- Verdict: Good fit when open-weight deployment constraints are present and high compliance is still required.

### 5. `bedrock-claude-sonnet-4-6-us(no_reasoning)`

- Pros: Solid correctness (82.4%) with moderate latency (12.87 s).
- Cons: No explicit reasoning phase, so edge-case rule failures still appear.
- Verdict: Cost-performance option if post-validation and lightweight repair are in place.

### 6. `bedrock-claude-opus-4-7-us(no_reasoning)`

- Pros: Acceptable latency for semi-synchronous use (16.11 s).
- Cons: Accuracy drops materially versus reasoning-enabled Opus (78.3%).
- Verdict: Prefer the reasoning-enabled Opus variant for strict structured generation.

### 7. `bedrock-claude-haiku-4-5`

- Pros: Fast response time (8.64 s).
- Cons: Low schema correctness (32.7%) under strict structural constraints.
- Verdict: Not recommended for complex interdependent JSON generation.

### 8. `gpt-4o`

- Pros: Broad general capability.
- Cons: Low correctness on rigid schema tasks (32.3%) with relatively high latency (20.13 s).
- Verdict: Prefer newer model families for strict programmatic output.

### 9. `qwen.qwen3-next-80b-a3b`

- Pros: General conversational utility.
- Cons: High latency (36.23 s) and low constraint adherence (27.1%).
- Verdict: Not suitable for strict JSON serialization workloads.

### 10. `bedrock-mantle-qwen.qwen3-next-80b-a3b-instruct`

- Pros: Significant latency improvement versus non-Mantle Qwen (11.44 s vs 36.23 s).
- Cons: Structural accuracy remains low (26.2%).
- Verdict: Speed improves, but schema compliance remains insufficient for strict serialization tasks.

### 11. `gpt-4o-mini`

- Pros: Lower-cost model tier.
- Cons: Lowest correctness in this benchmark (24.2%), with frequent schema failures.
- Verdict: Avoid for multi-variable, deeply constrained JSON generation.

---

## 6. Final Failure-Mode Analysis

Analysis of structural formatting failures, regex violations, and schema hallucinations across the benchmark dataset (`json_expert_merged_quality_individual.csv`) and run logs shows three recurring traps:

- Look-Ahead Math Trap: Models must output a correct root aggregate (`total_fleet_mass_kg`) that depends on values generated much later in nested structures.
- Algorithmic Prefix Trap: Instrument object keys must be dynamically derived from the instrument name using strict character clipping (for example, `Seismometer` -> `SEI-name`, `SEI-identifier`, `SEI-active`).
- Property Hallucination Trap: Models drift into near-synonym field names (for example, `orbit_parameters`) instead of exact required schema keys (for example, `orbital_parameters`).

### Failure Breakdown by Model Group

#### Group A: Top Performers (Minor Edge-Case Flaws)

1. `gpt-5-mini`
- Failure profile: No observed failures in this benchmark set.
- Interpretation: Large internal planning overhead behaves like a compiler pass that neutralizes math and key-derivation slips.

2. `bedrock-claude-opus-4-7-us(reasoning)`
- Failure profile: Rare look-ahead arithmetic drift.
- Example: `total_fleet_mass_kg=19901.0` while recomputed sum is `19902.0`.

3. `gpt-5.1-chat`
- Failure profile: Rare algorithmic prefix mis-targeting.
- Example: semantic shorthand prefixes like `IMG-` instead of strict clipped `IMA-`, and `GPR-` instead of `GRO-`.

4. `bedrock-mantle-openai.gpt-oss-120b`
- Failure profile: Schema key typo hallucination plus occasional prefix mismatch.
- Example: `orbit_parameters` instead of `orbital_parameters`, `perigege` instead of `perigee`, and prefix slips such as `SES` instead of `SEI`.

#### Group B: No-Reasoning Mid-Tier (Algorithmic Instability)

1. `bedrock-claude-sonnet-4-6-us(no_reasoning)`
- Failure profile: Systemic prefix mismatch under strict extraction rules.
- Example pattern: semantic/acronym shortcuts instead of deterministic clipping.

2. `bedrock-claude-opus-4-7-us(no_reasoning)`
- Failure profile: Context leakage and occasional syntax hard-crash.
- Example: extraneous commentary-like fields (for example, `_note_instruments_count`) and truncated JSON with unclosed strings.

#### Group C: Complete Failure Pattern (Schema Collapse)

1. `gpt-4o` and `bedrock-claude-haiku-4-5`
- Failure profile: persistent look-ahead sum errors and regex non-compliance.
- Example: incorrect fleet totals and fallback to generic keys (`name`, `identifier`, `active`) instead of dynamic prefixed keys.

2. `qwen.qwen3-next-80b-a3b` and `bedrock-mantle-qwen.qwen3-next-80b-a3b-instruct`
- Failure profile: semantic anchoring over mechanical rule execution.
- Example: semantically plausible but schema-invalid prefixes; recurring high regex violation counts.

3. `gpt-4o-mini`
- Failure profile: cascading validation failure across nesting, regex, and aggregate checks.
- Example: frequent violations of prefixed-key regex patterns and aggregate-weight hallucinations.

### Qwen3 Comparison: Native vs AWS Mantle

This benchmark includes two Qwen3 readings: direct/native and AWS Mantle-routed instruct.

| Variant | Correctness | Avg. Latency (s) | Input Tokens | Output Tokens | Total Tokens | Primary Failure Pattern |
| --- | --- | --- | --- | --- | --- | --- |
| `qwen.qwen3-next-80b-a3b` | 27.1% | 36.23 | 808 | 1,331 | 2,139 | Semantic anchoring, dynamic-prefix non-compliance |
| `bedrock-mantle-qwen.qwen3-next-80b-a3b-instruct` | 26.3% | 11.44 | 808 | 1,331 | 2,139 | Same semantic anchoring and regex drift |

#### Interpretation

- Latency improved substantially with AWS Mantle (36.23 s -> 11.44 s), an approximately 3.17x speedup.
- This corresponds to roughly a 68% latency reduction.
- Correctness did not improve meaningfully (27.1% -> 26.3%, delta -0.8 percentage points).
- Token usage stayed effectively identical (808 input, ~1331 output, ~2139 total), indicating the Mantle gain is primarily runtime acceleration rather than token-efficiency or reasoning-quality improvement.
- Net result: Mantle materially improves response speed for Qwen3, but does not resolve the core structural-compliance failure modes for this JSON benchmark.

### Engineering Takeaway

If a schema requires:
- root-level math computed from downstream generated entries, or
- dynamically formatted property names derived from runtime strings,

then models without an explicit or implicit reasoning/planning phase fail disproportionately under repeated load.

Left-to-right generation encourages early guessing of aggregate values before dependent rows are generated. Reasoning-capable models (for example, `gpt-5.1-chat` and `bedrock-claude-opus-4-7-us(reasoning)`) consistently reduce these classes of errors.

---

## 7. Key Findings and Recommendations

### Recommended Deployment Choices

- Best overall (correctness + latency): `gpt-5.1-chat`
- Highest correctness (offline/batch): `gpt-5-mini`
- Best Bedrock high-fidelity option: `bedrock-claude-opus-4-7-us(reasoning)`
- Best open-weight candidate: `bedrock-mantle-openai.gpt-oss-120b`

### Practical Safeguards for Lower-Ranked Models

1. Enforce JSON Schema validation after generation.
2. Apply runtime validators for aggregate math and dynamic prefix rules.
3. Use bounded retry and deterministic repair on failed payloads.

---

## 8. Conclusion

With AWS Mantle variants included, the benchmark now reflects 11 model variants and a clearer separation between reasoning-capable high-fidelity engines and lower-cost general-purpose models for strict JSON synthesis.

The dominant reliability differentiator is planning depth: models that can internally stage math, key derivation, and polymorphic constraints before emission achieve materially higher structural compliance.

---

## 9. References

- Prompt source: `.github/scripts/llm_perf/litellm_perf_prompts.py` (`REFERENCE_PROMPT_JSON_EXPERT`)
- Schema: `REFERENCE_PROMPT_JSON_EXPERT_SCHEMA` (same file)
- Custom validator: `validate_reference_prompt_json_expert_constraints()` (same file)
- Raw merged results: `.github/scripts/__perf_results__/json_expert_merged_quality_individual.csv`

