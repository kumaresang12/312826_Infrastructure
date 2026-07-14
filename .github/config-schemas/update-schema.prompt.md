# Update environment-comparison schema

Update an existing YAML schema using repository source and the schema contract, keeping Terraform/OpenTofu references as documentation metadata only. Preserve the five supported modes: `exact`, `template`, `pattern`, `policy`, and `ignore`. Use only dummy values in examples and never embed a live snapshot.

For Secrets, retain only metadata checks: resource presence, name, namespace, type, key names, and expected-key presence. Do not add Secret values, decoded base64 data, hashes, HMAC, fingerprints, digests, key IDs, lengths, character classes, or Secret value comparison. `policy` is permitted only for non-secret safe structural data.
