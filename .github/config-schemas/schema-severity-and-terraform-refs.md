# Environment comparison schema guide

This note explains how schema `severity`, `compare_mode`, output statuses, and
Terraform source references are used by the environment comparison tool.

The key principle is:

```text
Runtime compare uses Kubernetes snapshots and schema rules.
Terraform is used only as source evidence when schemas are created or reviewed.
```

Terraform references in schema files are metadata only. They must not change
comparison status, severity, fingerprints, ignore logic, or compare-mode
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
```

Runtime comparison logic lives in:

```text
.github/scripts/utilities/environment_compare.py
```

Important code areas:

```text
environment_compare.py:115   severity/status constants
environment_compare.py:957   fallback schema entry for keys without schema rules
environment_compare.py:990   schema registry loading
environment_compare.py:1033  schema entry lookup and defaults
environment_compare.py:1340  compare_mode dispatch
environment_compare.py:3928  compare command output generation
```

## Severity

`severity` defines how important a failed schema check is.

Common severities:

```yaml
severity: critical
severity: warning
severity: info
severity: ignore
```

How they are reported:

| Schema severity | Runtime status | Meaning |
| --- | --- | --- |
| `critical` | `critical` | Security, availability, or correctness issue that should block or require immediate review. |
| `warning` | `warning` | Meaningful difference that may be intentional but should be reviewed. |
| `info` | `info` | Informational difference, usually environment-specific or low risk. |
| `ignore` | `ignored` | Known generated/noisy difference, written to ignored findings instead of main findings. |

If a key has no schema entry, the tool uses this fallback:

```yaml
severity: warning
compare_mode: exact
required: true
review_needed: true
```

That fallback is intentionally conservative: unknown differences should not be
silently hidden.

## Output statuses

Comparison output can include these statuses:

```text
critical
warning
info
pass
ignored
```

Meaning:

| Status | Meaning |
| --- | --- |
| `critical` | A schema rule failed and the rule severity is `critical`. |
| `warning` | A schema rule failed and the rule severity is `warning`. |
| `info` | A schema rule failed or a difference exists, but the rule severity is `info`. |
| `pass` | A difference existed in raw source/target data, but the schema rule accepted it as valid. |
| `ignored` | A schema rule explicitly ignored the difference. |

Example:

```yaml
AURORA_ENDPOINT:
  severity: warning
  compare_mode: pattern
```

If source and target have different Aurora endpoints but both values match the
allowed pattern, the finding becomes `pass`.

## Compare modes

`compare_mode` tells the tool how to evaluate source and target values.

Supported modes:

```yaml
compare_mode: exact
compare_mode: template
compare_mode: pattern
compare_mode: policy
compare_mode: ignore
```

### exact

Use `exact` when the value must be identical across comparable environments.

Example:

```yaml
KC_DB_USERNAME:
  severity: critical
  compare_mode: exact
```

Use this for stable values where any difference is suspicious.

### template

Use `template` when the value may contain predictable environment-specific
tokens, such as environment names or domains.

Example:

```yaml
KC_DB_URL:
  severity: critical
  compare_mode: template
  env_tokens:
    - pattern: "(dev|devops|prod|demo)\\d{2,}"
      placeholder: "{ENV}"
```

The compare normalizes matching environment tokens before comparing the value.

### pattern

Use `pattern` when exact equality is too strict but the value must follow a
safe format.

Example:

```yaml
SMTP_PORT:
  severity: warning
  compare_mode: pattern
  pattern: "^\\d+$"
```

MinIO script ConfigMap keys use multiline-safe patterns because script bodies
can contain generated or credential-like material:

```yaml
add-svcacct:
  severity: warning
  compare_mode: pattern
  pattern: "^[\\s\\S]+$"
```

### policy

Use `policy` for validation rules such as secret strength or required
character classes.

Example:

```yaml
smtppassword:
  severity: critical
  compare_mode: policy
  policy:
    min_length: 12
    required_classes: [upper, lower, digit, special]
```

Important: policy validation for Secrets uses fingerprints only.

Secret fingerprints include safe metadata such as:

```text
length
contains uppercase
contains lowercase
contains digit
contains special character
```

Raw Secret values must never be decoded, printed, stored, or compared as
plaintext.

### ignore

Use `ignore` only for generated or irrelevant fields that should not affect
comparison results.

Example:

```yaml
release:
  severity: ignore
  compare_mode: ignore
  review_needed: false
```

This is appropriate for generated Helm release payloads.

## Schema coverage summary

Schema coverage tells reviewers how much of a comparison result was handled by
intentional schema rules versus fallback behavior.

The comparison summary can include:

```text
by_schema_rule
by_fallback
ignored_by_schema
pass_by_schema
review_needed
```

Meaning:

| Metric | Meaning |
| --- | --- |
| `by_schema_rule` | Findings classified by an explicit key-level schema rule. |
| `by_fallback` | Findings where no schema rule existed, so fallback warning/exact behavior was used. |
| `ignored_by_schema` | Findings suppressed by key-level `ignore` or resource-level generated-resource rules. |
| `pass_by_schema` | Raw differences or compared resources accepted by schema/rules. |
| `review_needed` | Findings that need human review, usually fallback or explicitly marked ambiguous rules. |

The most useful review signal is `by_fallback`. A high fallback count means the
component schema is still incomplete and should be expanded carefully.

## Resource-level ignore rules

Key-level rules live under:

```yaml
settings:
```

Resource-level rules live under:

```yaml
resource_rules:
```

Use resource-level rules only for whole Kubernetes resources that are confirmed
generated/noisy.

Example:

```yaml
resource_rules:
  - kind: Secret
    name_pattern: "^sh\\.helm\\.release\\.v1\\.minio\\.v\\d+$"
    compare_mode: ignore
    severity: ignore
    reason: Helm release revision secrets are generated metadata.
```

This suppresses source-only or target-only generated Helm revision Secrets from
the main findings and records them as ignored findings.

Another safe example:

```yaml
resource_rules:
  - kind: ConfigMap
    name_pattern: "^kube-root-ca\\.crt$"
    compare_mode: ignore
    severity: ignore
    reason: Kubernetes-generated root CA bundle differs per cluster.
```

Do not use resource-level ignore for real application resources such as:

```text
minio-credentials
keycloak-secret
application ConfigMaps
service account tokens used by the app
```

For real application Secrets and ConfigMaps, use key-level `settings` rules so
the tool can still validate expected keys and safe metadata.

## Key-level rules vs resource-level rules

Use key-level `settings` when:

```text
you need to validate a Secret key, ConfigMap key, password policy, format,
template, exact value, or a safe metadata pattern.
```

Use resource-level `resource_rules` when:

```text
the whole Kubernetes resource is generated metadata and should not appear as a
source-only or target-only finding.
```

If a resource contains both generated and meaningful data, do not ignore the
whole resource. Add key-level rules instead.

## Resource/path-based rules

The current safe implementation supports resource-level generated-resource
ignore rules. Generic schema-driven resource/path validation is still a design
item, not a broad runtime dependency.

The snapshot data already contains enough metadata to eventually support rules
for fields such as:

```text
Service type and ports
Ingress hosts and paths
Deployment image and replicas
PVC storageClass, accessModes, volumeMode, requested storage
```

A future schema shape could look like:

```yaml
resource_path_rules:
  - kind: Service
    name: minio
    path: ports[0].port
    compare_mode: exact
    expected: 9000
    severity: warning
```

That future implementation should be added carefully because resource/path rules
can easily become too strict if they hardcode generated values such as
`clusterIP`, concrete dynamic `nodePort`, pod names, PVC volume IDs, UIDs,
timestamps, or managed fields.

Until generic resource/path rules exist, the tool still compares several
resource-level fields through existing logic, including Services, Ingresses,
Deployments/StatefulSets, PVC phase, and resource presence.

## Terraform references

There are two metadata patterns:

```yaml
terraform_source_refs:
```

and:

```yaml
source_refs:
```

The rule-level alias below is also accepted when a schema author wants a more
explicit name:

```yaml
terraform_references:
```

`terraform_source_refs` is a top-level schema block. It explains the main
Terraform/IaC files used to understand the component.

Example:

```yaml
terraform_source_refs:
  - type: terraform
    file: aws/minio/variables.tf
    line: 195
    reason: minio_service_port defines the API service port.
```

`source_refs` is a per-rule block. It explains why a specific schema rule
exists.

`terraform_references` has the same rule-level meaning as `source_refs`. The
comparison tool normalizes both names into metadata-only references on the
finding/report output.

Example:

```yaml
rootPassword:
  severity: critical
  compare_mode: policy
  policy:
    min_length: 16
    required_classes: [upper, lower, digit]
  source_refs:
    - type: terraform
      file: aws/minio/minio-core.tf
      line: 60
      reason: rootPassword is populated from local.minio_root_password.
```

Terraform refs should include:

```text
type
file
line or line range when known
optional name
optional expression
short reason
```

Example using the explicit alias:

```yaml
KC_HOSTNAME:
  severity: warning
  compare_mode: template
  terraform_references:
    - file: aws/keycloak/keycloak-core.tf
      line: 145
      line_end: 150
      reason: ALB listener rule builds the Keycloak hostname/path.
      expression: var.environment_name
```

Do not invent Terraform references. If the source line is not clear, leave the
rule without a Terraform ref or add a note explaining the missing evidence.

## What Terraform refs must not do

Terraform refs are only for debugging and review.

They must not affect:

```text
comparison status
severity
fingerprints
ignore rules
exact/template/pattern/policy matching
comparison.json format
comparison.md format
runtime compare command arguments
```

Runtime compare must not require Terraform files.

If a schema-backed finding has references, report output includes them so a
developer can trace the rule back to Terraform/OpenTofu:

```text
comparison.json: schema_check.terraform_references
comparison.md: Schema References table
comparison_findings.csv: terraform_references column
```

Malformed reference metadata is ignored safely and must not crash comparison.

In other words, this is allowed:

```text
schema.yaml contains Terraform file and line references
```

This is not allowed:

```text
compare command reads Terraform files at runtime
comparison output adds a Terraform validation section
runtime compare requires --terraform-root
```

## MinIO examples

MinIO schema:

```text
.github/config-schemas/minio.schema.yaml
```

Important rules:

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

```yaml
rootPassword:
  severity: critical
  compare_mode: policy
  policy:
    min_length: 16
    required_classes: [upper, lower, digit]
```

Reason:

```text
Validate MinIO root password strength using fingerprint metadata only.
```

```yaml
add-user:
  severity: warning
  compare_mode: pattern
  pattern: "^[\\s\\S]+$"
```

Reason:

```text
The ConfigMap value is a script body. It may contain credential-like material,
so exact comparison is too strict and raw values should not be reported.
```

```yaml
ca.crt:
  severity: ignore
  compare_mode: ignore
```

Reason:

```text
Kubernetes generates kube-root-ca.crt per cluster.
```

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

Important rules:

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

```yaml
AURORA_ENDPOINT:
  severity: warning
  compare_mode: pattern
```

Reason:

```text
Aurora endpoint differs per environment, so validate safe structure rather
than exact value.
```

```yaml
smtppassword:
  severity: critical
  compare_mode: policy
  policy:
    min_length: 12
    required_classes: [upper, lower, digit, special]
```

Reason:

```text
SMTP password is security-sensitive. Validate strength via fingerprint only.
```

The latest Keycloak comparison used this rule and reported a real
`smtppassword` policy issue without exposing the secret value.

## Schema generation and bootstrap

Schema templates are generated by the schema bootstrap/generation path in
`environment_compare.py`.

Relevant areas:

```text
environment_compare.py:56    CLI usage example for generate-schema-template
environment_compare.py:3686  generated schema YAML body writes settings
environment_compare.py:3691  generated rule severity
environment_compare.py:3692  generated rule compare_mode
environment_compare.py:4329  Terraform alignment context is used by schema bootstrap/generation path
```

This is separate from runtime compare:

```text
environment_compare.py:3928  cmd_compare runtime path
```

The runtime compare path writes:

```text
comparison.json
comparison_internal_raw.json
comparison_findings.csv
comparison_ignored.json when ignored findings exist
comparison.md
```

It must not add Terraform validation output.

## Practical rule selection guide

Use `critical` when:

```text
the value affects security, credentials, database connection, auth behavior,
TLS/private keys, or service availability.
```

Use `warning` when:

```text
the value matters but may intentionally differ by environment.
```

Use `info` when:

```text
the value is useful context but not usually actionable.
```

Use `ignore` when:

```text
the field is generated, noisy, and confirmed not to represent desired config.
```

Use `exact` when:

```text
source and target should be identical.
```

Use `template` when:

```text
only predictable environment tokens should differ.
```

Use `pattern` when:

```text
format matters, but exact value can differ.
```

Use `policy` when:

```text
security or format policy can be checked from safe metadata.
```

Use `ignore` when:

```text
the difference should be excluded from main findings.
```

## Review checklist

Before adding or changing a schema rule, check:

```text
Is this value stable enough for exact comparison?
Is this value environment-specific but predictable?
Is this value generated by Kubernetes, Helm, or Terraform?
Is this value sensitive?
Can it be validated safely by fingerprint or metadata?
Is there Terraform/IaC evidence for the intended behavior?
Can we include file and line references?
Are we avoiding hardcoded environment names, NodePorts, ClusterIPs, UIDs,
timestamps, pod names, volume IDs, and generated metadata?
```

If the answer is unclear, prefer a conservative rule plus notes/open questions
rather than hiding the finding with `ignore`.
