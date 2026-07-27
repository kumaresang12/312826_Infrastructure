# Create environment-comparison schema

Create a YAML schema from repository manifests and Terraform/OpenTofu source files only. Use dummy examples in explanatory text. Terraform references are documentation metadata only and must never be read by the runtime comparator.

Include only the modes `exact`, `template`, `pattern`, `policy`, and `ignore`. Use `policy` only for safe structural values such as an allow-list or regex. For every Kubernetes Secret, specify only resource presence, name, namespace, type, key list, and expected-key presence.

Never include Secret values, decoded base64 data, hashes, HMAC, fingerprints, digests, key IDs, value length, character classes, comparisons of Secret values, or live snapshot content.
