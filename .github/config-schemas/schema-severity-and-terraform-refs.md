# Environment comparison schema guide

For a non-technical overview of why the workflow exists, how to start a run,
and how to interpret the result artifacts, see the
[Environment Comparison user guide](../../docs/environment-comparison-user-guide.md).

This note defines the schema controls used by the environment comparison tool
and explains how Terraform/OpenTofu references are used during schema creation.

Main principle:

```text
Runtime compare uses Kubernetes snapshots and schema rules only.
Terraform/OpenTofu is source evidence for schema creation/review, not a runtime
validator.
```

Terraform references in schema files are metadata only. They must not change
comparison status, severity, Secret value handling, ignore logic, or compare-mode
matching.

## Main files

Schema files live under:

```text
.github/config-schemas/<component>.schema.yaml
```

Current component examples:

```text
.github/config-schemas/keycloak.schema.yaml
.github/config-schemas/minio.schema.yaml
.github/config-schemas/redis.schema.yaml
```

Runtime comparison logic lives in:

```text
.github/scripts/utilities/environment_compare.py
```

Important code areas:

```text
severity/status constants
SCHEMA_DEFAULT_ENTRY for keys without schema rules
load_schema_registry for schema loading
get_schema_entry for schema entry lookup and defaults
run_compare_mode for compare_mode dispatch
cmd_compare for runtime comparison output generation
```

## Four key control flags

Each schema rule is controlled mainly by these four flags:

```yaml
severity: warning
compare_mode: exact
required: true
review_needed: false
```

| Flag | Definition | Use case | Runtime impact |
| --- | --- | --- | --- |
| `severity` | Impact when validation fails or a required item is missing. | Fine control of reporting from `ignore` to `critical`. | Controls finding status. |
| `compare_mode` | How the value is compared or validated. | Avoid false mismatches for env-specific values such as hosts, URLs, passwords, generated IDs. | Selects exact/template/pattern/policy/ignore logic. |
| `required` | Whether the key/resource is expected to exist. | Values defined by Terraform/IaC should normally be required. | Missing required items are reported; optional missing items are suppressed/downgraded. |
| `review_needed` | Human-in-the-loop marker for uncertain schema entries. | GenAI schema bootstrap can flag rules where Terraform/examples are not enough. | Metadata/reporting only; it must not change matching or severity by itself. |

Recommended generation guidance:

```text
If Terraform/IaC defines the key/value/resource, set required: true.
If it is only observed in live environment config and not confirmed by IaC,
either set required: false or review_needed: true depending on risk.
```

Examples for GenAI severity guidance:

| Value type | Suggested severity |
| --- | --- |
| Passwords, tokens, DB credentials, private keys, auth settings | `critical` |
| Service ports, image tags, ingress paths, storage settings, important app config | `warning` |
| Descriptions, labels, low-risk metadata | `info` |
| Confirmed generated metadata such as Helm release payloads or kube root CA bundles | `ignore` |

## Fallback behavior

If a key has no schema entry, the tool uses this conservative fallback:

```yaml
severity: warning
compare_mode: exact
required: false
review_needed: true
```

This does not mean Terraform proved that the key is required. It means the
tool found an unknown live difference and should not silently hide it. The
fallback keeps the item visible as a warning, but marks `required: false`
because the key has not been confirmed as Terraform/IaC-defined. A schema
author should review the fallback finding and decide whether to add an explicit
rule, mark it required, leave it optional, or ignore it as confirmed generated
noise.

## Redis follow-up/resource-path checks

Runtime follow-up checks that are currently enforced in comparator code:

- `StatefulSet` resource `redis` should reference `serviceName: redis-headless`
  in both environments.
- `redis-headless` `Service` must exist in both snapshots whenever it is used by the
  Redis `StatefulSet`; if missing, treat as warning (not critical) when pods are healthy.
- `Service` `redis` should remain `ClusterIP` and expose `6379/TCP` with
  `targetPort: 6379`.
- `data-redis-0` PVC contract should be validated:
  - `storageClassName: gp3-encrypted`
  - `storage: 5Gi` request
  - `ReadWriteOnce` access mode
  - `volumeMode: Filesystem`

These rules are intentionally represented as a runtime contract instead of simple schema
entries so that structural drift can be validated without adding strict value comparisons
inside schema modes.

Missing required values use this severity rule:

```text
missing status = max(warning, schema severity)
```

Examples:

| Rule severity | Missing required status |
| --- | --- |
| `critical` | `critical` |
| `warning` | `warning` |
| `info` | `warning` |
| `ignore` | `warning` unless the rule uses `compare_mode: ignore` |

`review_needed` does not increase severity. It is a reviewer signal only.

## Output statuses

Comparison output can include:

```text
critical
warning
info
pass
ignored
```

| Status | Meaning |
| --- | --- |
| `critical` | A schema rule failed and the rule severity is `critical`. |
| `warning` | A schema rule failed, a required item is missing, or fallback exact comparison found an unknown difference. |
| `info` | A low-risk difference exists and the schema severity is `info`. |
| `pass` | A raw difference existed, but the schema rule accepted it as valid. |
| `ignored` | A schema rule explicitly ignored the difference. |

## Compare modes

Supported compare modes:

```yaml
compare_mode: exact
compare_mode: template
compare_mode: pattern
compare_mode: policy
compare_mode: ignore
```

### exact

Use `exact` when the value must be identical across comparable environments.

```yaml
KC_DB_USERNAME:
  severity: critical
  compare_mode: exact
```

### template

Use `template` when values may contain predictable environment-specific tokens
but should otherwise have the same structure.

Example:

```text
source: https://devops18.example.internal/keycloak
target: https://adobe.example.internal/keycloak
```

With this template rule:

```yaml
KC_HOSTNAME:
  severity: warning
  compare_mode: template
  env_tokens:
    - pattern: "^[^.]+"
      placeholder: "{ENV_HOST}"
```

both values normalize to:

```text
https://{ENV_HOST}.example.internal/keycloak
```

and pass only if the rest of the value still matches.

Use `template` when the relation between source and target matters after
approved environment-specific parts are normalized.

### pattern

Use `pattern` when exact equality is too strict, but each value must follow a
safe format. Unlike `template`, `pattern` validates source and target
independently. It does not require both values to normalize to the same string.

Example:

```yaml
SMTP_PORT:
  severity: warning
  compare_mode: pattern
  pattern: "^\\d+$"
```

Another example:

```yaml
REDIS_HOST:
  severity: warning
  compare_mode: pattern
  pattern: "^[a-z0-9.-]+\\.svc\\.cluster\\.local$"
```

This can accept different hostnames as long as each hostname is valid.

Use Terraform/IaC evidence to decide whether a domain or hostname part is a
constant, a variable, or generated. Do not infer a fixed root domain from only
two environment examples if Terraform shows the domain is configurable.

### policy

Use `policy` only for safe, non-secret structural rules such as an allow-list
or a regex.

```yaml
FEATURE_FLAG:
  severity: warning
  compare_mode: policy
  policy:
    allowed_values: [enabled, disabled]
```

Secrets have a metadata-only contract: the comparator may retain resource
presence, name, namespace, type, key names, and expected-key presence. It
never decodes, stores, logs, uploads, derives metadata from, or compares a
Secret value. This forbids hashes, HMAC, fingerprints, digests, key IDs,
length, character classes, and Secret-value policy validation.

## Runtime rules and OPA collection

`runtime_rules` is a generic schema section for structural Kubernetes
contracts. Every rule declares `id`, `kind`, `operator`, `severity`,
`required`, and `source_refs`; the comparator emits one finding per failed
rule and attaches those source references. Supported operators are
`resource_exists`, `field_matches`, `annotation_shape`, `key_present`,
`containers_present`, `container_tokens`, `env_matches`, `container_port`,
`http_probe`, `container_mount`, `volume`, `service_contract`, and
`secret_metadata`. An unknown operator or field is a schema-validation error,
not a silently ignored rule. Optional rules do not require an absent resource,
but validate it when it exists.

OPA is collected structurally: only the OPA deployment's ServiceAccount is
included; the IRSA annotation is represented as a safe shape; command and
arguments are retained only as allow-listed structural tokens for `opa` and
`bundle-sync`; and plain environment values are collected only for
`BUNDLE_S3_URI`, `AWS_REGION`, and `SYNC_INTERVAL_SECONDS`. Secret-backed
environment variables retain only `secret_ref_present: true`; neither the
referenced Secret name nor key is recorded. Other components do not receive
these OPA runtime fields.

Run `validate_schema()` for every schema before use. It rejects legacy
Secret-derived policy fields and unsupported runtime-rule fields. Start new
schemas from `component.schema.template.yaml`; use the static
`create-schema.prompt.md` and `update-schema.prompt.md` with dummy data only.

### ignore

Use `ignore` only for generated or irrelevant fields that should not affect
comparison results.

```yaml
release:
  severity: ignore
  compare_mode: ignore
  review_needed: false
```

Do not use `ignore` to hide real application config drift.

`compare_mode: ignore` means the tool does not compare the value, does not
evaluate `pattern`, `template`, or `policy`, and does not emit a finding. The
rule severity should be `ignore` because there is no comparison result to rank.

## Key-level rules vs resource-level rules

Key-level rules live under:

```yaml
settings:
```

Use key-level `settings` when validating a specific Secret key, ConfigMap key,
password policy, exact value, template, pattern, or metadata-safe rule.

Resource-level rules live under:

```yaml
resource_rules:
```

Use resource-level `resource_rules` when the whole Kubernetes resource is
confirmed generated metadata and should be skipped before source-only or
target-only findings are reported.

If a resource contains both generated and meaningful data, do not ignore the
whole resource. Add key-level rules instead.

## Resource-level ignore rules

Example:

```yaml
resource_rules:
  - kind: Secret
    name_pattern: "^sh\\.helm\\.release\\.v1\\.minio\\.v\\d+$"
    compare_mode: ignore
    severity: ignore
    reason: Helm release revision secrets are generated metadata.
```

The `name_pattern` is a selector for the Kubernetes resource name, not a value
comparison pattern. It is necessary even with `compare_mode: ignore` because it
limits the skip to a safe generated-resource scope.

This is safe:

```text
Ignore Secret/sh.helm.release.v1.minio.v3
```

This would not be safe:

```text
Ignore every Secret in namespace minio
```

Another safe example:

```yaml
resource_rules:
  - kind: ConfigMap
    name_pattern: "^kube-root-ca\\.crt$"
    compare_mode: ignore
    severity: ignore
    reason: Kubernetes-generated root CA bundle differs per cluster.
```

Do not resource-ignore real application resources such as:

```text
minio-credentials
keycloak-secret
redis-secret
application ConfigMaps
service account tokens used by the app
```

## Schema coverage summary

Schema coverage tells reviewers how much of a comparison result was handled by
intentional schema rules versus fallback behavior.

| Metric | Meaning |
| --- | --- |
| `by_schema_rule` | Findings classified by an explicit key-level schema rule. |
| `by_fallback` | Findings where no schema rule existed, so fallback behavior was used. |
| `ignored_by_schema` | Findings suppressed by key-level `ignore` or resource-level ignore rules. |
| `pass_by_schema` | Raw differences accepted by schema rules. |
| `review_needed` | Fallback findings or explicit rules marked `review_needed: true`. |

A high `by_fallback` count means the component schema is incomplete and should
be expanded carefully.

## Terraform references

Terraform references are metadata for debugging and review.

Top-level references:

```yaml
terraform_source_refs:
  - type: terraform
    file: aws/minio/variables.tf
    line: 195
    reason: minio_service_port defines the API service port.
```

Rule-level references:

```yaml
rootPassword:
  severity: critical
  compare_mode: exact
  notes: Secret metadata-only: verify resource type and expected key presence.
  source_refs:
    - type: terraform
      file: aws/minio/minio-core.tf
      line: 60
      reason: rootPassword is populated from local.minio_root_password.
```

The explicit alias below is also accepted at rule level:

```yaml
terraform_references:
```

References should include file, line or line range when known, and a short
reason. Do not invent references if the source line is unclear.

Terraform references must not affect:

```text
comparison status
severity
Secret-derived data
ignore rules
exact/template/pattern/policy matching
runtime compare command arguments
```

Runtime compare must not require Terraform files and must not add a Terraform
validation section to comparison output.

## MinIO examples

MinIO schema:

```text
.github/config-schemas/minio.schema.yaml
```

Important rules are separated below so each reason belongs to exactly one rule.

### MinIO root user

```yaml
rootUser:
  severity: warning
  compare_mode: pattern
  pattern: "^[A-Za-z0-9._-]+$"
```

Reason:

```text
Validate username format only. Do not hardcode an environment-specific value.
```

### MinIO root password

```yaml
rootPassword:
  severity: critical
  compare_mode: exact
  notes: Secret metadata-only: check the rootPassword key is present.
```

Reason:

```text
Verify only the Secret resource metadata and the rootPassword key name. The
password value and all derived properties are unavailable to the comparator.
```

### MinIO user bootstrap script

```yaml
add-user:
  severity: warning
  compare_mode: pattern
  pattern: "^[\\s\\S]+$"
```

Reason:

```text
The ConfigMap value is a script body. It may contain credential-like material,
so exact comparison is too strict. Report output must use safe metadata only
and must not expose raw script bodies.
```

### Kubernetes generated CA ConfigMap

```yaml
ca.crt:
  severity: ignore
  compare_mode: ignore
```

Reason:

```text
Kubernetes generates kube-root-ca.crt per cluster.
```

### Helm release payload

```yaml
release:
  severity: ignore
  compare_mode: ignore
```

Reason:

```text
Helm release secret payload is generated metadata and differs by revision.
```

## Keycloak examples

Keycloak schema:

```text
.github/config-schemas/keycloak.schema.yaml
```

### Keycloak database URL

```yaml
KC_DB_URL:
  severity: critical
  compare_mode: template
```

Reason:

```text
The database URL is critical, but contains predictable environment-specific
tokens.
```

### Aurora endpoint

```yaml
AURORA_ENDPOINT:
  severity: warning
  compare_mode: pattern
```

Reason:

```text
Aurora endpoint differs per environment, so validate safe structure rather than
exact value.
```

### SMTP password

```yaml
smtppassword:
  severity: critical
  compare_mode: exact
  notes: Secret metadata-only: check the smtppassword key is present.
```

Reason:

```text
SMTP password is security-sensitive. Validate only Secret presence, type, and
the smtppassword key name.
```

## Practical rule selection checklist

Before adding or changing a schema rule, check:

```text
Is this value stable enough for exact comparison?
Is this value environment-specific but predictable?
Is this value generated by Kubernetes, Helm, or Terraform?
Is this value sensitive?
Can it be validated using only safe structural metadata?
Is there Terraform/IaC evidence for the intended behavior?
Can we include file and line references?
Are we avoiding hardcoded environment names, NodePorts, ClusterIPs, UIDs,
timestamps, pod names, volume IDs, and generated metadata?
```

If the answer is unclear, prefer a conservative rule with `review_needed: true`
rather than hiding the finding with `ignore`.
