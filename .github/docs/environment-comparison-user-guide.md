# Environment Comparison — User Guide for Compare Modes and Outputs

This guide explains how to read outputs from `environment_compare.py` and `.github/workflows/environment_comparison.yml` when comparing Kubernetes snapshots between environments.

## Scope of comparison

Only Kubernetes runtime resources are compared:
Deployments, StatefulSets, Pods, Services, Endpoints, Ingresses, ConfigMaps, Secrets, HPAs, PVCs.

- Secret values are never logged or stored in plaintext. Only fingerprint metadata is used (`_type`, `length`, `classes`).
- Sensitive ConfigMap keys can also be fingerprinted.
- If a setting is not listed in schema, fallback applies:
  `severity: warning`, `compare_mode: exact`, `review_needed: true`.

## End-to-end flow

1) `snapshot` collects source and target snapshots.
2) `compare` loads schema registry (`.github/config-schemas/*.schema.yaml`) and comparison rules.
3) Internal comparison result is created and converted to user-facing output.
4) Workflow uploads:
   - `comparison.json` (user-facing JSON),
   - `comparison.md` (human-readable markdown),
   - `comparison_findings.csv` (table export),
   - `comparison_ignored.json` (if ignore-mode findings exist).

## Output files and structure

### `comparison.json`

This is the user-facing JSON grouped by status buckets:
`critical`, `warning`, `info`, `ignored`, `review_needed`, `pass`.

Typical finding fields:

- `status`
- `difference_types`
- `message`
- `resource.kind`, `resource.name`
- `schema_check.compare_mode`
- `schema_check.severity`
- `schema_check.required`
- `schema_check.review_needed`
- `source` / `target` with `environment`, `present`, `observation`

### `comparison.md`

Human-readable report with:

- status counts,
- component-level findings table (`difference types`, `resource`, `key`, `message`, `source/target observation`).

### `comparison_findings.csv`

Flat export from internal finding data with columns such as:
`finding_id`, `component`, `severity`, `difference_type`, `compare_mode`, `source_env`,
`target_env`, `resource_type`, `resource_name`, `key`, `difference_types`,
`value_redacted`, `how_to_check_source`, `how_to_check_target`, and others.

## Compare modes

### `exact`

String equality check (`str(value)`), with `safe_value` hash fallback support.

- Use when exact match is required.
- If key is not in schema, fallback mode is `exact`.

### `template`

Preprocess values with `env_tokens` substitutions before comparison:

`pattern` → `placeholder`.

- Example from `comparison.json`: `CLIENT_ALIAS`, `AURORA_ENDPOINT` use `compare_mode: "template"`.

### `pattern`

Validate each side independently against a regex.

- Focus is schema compliance, not direct equality.
- Example in schema: `SMTP_PORT`, `KC_LOG_LEVEL`, `keycloakuser`.

### `policy`

Compare fingerprints/validation status rather than raw value or exact equality.

Per environment, checks include:
- `min_length` / `max_length`
- `required_classes`: `upper`, `lower`, `digit`, `special`

Example:
- `keycloakpassword`, `psqlpassword`, `smtppassword` are `compare_mode: "policy"` and currently marked as `difference_types: ["environment_mismatch","schema_mismatch"]` in provided results.

### `ignore`

Ignored findings are moved out of main buckets to ignored section and optionally written to `comparison_ignored.json`.

- Example: `ca.crt` from `kube-root-ca.crt` is `compare_mode: "ignore"` with `status: ignored`.

## Interpreting `difference_types`

User-facing `difference_types` list includes:

- `environment_mismatch`
- `schema_mismatch`
- `missing_required`
- `source_only`
- `target_only`
- `pass` (internal internal type representation)

Examples:
- `["environment_mismatch","schema_mismatch"]` means value mismatch plus schema/policy rule mismatch.
- `["environment_mismatch","missing_required","target_only"]` means required value appears only in target environment and is considered missing in source by schema.

## `review_needed` meaning

`review_needed: true` indicates manual validation is requested.

- Such findings are placed into `review_needed` bucket in `comparison.json`.
- This comes from schema rule `review_needed: true` or missing schema match.

## What is visible in the provided artifacts

### Concrete examples from your files

From `comparison (10).json`:

- `keycloakpassword` (`compare_mode: policy`, `status: critical`, `difference_types: ["environment_mismatch","schema_mismatch"]`)
- `psqlpassword` (`compare_mode: policy`, `status: critical`, `difference_types: ["environment_mismatch","schema_mismatch"]`)
- `smtppassword` (`compare_mode: policy`, `status: critical`, `difference_types: ["environment_mismatch","schema_mismatch"]`)

From `comparison_findings (11).csv`:

- `AURORA_ENDPOINT` (`compare_mode: template`, `difference_types = environment_mismatch`)
- `CLIENT_ALIAS` (`compare_mode: template`, `difference_types = environment_mismatch`)

From `comparison_ignored (2).json`:

- `ca.crt` in `kube-root-ca.crt` (`compare_mode: ignore`, `status: ignored`)

From `comparison.json` info bucket:

- `dynatrace-bootstrapper-certs`, `dynatrace-bootstrapper-config` show `missing_required + target_only`.

## About `Compression`

In the current artifact set (`comparison (10).json`, `comparison.md`,
`comparison_findings (11).csv`, `comparison_ignored (2).json`, `source_snapshot (10).json`,
`target_snapshot (10).json`) no setting key/value named `Compression`/`compression` was found.

If you share the `Compression` JSON file (or its content), I can evaluate it directly using the same rule set and include precise examples.

## Source of truth

- Comparison engine: `.github/scripts/utilities/environment_compare.py`
- Workflow: `.github/workflows/environment_comparison.yml`
- Rules/schemas: `.github/config-schemas/*.schema.yaml`
