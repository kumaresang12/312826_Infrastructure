# EKS Runtime Diagnostics

## Purpose

A reusable, **read-only** runtime diagnostics tool that inspects RIAI EKS demo environments and reports **OK / WARNING / CRITICAL** findings.

Designed for `demo01` and `demo02` environments. Can be extended to any RIAI EKS cluster.

**All operations are strictly read-only** — no `kubectl apply/delete/patch/edit/scale/rollout restart` commands are used.

---

## Prerequisites

| Requirement | Details |
|---|---|
| Python | 3.10+ (stdlib only — no pip dependencies) |
| kubectl | Configured with access to the target EKS cluster |
| AWS CLI v2 | For AWS-specific checks (EKS metadata, subnets, CloudWatch) |
| Cluster access | `aws eks update-kubeconfig` must have been run, or context manually set |

---

## How to Run

### Local — demo01

```bash
python .github/scripts/diagnostics/eks_runtime_diagnostics.py \
    --env demo01 \
    --cluster demo01-riai-eks \
    --region us-east-1 \
    --domain https://demo01.riai-le.accenture.com
```

### Local — demo02

```bash
python .github/scripts/diagnostics/eks_runtime_diagnostics.py \
    --env demo02 \
    --cluster demo02-riai-eks \
    --region us-east-1 \
    --domain https://demo02.riai-le.accenture.com
```

### Via GitHub Actions

EKS Runtime Diagnostics is integrated into the **All AWS Check Availability Workflow**.

1. Go to **Actions** → **All AWS Check Availability Workflow** → **Run workflow**
2. Set the **Target Environment** (e.g. `demo01` or `demo02`)
3. Enable **Run EKS Runtime Diagnostics** (`run_eks_diagnostics = true`)
4. Optionally disable individual component checks if you only want diagnostics
5. Click **Run workflow**

The diagnostics report will appear in:
- The workflow **Step Summary** under "EKS Runtime Diagnostics"
- A downloadable artifact: `eks-diagnostics-<env>-<run_number>`

### Additional CLI Options

| Flag | Description |
|---|---|
| `--skip-aws` | Skip AWS API calls (useful without AWS credentials) |
| `--skip-external` | Skip external HTTP health checks |
| `--json-only` | Output only JSON to stdout (for CI integration) |
| `--output-dir <path>` | Custom output directory for reports |

---

## What It Checks

| # | Section | What is checked |
|---|---|---|
| A | Cluster Access | Current kubectl context, API connectivity, context vs target cluster match |
| B | Nodes / Metrics | Node readiness, MemoryPressure/DiskPressure/PIDPressure, metrics-server, `kubectl top` |
| C | Pods / Deployments | CrashLoopBackOff, ImagePullBackOff, ErrImagePull, Pending, Failed, Error, OOMKilled, ContainerCreating; degraded deployments |
| D | Events | Recent warning events, top reasons, affected namespaces |
| E | Services / Endpoints / Ingress | Service count, empty endpoints (with allowlist), EndpointSlices, ingress resources |
| F | Monitoring Stack | metrics-server, amazon-cloudwatch pods, dynatrace pods, Container Insights log groups |
| G | External Health | HTTP checks against canvas-backend, canvas-web, tools, enterprise-memory, integration-hub |
| H | AWS/EKS Metadata | `aws eks describe-cluster`, `list-nodegroups` (with retry for flaky connections) |
| I | Subnet/IP Capacity | Subnet available IP count from describe-cluster VPC config (fallback: node providerID → EC2 → subnets) |
| J | Control Tower | Namespace check, CrashLoopBackOff detection, log analysis for PROMETHEUS_PORT collision |

---

## Output

### Terminal

A clear section-by-section summary:

```
[OK]   / [WARN] / [CRIT]   per finding
```

With an overall status: **OK**, **WARNING**, or **CRITICAL**.

### Report Files

Saved to `reports/eks_runtime_diagnostics/<env>/<timestamp>/`:

| File | Content |
|---|---|
| `summary.json` | Machine-readable JSON with all checks, findings, counts, recommendations |
| `summary.md` | Human-readable Markdown report |
| `raw_outputs.txt` | Raw command outputs for debugging |

### Exit Codes

| Code | Meaning |
|---|---|
| `0` | OK — no issues found |
| `1` | WARNING — non-critical issues detected |
| `2` | CRITICAL — critical issues found |

---

## Interpreting Results

### OK
All checks passed. The environment is healthy.

### WARNING
Non-critical issues were found. Examples:
- metrics-server missing
- Some empty endpoints (may be expected)
- External endpoint returned non-200
- Cannot reach AWS API (transient)

These should be investigated but do not necessarily indicate a broken environment.

### CRITICAL
Critical issues detected that likely affect application availability. Examples:
- Pods in CrashLoopBackOff / OOMKilled
- Nodes not Ready
- Deployments with 0 ready replicas
- External health endpoints returning 5xx
- PROMETHEUS_PORT collision in control-tower

These require immediate attention.

---

## Known demo01 Issue

### PROMETHEUS_PORT Environment Variable Collision

**Symptom**: Multiple control-tower deployments are in CrashLoopBackOff:
- control-tower-api
- control-tower-scheduler
- canvas-consumer, connectors-consumer, hub-consumer, marketplace-consumer, memory-consumer, tools-consumer

**Root cause**: A Kubernetes Service named `prometheus` exists in the `control-tower` namespace. Kubernetes automatically injects service environment variables into pods in the same namespace, creating:

```
PROMETHEUS_PORT=tcp://172.20.185.159:9090
```

The control-tower application (Pydantic Settings) expects `PROMETHEUS_PORT` to be an integer (e.g. `9090`), but receives the full TCP URL. This causes a validation error and the application exits with code 1.

**Fix options** (not applied by this diagnostics tool):
1. Add `enableServiceLinks: false` to affected deployment pod specs
2. Rename the application setting to `CONTROL_TOWER_PROMETHEUS_PORT` or `METRICS_PORT`
3. Explicitly set `PROMETHEUS_PORT=9090` in the deployment env vars (overrides injection)

---

## Troubleshooting AWS EKS API Connection Issues

The AWS EKS API can be unstable in some network configurations. The tool includes:

- **Retry logic**: AWS CLI calls retry up to 3 times with 5-second delays on connection failures
- **Fallback checks**: If `aws eks describe-cluster` fails, subnet info is extracted via node providerIDs → EC2 describe-instances
- **`--skip-aws` flag**: Bypass all AWS API calls if credentials are unavailable

Common error:
```
Connection was closed before we received a valid response from endpoint URL
```

This is a transient AWS API issue. Retry usually succeeds. If persistent:
- Check VPC endpoints / NAT gateway
- Verify AWS credentials: `aws sts get-caller-identity`
- Try from a different network
