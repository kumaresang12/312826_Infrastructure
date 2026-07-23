# Environment Comparison - User Guide

## Why we use this workflow

When a new environment is deployed or changed, we need a quick way to answer a
simple question:

> Does the target environment contain the expected Kubernetes application
> configuration compared with a trusted reference environment?

The Environment Comparison workflow checks this automatically. It reduces the
need to inspect every namespace and Kubernetes resource manually after a
deployment. It highlights meaningful configuration drift and separates it from
expected environment-specific differences and platform-generated Kubernetes
resources.

It is a configuration and deployment-contract check. It is **not** a
functional, performance, load, or end-to-end integration test.

## What the workflow checks

For each selected component, the workflow collects a Kubernetes snapshot from
the source environment and the target environment. It then compares the
snapshots using the component's checked-in schema.

Depending on the component, the schema can check items such as:

- required namespaces, Deployments, StatefulSets, Services, and PVCs;
- ports, Service selectors, workload wiring, probes, and security settings;
- required ConfigMaps and configuration keys;
- resource requests, limits, storage, images, and replica counts;
- required Kubernetes Secret names, types, and key names.

The workflow does **not** collect, compare, display, hash, or derive Kubernetes
Secret values. Secret checks are metadata-only.

## When to run it

Run Environment Comparison when:

- a new environment has been deployed;
- a component was upgraded or reconfigured;
- you want to compare two environments before handover or release;
- a reported configuration issue needs confirmation;
- a new environment should be checked against an agreed baseline.

Choose the source environment carefully. It should be the environment that
represents the expected configuration. For example, if `dev01` is old, a newer
validated environment such as `adobe` may be a better reference for another
new environment.

## How to run it

1. Open the **Environment Comparison** workflow in GitHub Actions.
2. Select **Run workflow**.
3. Enter the reference environment in `source_environment`.
4. Enter the environment to check in `target_environment`.
5. Choose the component scope in `component`.
6. Start the workflow and open the completed run.

Examples:

```text
source_environment: dev01
target_environment: adobe
component: timescaledb
```

Compare two components in one run:

```text
source_environment: dev01
target_environment: adobe
component: kafka,milvus
```

Compare every supported Environment Comparison component:

```text
source_environment: adobe
target_environment: banking
component: all
```

`all` means all components registered in Environment Comparison that are
applicable to both environments according to the checked-in environment
component profiles. It does not compare arbitrary platform namespaces in the
cluster. Components intentionally absent from one environment are shown in a
separate **Not compared by environment profile** section and do not affect the
severity totals.

## What happens during a run

The workflow performs these steps for both source and target environments:

1. Validates the selected environments and component input.
2. Uses the selected GitHub Environment to authenticate to AWS with OIDC.
3. Configures access to the corresponding EKS cluster.
4. Temporarily allows the GitHub runner IP to access the EKS API.
5. Collects the Kubernetes snapshot.
6. Removes the runner IP from the EKS allow-list, even if an earlier step fails.
7. Compares both snapshots using the component schemas.
8. Uploads the result artifacts.

If a run fails before snapshot collection, for example during OIDC or EKS
access setup, it is an AWS identity, account mapping, or cluster-access issue.
It is not a comparison finding.

## How to read the result

The GitHub Actions summary and Markdown report show an overview table like:

| Component | Critical | Warning | Info | Pass | Ignored | Affected areas |
|---|---:|---:|---:|---:|---:|---|
| kafka | 0 | 2 | 0 | 18 | 0 | kubernetes_workload: 2 |
| milvus | 0 | 1 | 0 | 24 | 0 | configmap_values: 1 |

The status meanings are:

| Status | Meaning | Expected action |
|---|---|---|
| `critical` | A required application contract is missing or invalid. This can prevent a component from starting, storing data, or being reached. | Investigate before handover or release. |
| `warning` | A visible difference that may be intentional, such as sizing, tuning, image, endpoint, or optional rollout drift. | Review and confirm whether it is expected. |
| `info` | A low-risk difference, usually target-only metadata or a non-blocking observation. | Review if useful. |
| `pass` | A schema check passed. | No action needed. |
| `ignored` | Known generated or platform noise, such as Kubernetes CA bundles, Dynatrace metadata, Pods, or Helm state. | No action needed. |

A warning is not automatically an error. The detailed finding explains the
affected resource, the comparison rule, and the source and target observation.

## Result artifacts

Each run uploads an `environment-comparison-report` artifact.

For one component, it contains:

- `source_snapshot.json` and `target_snapshot.json`;
- `comparison.json` - machine-readable result;
- `comparison.md` - human-readable result;
- `comparison_findings.csv` - spreadsheet-friendly finding list.

For multiple components or `all`, it contains:

- `source_snapshot_all.json` and `target_snapshot_all.json`;
- `comparison_all.json`;
- `comparison_all.md` with an overview table and component details;
- `comparison_findings.csv` containing findings for the whole selected scope.

Start with the GitHub Actions summary or Markdown report. Use the JSON and CSV
only when you need detailed filtering, automation, or investigation evidence.

## Components currently supported

- Redis
- MinIO
- Keycloak
- LiteLLM
- OPA
- TimescaleDB
- Milvus
- Kafka
- Temporal
- Integration Hub
- Enterprise Memory
- SecGov

SecGov is one logical component with multiple application namespaces. Its
findings are shown separately by namespace so that each audit service can be
reviewed clearly.

## What to do after a finding

1. Open the detailed finding in the Markdown report, JSON, or CSV.
2. Check whether the difference is an expected environment-specific decision.
3. For a `critical` finding, confirm the resource exists and matches the
   application deployment contract.
4. For an expected warning, record the reason or update the schema only when
   the intended contract has changed for all relevant environments.
5. Do not change a schema simply to hide an unexplained critical finding.

## More technical information

This guide explains how to use the workflow. Schema authors and maintainers can
use the technical documentation and reusable prompts:

- [Schema severity and Terraform reference guide](../.github/config-schemas/schema-severity-and-terraform-refs.md)
- [Create schema prompt](../.github/config-schemas/create-schema.prompt.md)
- [Update schema prompt](../.github/config-schemas/update-schema.prompt.md)
